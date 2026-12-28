-- =============================================================================
-- DocuNOVA — 0021 Correspondencia: participantes, formato y corrección (spec 010)
-- Etapa 2. Agrega columnas opcionales (lo ya radicado no cambia) y la corrección
-- con traza de una entrada mal digitada. Depende de 0020. La versión anterior de
-- la aplicación sigue funcionando después de aplicarla.
-- =============================================================================

create type public.tipo_participante as enum
  ('administrativo', 'docente', 'estudiante', 'graduado', 'grupo', 'particular');
create type public.formato_correspondencia as enum ('fisico', 'digital');

alter table public.correspondencia
  add column remitente_tipo         public.tipo_participante,
  add column remitente_documento    text check (length(remitente_documento) <= 30),
  add column destinatario_tipo      public.tipo_participante,
  add column destinatario_documento text check (length(destinatario_documento) <= 30),
  -- Dependencia a la que viene dirigida. Solo orienta el reparto: no da acceso,
  -- que sigue dependiendo de oficina_id. Sin llave foránea a propósito: una
  -- segunda hacia oficinas haría ambiguo `oficinas(nombre)` en PostgREST y
  -- rompería la versión publicada.
  add column destino_oficina_id     uuid,
  add column formato                public.formato_correspondencia,
  -- Código propio del oficio, p. ej. 1100-1101-013.
  add column referencia             text check (length(referencia) <= 100);

-- Igual que en 0020, con los campos nuevos.
create or replace function public.radicar_correspondencia(p jsonb)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_id uuid;
  v_radicado text;
  v_sentido public.sentido_correspondencia := (p ->> 'sentido')::public.sentido_correspondencia;
  v_tipo public.tipo_correspondencia := (p ->> 'tipo')::public.tipo_correspondencia;
  v_plazo uuid := nullif(p ->> 'plazo_id', '')::uuid;
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla puede radicar.';
  end if;
  if v_sentido is null or v_sentido = 'salida' then
    raise exception 'Las salidas se proyectan y se radican después de su aprobación.';
  end if;
  if v_tipo = 'pqrsf' and v_plazo is null then
    raise exception 'Una PQRSF necesita un plazo de respuesta.';
  end if;
  if nullif(p ->> 'medio', '') is null then
    raise exception 'Indica el medio de recepción.';
  end if;

  v_radicado := public.correspondencia_siguiente_radicado(v_sentido);
  insert into public.correspondencia
    (sentido, estado, radicado, radicado_en, tipo, plazo_id, serie_id, remitente, destinatario,
     contacto, asunto, descripcion, medio, folios, anexos, vence_en, creado_por, creado_por_nombre,
     remitente_tipo, remitente_documento, destinatario_tipo, destinatario_documento,
     destino_oficina_id, formato, referencia)
  values
    (v_sentido, 'radicada', v_radicado, now(), v_tipo, v_plazo,
     nullif(p ->> 'serie_id', '')::uuid,
     btrim(coalesce(p ->> 'remitente', '')), btrim(coalesce(p ->> 'destinatario', '')),
     nullif(btrim(p ->> 'contacto'), ''), btrim(coalesce(p ->> 'asunto', '')),
     nullif(btrim(p ->> 'descripcion'), ''),
     (p ->> 'medio')::public.medio_correspondencia,
     coalesce(nullif(p ->> 'folios', '')::int, 1), nullif(btrim(p ->> 'anexos'), ''),
     public.correspondencia_vencimiento(v_plazo, public.hoy_colombia()),
     auth.uid(), public.correspondencia_nombre(auth.uid()),
     nullif(p ->> 'remitente_tipo', '')::public.tipo_participante,
     nullif(btrim(p ->> 'remitente_documento'), ''),
     nullif(p ->> 'destinatario_tipo', '')::public.tipo_participante,
     nullif(btrim(p ->> 'destinatario_documento'), ''),
     nullif(p ->> 'destino_oficina_id', '')::uuid,
     nullif(p ->> 'formato', '')::public.formato_correspondencia,
     nullif(btrim(p ->> 'referencia'), ''))
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'radicada', v_radicado);
  return jsonb_build_object('id', v_id, 'radicado', v_radicado);
end $$;

-- Igual que en 0020, con los campos nuevos.
create or replace function public.guardar_proyecto_correspondencia(p_id uuid, p jsonb)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia;
  v_origen public.correspondencia;
  v_origen_id uuid := nullif(p ->> 'respuesta_a', '')::uuid;
  v_oficina uuid := nullif(p ->> 'oficina_id', '')::uuid;
  v_id uuid;
begin
  if p_id is not null then
    v := public.correspondencia_bloquear(p_id);
    if not v.es_proyecto or v.estado not in ('proyectada', 'devuelta') then
      raise exception 'El proyecto no se puede modificar en su estado actual.';
    end if;
    if not public.puede_gestionar_correspondencia(p_id) then
      raise exception 'No tienes permiso para modificar este proyecto.';
    end if;
    update public.correspondencia
      set tipo = (p ->> 'tipo')::public.tipo_correspondencia,
          destinatario = btrim(coalesce(p ->> 'destinatario', '')),
          contacto = nullif(btrim(p ->> 'contacto'), ''),
          asunto = btrim(coalesce(p ->> 'asunto', '')),
          descripcion = nullif(btrim(p ->> 'descripcion'), ''),
          folios = coalesce(nullif(p ->> 'folios', '')::int, 1),
          anexos = nullif(btrim(p ->> 'anexos'), ''),
          serie_id = nullif(p ->> 'serie_id', '')::uuid,
          destinatario_tipo = nullif(p ->> 'destinatario_tipo', '')::public.tipo_participante,
          destinatario_documento = nullif(btrim(p ->> 'destinatario_documento'), ''),
          formato = nullif(p ->> 'formato', '')::public.formato_correspondencia,
          referencia = nullif(btrim(p ->> 'referencia'), '')
      where id = p_id;
    perform public.correspondencia_anotar(p_id, 'modificada', p ->> 'asunto');
    return p_id;
  end if;

  if not coalesce(public.puede_crear_registros(), false) then
    raise exception 'No tienes permiso para proyectar comunicaciones.';
  end if;
  if v_origen_id is not null then
    v_origen := public.correspondencia_bloquear(v_origen_id);
    if not public.puede_gestionar_correspondencia(v_origen_id) then
      raise exception 'No tienes permiso para responder esta comunicación.';
    end if;
    if v_origen.es_proyecto or v_origen.estado <> 'en_tramite' then
      raise exception 'Solo se responde una comunicación repartida y abierta.';
    end if;
    if exists (select 1 from public.correspondencia
               where respuesta_a = v_origen_id and estado <> 'anulada') then
      raise exception 'La comunicación ya tiene una respuesta en curso.';
    end if;
    v_oficina := v_origen.oficina_id;
  elsif not public.es_ventanilla()
        and not exists (select 1 from public.responsables_oficina
                        where oficina_id = v_oficina and usuario_id = auth.uid()) then
    raise exception 'Solo puedes proyectar salidas de una oficina de la que eres responsable.';
  end if;
  if not exists (select 1 from public.oficinas where id = v_oficina) then
    raise exception 'Elige la oficina que emite la comunicación.';
  end if;

  insert into public.correspondencia
    (sentido, es_proyecto, estado, tipo, serie_id, remitente, destinatario, contacto, asunto,
     descripcion, folios, anexos, oficina_id, responsable_id, responsable_nombre, respuesta_a,
     creado_por, creado_por_nombre, remitente_tipo, destinatario_tipo, destinatario_documento,
     formato, referencia)
  select
    -- La respuesta a una interna también es interna.
    case when v_origen.sentido = 'interna' then 'interna' else 'salida' end::public.sentido_correspondencia,
    true, 'proyectada', (p ->> 'tipo')::public.tipo_correspondencia,
    nullif(p ->> 'serie_id', '')::uuid, o.nombre,
    btrim(coalesce(p ->> 'destinatario', '')), nullif(btrim(p ->> 'contacto'), ''),
    btrim(coalesce(p ->> 'asunto', '')), nullif(btrim(p ->> 'descripcion'), ''),
    coalesce(nullif(p ->> 'folios', '')::int, 1), nullif(btrim(p ->> 'anexos'), ''),
    v_oficina, auth.uid(), public.correspondencia_nombre(auth.uid()), v_origen_id,
    auth.uid(), public.correspondencia_nombre(auth.uid()),
    'administrativo', nullif(p ->> 'destinatario_tipo', '')::public.tipo_participante,
    nullif(btrim(p ->> 'destinatario_documento'), ''),
    nullif(p ->> 'formato', '')::public.formato_correspondencia,
    nullif(btrim(p ->> 'referencia'), '')
  from public.oficinas o where o.id = v_oficina
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'proyectada',
    case when v_origen_id is not null then 'Respuesta a ' || v_origen.radicado end);
  if v_origen_id is not null then
    perform public.correspondencia_anotar(v_origen_id, 'respuesta_proyectada', p ->> 'asunto');
  end if;
  return v_id;
end $$;

-- Corrige lo digitado al radicar. El número, la fecha y el sentido no cambian;
-- el tipo, el plazo y la serie se cambian al clasificar. La bitácora guarda el
-- valor anterior y el nuevo.
create or replace function public.corregir_correspondencia(p_id uuid, p jsonb, p_motivo text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_nueva public.correspondencia;
  v_cambios text;
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla puede corregir lo radicado.';
  end if;
  if v.es_proyecto or v.estado not in ('radicada', 'en_tramite') then
    raise exception 'La comunicación ya no se puede corregir.';
  end if;
  if coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Escribe el motivo de la corrección.';
  end if;
  if nullif(p ->> 'medio', '') is null then
    raise exception 'Indica el medio de recepción.';
  end if;

  update public.correspondencia
    set remitente = btrim(coalesce(p ->> 'remitente', '')),
        remitente_tipo = nullif(p ->> 'remitente_tipo', '')::public.tipo_participante,
        remitente_documento = nullif(btrim(p ->> 'remitente_documento'), ''),
        contacto = nullif(btrim(p ->> 'contacto'), ''),
        destinatario = btrim(coalesce(p ->> 'destinatario', '')),
        destinatario_tipo = nullif(p ->> 'destinatario_tipo', '')::public.tipo_participante,
        destinatario_documento = nullif(btrim(p ->> 'destinatario_documento'), ''),
        destino_oficina_id = nullif(p ->> 'destino_oficina_id', '')::uuid,
        asunto = btrim(coalesce(p ->> 'asunto', '')),
        descripcion = nullif(btrim(p ->> 'descripcion'), ''),
        referencia = nullif(btrim(p ->> 'referencia'), ''),
        medio = (p ->> 'medio')::public.medio_correspondencia,
        formato = nullif(p ->> 'formato', '')::public.formato_correspondencia,
        folios = coalesce(nullif(p ->> 'folios', '')::int, 1),
        anexos = nullif(btrim(p ->> 'anexos'), '')
    where id = p_id
    returning * into v_nueva;

  select string_agg(e.etiqueta || ': «' || coalesce(a.valor, '—') || '» → «' || coalesce(n.valor, '—') || '»',
                    '; ' order by e.orden)
    into v_cambios
  from (values
      (1, 'remitente', 'Remitente'), (2, 'remitente_tipo', 'Tipo de remitente'),
      (3, 'remitente_documento', 'Documento del remitente'), (4, 'contacto', 'Contacto'),
      (5, 'destinatario', 'Destinatario'), (6, 'destinatario_tipo', 'Tipo de destinatario'),
      (7, 'destinatario_documento', 'Documento del destinatario'),
      (8, 'destino_oficina_id', 'Dependencia destinataria'), (9, 'asunto', 'Asunto'),
      (10, 'descripcion', 'Descripción'), (11, 'referencia', 'Referencia'), (12, 'medio', 'Medio'),
      (13, 'formato', 'Formato'), (14, 'folios', 'Folios'), (15, 'anexos', 'Anexos')
    ) e (orden, campo, etiqueta)
  cross join lateral (select case when e.campo = 'destino_oficina_id'
      then (select nombre from public.oficinas where id = v.destino_oficina_id)
      else to_jsonb(v) ->> e.campo end) a (valor)
  cross join lateral (select case when e.campo = 'destino_oficina_id'
      then (select nombre from public.oficinas where id = v_nueva.destino_oficina_id)
      else to_jsonb(v_nueva) ->> e.campo end) n (valor)
  where a.valor is distinct from n.valor;
  if v_cambios is null then
    raise exception 'No hay cambios que guardar.';
  end if;
  perform public.correspondencia_anotar(p_id, 'corregida', v_cambios || '. Motivo: ' || btrim(p_motivo));
end $$;

revoke all on function public.corregir_correspondencia(uuid, jsonb, text) from public, anon;
grant execute on function public.corregir_correspondencia(uuid, jsonb, text) to authenticated;

NOTIFY pgrst, 'reload schema';

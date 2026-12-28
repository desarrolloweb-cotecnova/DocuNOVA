-- =============================================================================
-- DocuNOVA — 0022 Correspondencia: planilla de entrega y recibido (spec 010)
-- Etapa 3. La ventanilla agrupa en una planilla lo que requiere firma de
-- recibido, registra cada entrega y adjunta la planilla firmada, que la cierra.
-- Depende de 0021. La versión anterior de la aplicación sigue funcionando.
-- =============================================================================

create table public.correspondencia_planillas (
  id                uuid primary key default gen_random_uuid(),
  numero            text not null unique,
  drive_file_id     text unique,
  drive_enlace      text,
  archivo_nombre    text,
  archivo_sha256    text,
  cerrada_en        timestamptz,
  creado_por        uuid not null references public.perfiles (usuario_id) on delete restrict,
  creado_por_nombre text not null,
  creado_en         timestamptz not null default now(),
  constraint correspondencia_planillas_cierre check ((cerrada_en is null) = (drive_file_id is null))
);
comment on table public.correspondencia_planillas is
  'Planilla «Correspondencia entregada». Queda cerrada al adjuntar la copia firmada.';

alter table public.correspondencia
  add column requiere_recibido boolean not null default false,
  add column planilla_id       uuid references public.correspondencia_planillas (id) on delete restrict,
  add column entregado_en      date,
  add column recibido_por      text check (length(recibido_por) <= 200),
  add constraint correspondencia_entrega_coherente check (
    (entregado_en is null) = (recibido_por is null)
    and (entregado_en is null or planilla_id is not null)
    and (planilla_id is null or requiere_recibido)
  );
create index correspondencia_planilla_idx on public.correspondencia (planilla_id);
create index correspondencia_radicado_en_idx on public.correspondencia (radicado_en);

-- Quien ve una comunicación ve su planilla: la subconsulta aplica la RLS de
-- correspondencia al propio usuario.
alter table public.correspondencia_planillas enable row level security;
create policy "correspondencia_planillas_select" on public.correspondencia_planillas
  for select to authenticated using (
    public.es_lector() and (
      public.es_ventanilla()
      or exists (select 1 from public.correspondencia c
                 where c.planilla_id = correspondencia_planillas.id)));
revoke all on public.correspondencia_planillas from anon, authenticated;
grant select on public.correspondencia_planillas to authenticated;

-- Igual que en 0021, con «requiere firma de recibido».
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
     destino_oficina_id, formato, referencia, requiere_recibido)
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
     nullif(btrim(p ->> 'referencia'), ''),
     coalesce(nullif(p ->> 'requiere_recibido', '')::boolean, false))
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'radicada', v_radicado);
  return jsonb_build_object('id', v_id, 'radicado', v_radicado);
end $$;

-- Igual que en 0021, con «requiere firma de recibido».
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
          referencia = nullif(btrim(p ->> 'referencia'), ''),
          requiere_recibido = coalesce(nullif(p ->> 'requiere_recibido', '')::boolean, false)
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
     formato, referencia, requiere_recibido)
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
    nullif(btrim(p ->> 'referencia'), ''),
    coalesce(nullif(p ->> 'requiere_recibido', '')::boolean, false)
  from public.oficinas o where o.id = v_oficina
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'proyectada',
    case when v_origen_id is not null then 'Respuesta a ' || v_origen.radicado end);
  if v_origen_id is not null then
    perform public.correspondencia_anotar(v_origen_id, 'respuesta_proyectada', p ->> 'asunto');
  end if;
  return v_id;
end $$;

-- Marca o desmarca lo ya radicado.
create or replace function public.marcar_recibido_correspondencia(p_id uuid, p_requiere boolean)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla gestiona las entregas.';
  end if;
  if v.radicado is null or v.estado = 'anulada' then
    raise exception 'Solo se entrega lo radicado y no anulado.';
  end if;
  if v.planilla_id is not null then
    raise exception 'La comunicación ya está en una planilla.';
  end if;
  if p_requiere is null or p_requiere = v.requiere_recibido then
    return;
  end if;
  update public.correspondencia set requiere_recibido = p_requiere where id = p_id;
  perform public.correspondencia_anotar(
    p_id, case when p_requiere then 'recibido_requerido' else 'recibido_no_requerido' end, null);
end $$;

create or replace function public.crear_planilla_correspondencia(p_ids uuid[])
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_id uuid;
  v_numero text;
  v_anio text := extract(year from public.hoy_colombia())::text;
  v_pedidas int := (select count(distinct x) from unnest(p_ids) x);
  v_n int;
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla gestiona las entregas.';
  end if;
  if v_pedidas = 0 then
    raise exception 'Elige al menos una comunicación.';
  end if;
  -- Serializa la numeración.
  perform pg_advisory_xact_lock(hashtext('correspondencia_planillas'));
  select 'P-' || v_anio || '-' || lpad((coalesce(max(substr(numero, 8)::int), 0) + 1)::text, 4, '0')
    into v_numero
    from public.correspondencia_planillas where numero like 'P-' || v_anio || '-%';
  insert into public.correspondencia_planillas (numero, creado_por, creado_por_nombre)
  values (v_numero, auth.uid(), public.correspondencia_nombre(auth.uid()))
  returning id into v_id;

  update public.correspondencia set planilla_id = v_id
    where id = any (p_ids) and planilla_id is null and requiere_recibido
      and radicado is not null and estado <> 'anulada';
  get diagnostics v_n = row_count;
  if v_n <> v_pedidas then
    raise exception 'Alguna comunicación ya no está pendiente de entrega. Actualiza la página.';
  end if;
  perform public.correspondencia_anotar(x, 'en_planilla', v_numero)
    from (select distinct unnest(p_ids)) t (x);
  return v_id;
end $$;

-- p: [{id, resultado: 'entregada' | 'no_entregada', fecha, recibido_por}].
-- Lo no entregado sale de la planilla y vuelve a quedar pendiente.
create or replace function public.registrar_entregas_correspondencia(p_planilla uuid, p jsonb)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_planilla public.correspondencia_planillas;
  v public.correspondencia;
  r record;
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla gestiona las entregas.';
  end if;
  select * into v_planilla from public.correspondencia_planillas where id = p_planilla for update;
  if v_planilla.id is null then
    raise exception 'La planilla no existe.';
  end if;
  if v_planilla.cerrada_en is not null then
    raise exception 'La planilla está cerrada y no se puede cambiar.';
  end if;
  if coalesce(jsonb_array_length(p), 0) = 0 then
    raise exception 'Indica el resultado de al menos una entrega.';
  end if;

  for r in select * from jsonb_to_recordset(p)
             as x (id uuid, resultado text, fecha date, recibido_por text) order by x.id
  loop
    v := public.correspondencia_bloquear(r.id);
    if v.planilla_id is distinct from p_planilla then
      raise exception 'La comunicación % no está en esta planilla.', v.radicado;
    end if;
    if r.resultado = 'no_entregada' then
      update public.correspondencia
        set planilla_id = null, entregado_en = null, recibido_por = null where id = r.id;
      perform public.correspondencia_anotar(r.id, 'no_entregada', v_planilla.numero);
    elsif r.resultado = 'entregada' then
      if v.estado = 'anulada' then
        raise exception 'La comunicación % está anulada: márcala como no entregada.', v.radicado;
      end if;
      if r.fecha is null or coalesce(btrim(r.recibido_por), '') = '' then
        raise exception 'Indica la fecha y quién recibió la comunicación %.', v.radicado;
      end if;
      if r.fecha > public.hoy_colombia()
         or r.fecha < (v.radicado_en at time zone 'America/Bogota')::date then
        raise exception 'La fecha de recibido de % debe estar entre su radicación y hoy.', v.radicado;
      end if;
      if (v.entregado_en, v.recibido_por) is distinct from (r.fecha, btrim(r.recibido_por)) then
        update public.correspondencia
          set entregado_en = r.fecha, recibido_por = btrim(r.recibido_por) where id = r.id;
        perform public.correspondencia_anotar(r.id, 'entregada',
          'Recibió ' || btrim(r.recibido_por) || ' el ' || to_char(r.fecha, 'DD/MM/YYYY') || ' (' || v_planilla.numero || ')');
      end if;
    else
      raise exception 'Resultado de entrega no válido.';
    end if;
  end loop;
end $$;

-- Adjunta la planilla firmada y la cierra.
create or replace function public.adjuntar_planilla_correspondencia(
  p_id uuid, p_file_id text, p_enlace text, p_nombre text, p_sha256 text
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia_planillas;
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla gestiona las entregas.';
  end if;
  select * into v from public.correspondencia_planillas where id = p_id for update;
  if v.id is null then
    raise exception 'La planilla no existe.';
  end if;
  if v.cerrada_en is not null then
    raise exception 'La planilla ya tiene su copia firmada y no se puede reemplazar.';
  end if;
  if not exists (select 1 from public.correspondencia where planilla_id = p_id) then
    raise exception 'La planilla no tiene comunicaciones.';
  end if;
  if exists (select 1 from public.correspondencia where planilla_id = p_id and entregado_en is null) then
    raise exception 'Registra primero el resultado de todas las entregas.';
  end if;
  if coalesce(p_file_id, '') = '' or coalesce(p_sha256, '') !~ '^[0-9a-f]{64}$' then
    raise exception 'El archivo no tiene una huella SHA-256 válida.';
  end if;
  update public.correspondencia_planillas
    set drive_file_id = p_file_id, drive_enlace = p_enlace, archivo_nombre = p_nombre,
        archivo_sha256 = p_sha256, cerrada_en = now()
    where id = p_id;
  perform public.correspondencia_anotar(id, 'planilla_adjuntada',
      v.numero || ' (SHA-256 ' || p_sha256 || ', Drive ' || p_file_id || ')')
    from public.correspondencia where planilla_id = p_id;
end $$;

revoke all on function
  public.marcar_recibido_correspondencia(uuid, boolean),
  public.crear_planilla_correspondencia(uuid[]),
  public.registrar_entregas_correspondencia(uuid, jsonb),
  public.adjuntar_planilla_correspondencia(uuid, text, text, text, text)
  from public, anon;
grant execute on function
  public.marcar_recibido_correspondencia(uuid, boolean),
  public.crear_planilla_correspondencia(uuid[]),
  public.registrar_entregas_correspondencia(uuid, jsonb),
  public.adjuntar_planilla_correspondencia(uuid, text, text, text, text)
  to authenticated;

NOTIFY pgrst, 'reload schema';

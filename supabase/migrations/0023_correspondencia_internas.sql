-- =============================================================================
-- DocuNOVA — 0023 Correspondencia: internas por oficina (spec 010, etapa 4)
-- El responsable de una oficina radica las internas que ella envía y consulta su
-- trámite y entrega. Repartir, clasificar, corregir, anular y entregar sigue
-- siendo de la ventanilla. Depende de 0022. La versión anterior de la aplicación
-- sigue funcionando.
-- =============================================================================

-- Sin llave foránea, como destino_oficina_id (ver 0021).
alter table public.correspondencia add column origen_oficina_id uuid;
create index correspondencia_origen_idx on public.correspondencia (origen_oficina_id);

-- ¿El usuario es responsable de la oficina y puede actuar (no solo consultar)?
create or replace function public.responde_por_oficina(p_oficina uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(public.puede_crear_registros(), false)
     and exists (select 1 from public.responsables_oficina r
                 where r.oficina_id = p_oficina and r.usuario_id = auth.uid())
$$;

-- ¿Es una interna enviada por una oficina del usuario?
create or replace function public.envia_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.correspondencia c
                 where c.id = p_id and c.sentido = 'interna' and not c.es_proyecto
                   and public.responde_por_oficina(c.origen_oficina_id))
$$;

-- Igual que en 0020; suma a los responsables de la oficina que envía.
create or replace function public.participa_en_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.correspondencia c
    where c.id = p_id and (
      c.responsable_id = auth.uid()
      or (c.es_proyecto and c.creado_por = auth.uid())
      or exists (select 1 from public.responsables_oficina r
                 where r.oficina_id in (c.oficina_id, c.origen_oficina_id)
                   and r.usuario_id = auth.uid())
      or exists (select 1 from public.correspondencia_pasos p
                 where p.correspondencia_id = c.id and p.aprobador_id = auth.uid())))
$$;

-- Igual que en 0022; la oficina que envía radica sus internas.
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
  v_origen uuid := nullif(p ->> 'origen_oficina_id', '')::uuid;
begin
  if v_sentido is distinct from 'interna' then
    v_origen := null;
  end if;
  if not public.es_ventanilla() and not public.responde_por_oficina(v_origen) then
    raise exception 'Solo la ventanilla puede radicar; una interna también la radica el responsable de la oficina que la envía.';
  end if;
  if v_origen is not null
     and not exists (select 1 from public.oficinas where id = v_origen and activo) then
    raise exception 'La oficina que envía no existe o está inactiva.';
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
     destino_oficina_id, formato, referencia, requiere_recibido,
     origen_oficina_id)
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
     coalesce(nullif(p ->> 'requiere_recibido', '')::boolean, false),
     v_origen)
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'radicada', v_radicado);
  return jsonb_build_object('id', v_id, 'radicado', v_radicado);
end $$;

-- Igual que en 0021, con la oficina que envía.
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
        -- La versión anterior de la aplicación no envía este dato: se conserva.
        origen_oficina_id = case when v.sentido = 'interna' and p ? 'origen_oficina_id'
          then nullif(p ->> 'origen_oficina_id', '')::uuid else origen_oficina_id end,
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
      (13, 'formato', 'Formato'), (14, 'folios', 'Folios'), (15, 'anexos', 'Anexos'),
      (16, 'origen_oficina_id', 'Oficina que envía')
    ) e (orden, campo, etiqueta)
  cross join lateral (select case when e.campo like '%oficina_id'
      then (select nombre from public.oficinas where id = (to_jsonb(v) ->> e.campo)::uuid)
      else to_jsonb(v) ->> e.campo end) a (valor)
  cross join lateral (select case when e.campo like '%oficina_id'
      then (select nombre from public.oficinas where id = (to_jsonb(v_nueva) ->> e.campo)::uuid)
      else to_jsonb(v_nueva) ->> e.campo end) n (valor)
  where a.valor is distinct from n.valor;
  if v_cambios is null then
    raise exception 'No hay cambios que guardar.';
  end if;
  perform public.correspondencia_anotar(p_id, 'corregida', v_cambios || '. Motivo: ' || btrim(p_motivo));
end $$;

-- Igual que en 0020; la oficina que envía adjunta el PDF de su interna.
create or replace function public.adjuntar_soporte_correspondencia(
  p_id uuid, p_file_id text, p_enlace text, p_nombre text, p_sha256 text
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
begin
  if v.es_proyecto then
    if not public.puede_gestionar_correspondencia(p_id) then
      raise exception 'No tienes permiso para adjuntar.';
    end if;
    if v.estado not in ('proyectada', 'devuelta') then
      raise exception 'El documento está en aprobación o aprobado; no puede cambiar.';
    end if;
  else
    if not public.es_ventanilla() and not public.envia_correspondencia(p_id) then
      raise exception 'Solo la ventanilla o la oficina que envía adjunta el soporte de lo radicado.';
    end if;
    if v.drive_file_id is not null then
      raise exception 'La comunicación ya tiene soporte y no se puede reemplazar.';
    end if;
    if v.estado = 'anulada' then
      raise exception 'La comunicación está anulada.';
    end if;
  end if;
  if coalesce(p_file_id, '') = '' or coalesce(p_sha256, '') !~ '^[0-9a-f]{64}$' then
    raise exception 'El archivo no tiene una huella SHA-256 válida.';
  end if;
  update public.correspondencia
    set drive_file_id = p_file_id, drive_enlace = p_enlace,
        archivo_nombre = p_nombre, archivo_sha256 = p_sha256
    where id = p_id;
  perform public.correspondencia_anotar(p_id, 'soporte_adjuntado',
    p_nombre || ' (SHA-256 ' || p_sha256 || ', Drive ' || p_file_id || ')');
end $$;

revoke all on function
  public.responde_por_oficina(uuid),
  public.envia_correspondencia(uuid)
  from public, anon;
grant execute on function
  public.responde_por_oficina(uuid),
  public.envia_correspondencia(uuid)
  to authenticated;

NOTIFY pgrst, 'reload schema';

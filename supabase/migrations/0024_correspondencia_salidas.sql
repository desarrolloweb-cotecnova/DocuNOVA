-- =============================================================================
-- DocuNOVA — 0024 Correspondencia: radicado de salida al registrar (spec 010)
-- Etapa 5. La oficina obtiene el número al registrar una salida o respuesta, lo
-- escribe en su documento y adjunta el PDF final. La aprobación es opcional y el
-- envío se registra aparte; solo entonces se cierra la entrada que responde.
-- Solo cambia funciones: no toca tablas ni datos. Depende de 0023. La versión
-- anterior de la aplicación sigue funcionando.
-- =============================================================================

-- Igual que en 0022; radica al crear.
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
  v_radicado text;
  v_sentido public.sentido_correspondencia;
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
    raise exception 'Solo puedes radicar salidas de una oficina de la que eres responsable.';
  end if;
  if not exists (select 1 from public.oficinas where id = v_oficina) then
    raise exception 'Elige la oficina que emite la comunicación.';
  end if;

  -- La respuesta a una interna también es interna.
  v_sentido := case when v_origen.sentido = 'interna' then 'interna' else 'salida' end;
  v_radicado := public.correspondencia_siguiente_radicado(v_sentido);
  insert into public.correspondencia
    (sentido, es_proyecto, estado, radicado, radicado_en, tipo, serie_id, remitente, destinatario, contacto, asunto,
     descripcion, folios, anexos, oficina_id, responsable_id, responsable_nombre, respuesta_a,
     creado_por, creado_por_nombre, remitente_tipo, destinatario_tipo, destinatario_documento,
     formato, referencia, requiere_recibido)
  select
    v_sentido, true, 'proyectada', v_radicado, now(), (p ->> 'tipo')::public.tipo_correspondencia,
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
  perform public.correspondencia_anotar(v_id, 'radicada',
    v_radicado || case when v_origen_id is not null then '. Respuesta a ' || v_origen.radicado else '' end);
  if v_origen_id is not null then
    perform public.correspondencia_anotar(v_origen_id, 'respuesta_proyectada', p ->> 'asunto');
  end if;
  return v_id;
end $$;

-- Igual que en 0020; conserva su nombre por compatibilidad, pero ahora registra
-- el ENVÍO: lo hace quien gestiona la salida, con o sin aprobación. En una
-- salida, cerrado_en es la fecha de envío.
create or replace function public.radicar_salida_correspondencia(
  p_id uuid, p_medio public.medio_correspondencia
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia;
  v_origen uuid;
  v_radicado text;
begin
  if not public.puede_gestionar_correspondencia(p_id) then
    raise exception 'No tienes permiso para enviar esta comunicación.';
  end if;
  -- Mismo orden de bloqueo que al proyectar: primero la comunicación de origen.
  select respuesta_a into v_origen from public.correspondencia where id = p_id;
  if v_origen is not null then
    perform public.correspondencia_bloquear(v_origen);
  end if;
  v := public.correspondencia_bloquear(p_id);
  if not v.es_proyecto or v.estado not in ('proyectada', 'aprobada') then
    raise exception 'La comunicación no se puede enviar en su estado actual.';
  end if;
  if v.drive_file_id is null then
    raise exception 'Adjunta el PDF final antes de registrar el envío.';
  end if;
  if p_medio is null then
    raise exception 'Indica el medio de envío.';
  end if;
  v_radicado := v.radicado;
  -- Proyecto anterior a esta migración: todavía no tiene número.
  if v_radicado is null then
    v_radicado := public.correspondencia_siguiente_radicado(v.sentido);
    update public.correspondencia set radicado = v_radicado, radicado_en = now() where id = p_id;
    perform public.correspondencia_anotar(p_id, 'radicada', v_radicado);
  end if;
  update public.correspondencia
    set estado = 'enviada', medio = p_medio, cerrado_en = now() where id = p_id;
  perform public.correspondencia_anotar(p_id, 'enviada', 'Medio: ' || p_medio);
  if v_origen is not null then
    update public.correspondencia
      set estado = 'cerrada', cerrado_en = now(), cierre_motivo = 'Respondida con ' || v_radicado
      where id = v_origen;
    perform public.correspondencia_anotar(v_origen, 'cerrada', 'Respondida con ' || v_radicado);
  end if;
  return v_radicado;
end $$;

-- Igual que en 0022; una salida se entrega después de enviarse.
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
  if v.es_proyecto and v.estado <> 'enviada' then
    raise exception 'La comunicación todavía no se ha enviado.';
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

-- Igual que en 0022; una salida se entrega después de enviarse.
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
      and radicado is not null and estado <> 'anulada'
      and (not es_proyecto or estado = 'enviada');
  get diagnostics v_n = row_count;
  if v_n <> v_pedidas then
    raise exception 'Alguna comunicación ya no está pendiente de entrega. Actualiza la página.';
  end if;
  perform public.correspondencia_anotar(x, 'en_planilla', v_numero)
    from (select distinct unnest(p_ids)) t (x);
  return v_id;
end $$;

NOTIFY pgrst, 'reload schema';

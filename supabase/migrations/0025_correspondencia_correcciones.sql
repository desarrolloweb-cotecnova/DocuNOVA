-- =============================================================================
-- DocuNOVA — 0025 Correspondencia: correcciones del flujo (spec 010, etapa 6)
-- Reasignar con una respuesta en curso, traza al corregir una salida, reenvío de
-- una devuelta y fecha de recibido. Solo cambia funciones: no toca tablas ni
-- datos. Depende de 0024. La versión anterior de la aplicación sigue funcionando.
-- =============================================================================

-- Igual que en 0020; la respuesta en curso sigue a la comunicación (CA-28).
create or replace function public.repartir_correspondencia(
  p_id uuid, p_oficina uuid, p_responsable uuid, p_motivo text
) returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_oficina text;
  v_respuesta uuid;
begin
  if v.es_proyecto or v.estado not in ('radicada', 'en_tramite') then
    raise exception 'La comunicación no se puede repartir en su estado actual.';
  end if;
  if not (case when v.estado = 'radicada' then public.es_ventanilla()
               else public.puede_gestionar_correspondencia(p_id) end) then
    raise exception 'No tienes permiso para repartir esta comunicación.';
  end if;
  select nombre into v_oficina from public.oficinas where id = p_oficina and activo;
  if v_oficina is null then
    raise exception 'Elige una oficina activa.';
  end if;
  if not exists (select 1 from public.perfiles
                 where usuario_id = p_responsable and activo
                   and rol in ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador')) then
    raise exception 'El responsable debe ser un usuario activo con rol de trabajo.';
  end if;
  if v.estado = 'en_tramite' then
    if v.oficina_id = p_oficina and v.responsable_id = p_responsable then
      raise exception 'Ya está asignada a esa oficina y responsable.';
    end if;
    if coalesce(btrim(p_motivo), '') = '' then
      raise exception 'Escribe el motivo de la reasignación.';
    end if;
  end if;
  -- La respuesta en curso ya tiene número y sale en nombre de su oficina: dentro
  -- de la oficina pasa al nuevo responsable; a otra oficina no puede ir.
  if v.oficina_id is distinct from p_oficina
     and exists (select 1 from public.correspondencia
                 where respuesta_a = p_id and estado <> 'anulada') then
    raise exception 'Hay una respuesta en curso: envíala o anúlala antes de pasar la comunicación a otra oficina.';
  end if;
  update public.correspondencia
    set estado = 'en_tramite', oficina_id = p_oficina, responsable_id = p_responsable,
        responsable_nombre = public.correspondencia_nombre(p_responsable),
        aviso_previo_en = null, aviso_vencido_en = null
    where id = p_id;
  perform public.correspondencia_anotar(p_id,
    case when v.estado = 'radicada' then 'repartida' else 'reasignada' end,
    v_oficina || ' — ' || public.correspondencia_nombre(p_responsable)
    || coalesce('. Motivo: ' || nullif(btrim(p_motivo), ''), ''));
  for v_respuesta in
    update public.correspondencia
      set responsable_id = p_responsable,
          responsable_nombre = public.correspondencia_nombre(p_responsable)
      where respuesta_a = p_id and estado not in ('enviada', 'anulada')
      returning id
  loop
    perform public.correspondencia_anotar(v_respuesta, 'reasignada',
      v_oficina || ' — ' || public.correspondencia_nombre(p_responsable) || '. Sigue a ' || v.radicado);
  end loop;
  return v.estado = 'en_tramite';
end $$;

-- Igual que en 0024; la bitácora guarda el valor anterior y el nuevo (CA-29).
create or replace function public.guardar_proyecto_correspondencia(p_id uuid, p jsonb)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia;
  v_nueva public.correspondencia;
  v_cambios text;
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
      where id = p_id
      returning * into v_nueva;
    select string_agg(e.etiqueta || ': «' || coalesce(a.valor, '—') || '» → «' || coalesce(n.valor, '—') || '»',
                      '; ' order by e.orden)
      into v_cambios
    from (values
        (1, 'tipo', 'Tipo'), (2, 'destinatario', 'Destinatario'),
        (3, 'destinatario_tipo', 'Tipo de destinatario'),
        (4, 'destinatario_documento', 'Documento del destinatario'), (5, 'contacto', 'Contacto'),
        (6, 'asunto', 'Asunto'), (7, 'descripcion', 'Descripción'), (8, 'referencia', 'Referencia'),
        (9, 'formato', 'Formato'), (10, 'folios', 'Folios'), (11, 'anexos', 'Anexos'),
        (12, 'serie_id', 'Serie'), (13, 'requiere_recibido', 'Firma de recibido')
      ) e (orden, campo, etiqueta)
    cross join lateral (select case e.campo
        when 'serie_id' then (select codigo || ' ' || nombre from public.series where id = v.serie_id)
        when 'requiere_recibido' then case when v.requiere_recibido then 'sí' else 'no' end
        else to_jsonb(v) ->> e.campo end) a (valor)
    cross join lateral (select case e.campo
        when 'serie_id' then (select codigo || ' ' || nombre from public.series where id = v_nueva.serie_id)
        when 'requiere_recibido' then case when v_nueva.requiere_recibido then 'sí' else 'no' end
        else to_jsonb(v_nueva) ->> e.campo end) n (valor)
    where a.valor is distinct from n.valor;
    if v_cambios is null then
      raise exception 'No hay cambios que guardar.';
    end if;
    perform public.correspondencia_anotar(p_id, 'modificada', v_cambios);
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

-- Igual que en 0020; una devuelta se corrige antes de reenviarla (CA-25).
create or replace function public.enviar_correspondencia_aprobacion(p_id uuid, p_aprobadores uuid[])
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_n int := coalesce(array_length(p_aprobadores, 1), 0);
begin
  if not v.es_proyecto or not public.puede_gestionar_correspondencia(p_id) then
    raise exception 'No tienes permiso para enviar esta comunicación a aprobación.';
  end if;
  if v.estado not in ('proyectada', 'devuelta') then
    raise exception 'La comunicación ya está en aprobación o aprobada.';
  end if;
  if v.drive_file_id is null then
    raise exception 'Adjunta el PDF antes de enviarlo a aprobación.';
  end if;
  if v.estado = 'devuelta' and not exists (
    select 1 from public.correspondencia_bitacora b
    where b.correspondencia_id = p_id and b.accion in ('soporte_adjuntado', 'modificada')
      and b.id > (select max(d.id) from public.correspondencia_bitacora d
                  where d.correspondencia_id = p_id and d.accion = 'devuelta')) then
    raise exception 'La devolvieron para corregir: reemplaza el PDF o corrige los datos antes de pedir de nuevo la aprobación.';
  end if;
  if v_n not between 1 and 10 then
    raise exception 'Elige entre 1 y 10 aprobadores.';
  end if;
  if (select count(distinct a) from unnest(p_aprobadores) a) <> v_n then
    raise exception 'Un aprobador no puede repetirse.';
  end if;
  if v.creado_por = any (p_aprobadores) or auth.uid() = any (p_aprobadores) then
    raise exception 'Quien proyecta o envía la comunicación no puede aprobarla.';
  end if;
  if (select count(*) from public.perfiles
      where usuario_id = any (p_aprobadores) and activo
        and rol in ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador')) <> v_n then
    raise exception 'Todos los aprobadores deben ser usuarios activos con rol de trabajo.';
  end if;

  insert into public.correspondencia_pasos
    (correspondencia_id, ronda, orden, aprobador_id, aprobador_nombre)
  select p_id, v.ronda + 1, a.orden, a.id, public.correspondencia_nombre(a.id)
  from unnest(p_aprobadores) with ordinality a (id, orden);
  update public.correspondencia
    set estado = 'en_aprobacion', ronda = v.ronda + 1, paso_actual = 1 where id = p_id;
  perform public.correspondencia_anotar(p_id, 'enviada_aprobacion',
    (select string_agg(public.correspondencia_nombre(a.id), ' → ' order by a.orden)
     from unnest(p_aprobadores) with ordinality a (id, orden)));
end $$;

-- Igual que en 0022; una salida se recibe desde el día de su envío (CA-30).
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
         or r.fecha < ((case when v.es_proyecto then coalesce(v.cerrado_en, v.radicado_en)
                             else v.radicado_en end) at time zone 'America/Bogota')::date then
        raise exception 'La fecha de recibido de % debe estar entre su % y hoy.', v.radicado,
          case when v.es_proyecto then 'envío' else 'radicación' end;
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

NOTIFY pgrst, 'reload schema';

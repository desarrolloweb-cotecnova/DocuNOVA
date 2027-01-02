-- =============================================================================
-- DocuNOVA — 0028 Correspondencia: etiquetas preimpresas (spec 011)
-- Los administradores generan etiquetas con número por dependencia; al radicar la
-- entrada se activa la que se pegó. Consecutivos por dependencia, consulta
-- pública de una entrada, cita de una salida, y fin de las internas, del PDF
-- obligatorio y de la firma electrónica. Lo ya radicado no cambia.
-- Depende de 0027. Publicar la aplicación justo después de aplicarla: la versión
-- anterior ya no puede radicar internas ni salidas sin dependencia.
-- =============================================================================

-- Datos nuevos de una entrada. `contacto` queda para lo ya radicado y las salidas.
alter table public.correspondencia
  add column recepcion_fecha    date,
  add column recepcion_nombre   text check (length(recepcion_nombre) <= 200),
  add column contacto_correo    text check (length(contacto_correo) <= 200),
  add column contacto_telefono  text check (length(contacto_telefono) <= 50),
  add column contacto_direccion text check (length(contacto_direccion) <= 300),
  -- Salida nuestra que esta entrada responde.
  add column cita_radicado      text references public.correspondencia (radicado) on delete restrict;
create index correspondencia_cita_idx on public.correspondencia (cita_radicado);

-- Consecutivo por dependencia. Se lleva por código y no por id para que dos
-- oficinas que hayan usado el mismo código nunca repitan un número.
alter table public.correspondencia_consecutivos
  add column codigo text not null default '',
  drop constraint correspondencia_consecutivos_pkey,
  add primary key (anio, sentido, codigo);

-- Una fila por número impreso (dos etiquetas: original y recibido).
create table public.correspondencia_etiquetas (
  radicado          text primary key,
  lote              uuid not null,
  orden             int not null,
  oficina_id        uuid not null references public.oficinas (id) on delete restrict,
  usada_en          timestamptz,
  anulada_en        timestamptz,
  anulada_motivo    text,
  anulada_por       text,
  creado_por        uuid not null references public.perfiles (usuario_id) on delete restrict,
  creado_por_nombre text not null,
  creado_en         timestamptz not null default now(),
  unique (lote, orden),
  constraint correspondencia_etiquetas_estado check (
    (usada_en is null or anulada_en is null)
    and (anulada_en is null) = (anulada_motivo is null))
);
create index correspondencia_etiquetas_oficina_idx on public.correspondencia_etiquetas (oficina_id);

-- El número da acceso a la consulta pública: solo lo listan los administradores.
alter table public.correspondencia_etiquetas enable row level security;
create policy "correspondencia_etiquetas_select" on public.correspondencia_etiquetas
  for select to authenticated using (public.puede_aprobar_trd());
revoke all on public.correspondencia_etiquetas from anon, authenticated;
grant select on public.correspondencia_etiquetas to authenticated;

-- S-1011-2026-0001 y E-1011-2026-0001-K7QP. Los cuatro caracteres finales son
-- aleatorios (32^4, sin 0, 1, I ni O): no se deducen del consecutivo.
create or replace function public.correspondencia_siguiente_radicado(
  p_sentido public.sentido_correspondencia, p_oficina uuid
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_anio int := extract(year from public.hoy_colombia())::int;
  v_codigo text;
  v_n int;
  v_azar bytea := uuid_send(gen_random_uuid());
  v_radicado text;
begin
  select regexp_replace(upper(codigo), '[^A-Z0-9]', '', 'g') into v_codigo
    from public.oficinas where id = p_oficina and activo;
  if coalesce(v_codigo, '') = '' then
    raise exception 'Elige una dependencia activa y con código.';
  end if;
  insert into public.correspondencia_consecutivos as k (anio, sentido, codigo, ultimo)
  values (v_anio, p_sentido, v_codigo, 1)
  on conflict (anio, sentido, codigo) do update set ultimo = k.ultimo + 1
  returning k.ultimo into v_n;
  -- lpad recorta lo que no cabe: desde 10000 el número va completo.
  v_radicado := upper(left(p_sentido::text, 1)) || '-' || v_codigo || '-' || v_anio || '-'
    || lpad(v_n::text, greatest(4, length(v_n::text)), '0');
  if p_sentido = 'entrada' then
    select v_radicado || '-' || string_agg(
        substr('23456789ABCDEFGHJKLMNPQRSTUVWXYZ', get_byte(v_azar, i) % 32 + 1, 1), '' order by i)
      into v_radicado from generate_series(0, 3) i;
  end if;
  return v_radicado;
end $$;

-- Salida que cita una entrada, o null; falla si no es una salida vigente.
create or replace function public.correspondencia_cita(p_radicado text)
returns text
language plpgsql stable security definer set search_path = public
as $$
declare
  v text := nullif(upper(btrim(p_radicado)), '');
begin
  if v is not null and not exists (
    select 1 from public.correspondencia
    where radicado = v and sentido = 'salida' and estado <> 'anulada') then
    raise exception 'No existe una salida vigente con el radicado %.', v;
  end if;
  return v;
end $$;

-- 16 números por hoja: 32 etiquetas en pares.
create or replace function public.generar_etiquetas_correspondencia(p_oficina uuid, p_hojas int)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_lote uuid := gen_random_uuid();
begin
  if not coalesce(public.puede_aprobar_trd(), false) then
    raise exception 'Solo un administrador genera etiquetas.';
  end if;
  if p_hojas is null or p_hojas not between 1 and 20 then
    raise exception 'Genera entre 1 y 20 hojas a la vez.';
  end if;
  for i in 1 .. p_hojas * 16 loop
    insert into public.correspondencia_etiquetas
      (radicado, lote, orden, oficina_id, creado_por, creado_por_nombre)
    values (public.correspondencia_siguiente_radicado('entrada', p_oficina), v_lote, i, p_oficina,
            auth.uid(), public.correspondencia_nombre(auth.uid()));
  end loop;
  return v_lote;
end $$;

-- Una etiqueta dañada o perdida: deja explicado el salto del consecutivo.
create or replace function public.anular_etiqueta_correspondencia(p_radicado text, p_motivo text)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not coalesce(public.puede_aprobar_trd(), false) then
    raise exception 'Solo un administrador anula etiquetas.';
  end if;
  if coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Escribe el motivo de la anulación.';
  end if;
  update public.correspondencia_etiquetas
    set anulada_en = now(), anulada_motivo = btrim(p_motivo),
        anulada_por = public.correspondencia_nombre(auth.uid())
    where radicado = upper(btrim(p_radicado)) and usada_en is null and anulada_en is null;
  if not found then
    raise exception 'No hay una etiqueta sin registrar con ese número.';
  end if;
end $$;

-- ¿Puede repartir o corregir lo recibido? La ventanilla siempre; quien lo radicó,
-- mientras no se haya repartido.
create or replace function public.recibe_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.es_ventanilla() or (
    coalesce(public.puede_crear_registros(), false) and exists (
      select 1 from public.correspondencia c
      where c.id = p_id and c.creado_por = auth.uid()
        and c.sentido = 'entrada' and c.estado = 'radicada'))
$$;

-- Igual que en 0023; quien radica una entrada la sigue viendo.
create or replace function public.participa_en_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.correspondencia c
    where c.id = p_id and (
      c.responsable_id = auth.uid()
      or ((c.es_proyecto or c.sentido = 'entrada') and c.creado_por = auth.uid())
      or exists (select 1 from public.responsables_oficina r
                 where r.oficina_id in (c.oficina_id, c.origen_oficina_id)
                   and r.usuario_id = auth.uid())
      or exists (select 1 from public.correspondencia_pasos p
                 where p.correspondencia_id = c.id and p.aprobador_id = auth.uid())))
$$;

-- Igual que en 0020; quien envió una salida ve las entradas que la citan. No al
-- contrario: bastaría con citar un número para ver una salida ajena.
create or replace function public.puede_ver_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.es_lector() and (
    public.es_ventanilla()
    or public.participa_en_correspondencia(p_id)
    or exists (select 1 from public.correspondencia c
               where (c.id = p_id and public.participa_en_correspondencia(c.respuesta_a))
                  or (c.respuesta_a = p_id and public.participa_en_correspondencia(c.id)))
    or exists (select 1 from public.correspondencia c
               join public.correspondencia s on s.radicado = c.cita_radicado
               where c.id = p_id and public.participa_en_correspondencia(s.id)))
$$;

-- Igual que en 0023, solo para entradas: con una etiqueta ya impresa o, si llegó
-- por un medio digital, con un número nuevo. El plazo cuenta desde que se recibió.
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
  v_etiqueta text := nullif(upper(btrim(p ->> 'etiqueta')), '');
  v_fila public.correspondencia_etiquetas;
  v_recibe uuid := nullif(p ->> 'recibe_oficina_id', '')::uuid;
  v_destino uuid := nullif(p ->> 'destino_oficina_id', '')::uuid;
  v_destinatario text;
  v_fecha date := coalesce(nullif(p ->> 'recepcion_fecha', '')::date, public.hoy_colombia());
  v_cita text := public.correspondencia_cita(p ->> 'cita_radicado');
begin
  if not coalesce(public.puede_crear_registros(), false) then
    raise exception 'No tienes permiso para radicar entradas.';
  end if;
  if v_sentido is distinct from 'entrada' then
    raise exception 'Aquí solo se radican entradas. Las comunicaciones internas se envían por correo electrónico.';
  end if;
  select nombre into v_destinatario from public.oficinas where id = v_destino and activo;
  if v_destinatario is null then
    raise exception 'Elige la dependencia destinataria.';
  end if;
  if v_fecha > public.hoy_colombia() then
    raise exception 'La fecha de recibido no puede ser futura.';
  end if;
  if v_tipo = 'pqrsf' and v_plazo is null then
    raise exception 'Una PQRSF necesita un plazo de respuesta.';
  end if;
  if nullif(p ->> 'medio', '') is null then
    raise exception 'Indica el medio de recepción.';
  end if;

  if v_etiqueta is not null then
    -- Quien tiene la etiqueta la activa, sea o no de su oficina: el código
    -- aleatorio del número prueba que la tiene en la mano.
    select * into v_fila from public.correspondencia_etiquetas
      where radicado = v_etiqueta for update;
    if v_fila.radicado is null then
      raise exception 'No existe la etiqueta %. Escríbela completa, con sus cuatro caracteres finales.', v_etiqueta;
    end if;
    if v_fila.usada_en is not null then
      raise exception 'La etiqueta % ya fue registrada.', v_etiqueta;
    end if;
    if v_fila.anulada_en is not null then
      raise exception 'La etiqueta % está anulada.', v_etiqueta;
    end if;
    if v_fecha < (v_fila.creado_en at time zone 'America/Bogota')::date then
      raise exception 'La fecha de recibido es anterior a la impresión de la etiqueta.';
    end if;
    update public.correspondencia_etiquetas set usada_en = now() where radicado = v_etiqueta;
    v_radicado := v_etiqueta;
  else
    if not public.es_ventanilla() and not public.responde_por_oficina(v_recibe) then
      raise exception 'Escribe el número de la etiqueta o elige una dependencia de la que seas responsable.';
    end if;
    v_radicado := public.correspondencia_siguiente_radicado('entrada', v_recibe);
  end if;
  insert into public.correspondencia
    (sentido, estado, radicado, radicado_en, tipo, plazo_id, serie_id, remitente, destinatario,
     contacto, asunto, descripcion, medio, folios, anexos, vence_en, creado_por, creado_por_nombre,
     remitente_tipo, remitente_documento, destinatario_tipo, destinatario_documento,
     destino_oficina_id, formato, referencia, requiere_recibido,
     recepcion_fecha, recepcion_nombre, contacto_correo, contacto_telefono, contacto_direccion,
     cita_radicado)
  values
    (v_sentido, 'radicada', v_radicado, now(), v_tipo, v_plazo,
     nullif(p ->> 'serie_id', '')::uuid,
     btrim(coalesce(p ->> 'remitente', '')), v_destinatario,
     nullif(btrim(p ->> 'contacto'), ''), btrim(coalesce(p ->> 'asunto', '')),
     nullif(btrim(p ->> 'descripcion'), ''),
     (p ->> 'medio')::public.medio_correspondencia,
     coalesce(nullif(p ->> 'folios', '')::int, 1), nullif(btrim(p ->> 'anexos'), ''),
     public.correspondencia_vencimiento(v_plazo, v_fecha),
     auth.uid(), public.correspondencia_nombre(auth.uid()),
     nullif(p ->> 'remitente_tipo', '')::public.tipo_participante,
     nullif(btrim(p ->> 'remitente_documento'), ''),
     'administrativo',
     nullif(btrim(p ->> 'destinatario_documento'), ''),
     v_destino,
     nullif(p ->> 'formato', '')::public.formato_correspondencia,
     nullif(btrim(p ->> 'referencia'), ''),
     coalesce(nullif(p ->> 'requiere_recibido', '')::boolean, false),
     v_fecha,
     coalesce(nullif(btrim(p ->> 'recepcion_nombre'), ''), public.correspondencia_nombre(auth.uid())),
     nullif(btrim(p ->> 'contacto_correo'), ''), nullif(btrim(p ->> 'contacto_telefono'), ''),
     nullif(btrim(p ->> 'contacto_direccion'), ''), v_cita)
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'radicada',
    v_radicado || coalesce('. Responde a ' || v_cita, ''));
  return jsonb_build_object('id', v_id, 'radicado', v_radicado);
end $$;

-- Igual que en 0020; el plazo cuenta desde la fecha de recibido.
create or replace function public.clasificar_correspondencia(
  p_id uuid, p_tipo public.tipo_correspondencia, p_plazo uuid, p_serie uuid
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_vence date;
begin
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla puede clasificar.';
  end if;
  if v.estado not in ('radicada', 'en_tramite') then
    raise exception 'La comunicación ya no se puede clasificar.';
  end if;
  if p_tipo = 'pqrsf' and p_plazo is null then
    raise exception 'Una PQRSF necesita un plazo de respuesta.';
  end if;
  -- Si el plazo no cambia se respeta el vencimiento ya fijado.
  v_vence := case when p_plazo is not distinct from v.plazo_id then v.vence_en
    else public.correspondencia_vencimiento(
      p_plazo, coalesce(v.recepcion_fecha, (v.radicado_en at time zone 'America/Bogota')::date)) end;
  update public.correspondencia
    set tipo = p_tipo, plazo_id = p_plazo, serie_id = p_serie, vence_en = v_vence,
        aviso_previo_en = case when v_vence is distinct from v.vence_en then null else aviso_previo_en end,
        aviso_vencido_en = case when v_vence is distinct from v.vence_en then null else aviso_vencido_en end
    where id = p_id;
  perform public.correspondencia_anotar(p_id, 'clasificada',
    'Tipo: ' || p_tipo || coalesce('; vence ' || v_vence, '; sin vencimiento')
    || coalesce('; serie ' || (select codigo || ' ' || nombre from public.series where id = p_serie), ''));
end $$;

-- Igual que en 0025; también reparte quien recibió y radicó la entrada.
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
  if not (case when v.estado = 'radicada' then public.recibe_correspondencia(p_id)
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

-- Igual que en 0023, con los datos nuevos del formulario. La descripción y el
-- contacto en un solo campo de lo ya radicado se conservan sin cambio.
create or replace function public.corregir_correspondencia(p_id uuid, p jsonb, p_motivo text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_nueva public.correspondencia;
  v_cambios text;
  v_destino uuid := nullif(p ->> 'destino_oficina_id', '')::uuid;
  v_fecha date := coalesce(nullif(p ->> 'recepcion_fecha', '')::date, v.recepcion_fecha);
begin
  if not public.recibe_correspondencia(p_id) then
    raise exception 'Solo la ventanilla, o quien la radicó antes de repartirla, puede corregirla.';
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

  if v_destino is null then
    raise exception 'Elige la dependencia destinataria.';
  end if;
  if v_fecha > public.hoy_colombia() then
    raise exception 'La fecha de recibido no puede ser futura.';
  end if;

  update public.correspondencia
    set remitente = btrim(coalesce(p ->> 'remitente', '')),
        remitente_tipo = nullif(p ->> 'remitente_tipo', '')::public.tipo_participante,
        remitente_documento = nullif(btrim(p ->> 'remitente_documento'), ''),
        contacto_correo = nullif(btrim(p ->> 'contacto_correo'), ''),
        contacto_telefono = nullif(btrim(p ->> 'contacto_telefono'), ''),
        contacto_direccion = nullif(btrim(p ->> 'contacto_direccion'), ''),
        -- El destinatario es la dependencia; solo cambia si cambia ella.
        destinatario = case when v_destino is distinct from v.destino_oficina_id
          then (select nombre from public.oficinas where id = v_destino) else destinatario end,
        destino_oficina_id = v_destino,
        cita_radicado = public.correspondencia_cita(p ->> 'cita_radicado'),
        recepcion_fecha = v_fecha,
        recepcion_nombre = coalesce(nullif(btrim(p ->> 'recepcion_nombre'), ''), recepcion_nombre),
        vence_en = case when v_fecha is distinct from v.recepcion_fecha and v.plazo_id is not null
          then public.correspondencia_vencimiento(v.plazo_id, v_fecha) else vence_en end,
        aviso_previo_en = case when v_fecha is distinct from v.recepcion_fecha then null else aviso_previo_en end,
        aviso_vencido_en = case when v_fecha is distinct from v.recepcion_fecha then null else aviso_vencido_en end,
        asunto = btrim(coalesce(p ->> 'asunto', '')),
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
      (3, 'remitente_documento', 'Documento del remitente'), (4, 'contacto_correo', 'Correo'),
      (5, 'contacto_telefono', 'Teléfono'), (6, 'contacto_direccion', 'Dirección'),
      (7, 'cita_radicado', 'Responde a'),
      (8, 'destino_oficina_id', 'Dependencia destinataria'), (9, 'asunto', 'Asunto'),
      (10, 'recepcion_fecha', 'Fecha de recibido'), (11, 'referencia', 'Referencia'), (12, 'medio', 'Medio'),
      (13, 'formato', 'Formato'), (14, 'folios', 'Folios'), (15, 'anexos', 'Anexos'),
      (16, 'recepcion_nombre', 'Quién recibió')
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

-- Igual que en 0025, con el consecutivo de cada oficina.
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
          folios = coalesce(nullif(p ->> 'folios', '')::int, 1),
          anexos = nullif(btrim(p ->> 'anexos'), ''),
          serie_id = nullif(p ->> 'serie_id', '')::uuid,
          destinatario_tipo = nullif(p ->> 'destinatario_tipo', '')::public.tipo_participante,
          destinatario_documento = nullif(btrim(p ->> 'destinatario_documento'), ''),
          formato = nullif(p ->> 'formato', '')::public.formato_correspondencia,
          -- El formulario ya no los pide: lo registrado se conserva.
          descripcion = case when p ? 'descripcion' then nullif(btrim(p ->> 'descripcion'), '') else descripcion end,
          referencia = case when p ? 'referencia' then nullif(btrim(p ->> 'referencia'), '') else referencia end,
          requiere_recibido = case when p ? 'requiere_recibido'
            then coalesce(nullif(p ->> 'requiere_recibido', '')::boolean, false) else requiere_recibido end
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
    if v_origen.sentido = 'interna' then
      raise exception 'Las internas se responden por correo electrónico: ciérrala con esa justificación.';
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

  v_radicado := public.correspondencia_siguiente_radicado('salida', v_oficina);
  insert into public.correspondencia
    (sentido, es_proyecto, estado, radicado, radicado_en, tipo, serie_id, remitente, destinatario, contacto, asunto,
     descripcion, folios, anexos, oficina_id, responsable_id, responsable_nombre, respuesta_a,
     creado_por, creado_por_nombre, remitente_tipo, destinatario_tipo, destinatario_documento,
     formato, referencia, requiere_recibido)
  select
    'salida', true, 'proyectada', v_radicado, now(), (p ->> 'tipo')::public.tipo_correspondencia,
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

-- Igual que en 0025, sin PDF: el documento se revisa y se corrige en físico.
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
        and rol in ('superadmin', 'rector', 'administrador', 'gestor')) <> v_n then
    raise exception 'Todos los aprobadores deben ser usuarios activos con rol de gestor o superior.';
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

-- Igual que en 0020, sin firma electrónica: queda el registro de quién aprobó y
-- cuándo. `p_ip` se conserva por compatibilidad y no se usa.
create or replace function public.decidir_correspondencia(
  p_id uuid, p_aprobar boolean, p_comentario text, p_ip text default null
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_paso public.correspondencia_pasos;
  v_siguiente uuid;
  v_nota text := nullif(btrim(coalesce(p_comentario, '')), '');
begin
  if v.estado <> 'en_aprobacion' then
    raise exception 'La comunicación no está en aprobación.';
  end if;
  select * into v_paso from public.correspondencia_pasos
    where correspondencia_id = p_id and ronda = v.ronda and orden = v.paso_actual;
  if v_paso.aprobador_id is distinct from auth.uid()
     or not coalesce(public.puede_crear_registros(), false) then
    raise exception 'No es tu turno para decidir esta comunicación.';
  end if;

  if not coalesce(p_aprobar, false) then
    if v_nota is null then
      raise exception 'Para rechazar escribe el motivo.';
    end if;
    update public.correspondencia_pasos
      set estado = 'rechazado', comentario = v_nota, decidido_en = now() where id = v_paso.id;
    update public.correspondencia set estado = 'devuelta', paso_actual = null where id = p_id;
    perform public.correspondencia_anotar(p_id, 'devuelta', v_nota);
    return jsonb_build_object('estado', 'devuelta');
  end if;

  update public.correspondencia_pasos
    set estado = 'aprobado', comentario = v_nota, decidido_en = now() where id = v_paso.id;
  perform public.correspondencia_anotar(p_id, 'visto_bueno', v_nota);

  select aprobador_id into v_siguiente from public.correspondencia_pasos
    where correspondencia_id = p_id and ronda = v.ronda and orden = v.paso_actual + 1;
  if v_siguiente is null then
    update public.correspondencia set estado = 'aprobada', paso_actual = null where id = p_id;
    perform public.correspondencia_anotar(p_id, 'aprobada', null);
    return jsonb_build_object('estado', 'aprobada');
  end if;
  update public.correspondencia set paso_actual = v.paso_actual + 1 where id = p_id;
  return jsonb_build_object('estado', 'en_aprobacion', 'siguiente', v_siguiente);
end $$;

-- Igual que en 0024, sin exigir el PDF.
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
  if p_medio is null then
    raise exception 'Indica el medio de envío.';
  end if;
  v_radicado := v.radicado;
  -- Proyecto anterior a esta migración: todavía no tiene número.
  if v_radicado is null then
    v_radicado := public.correspondencia_siguiente_radicado(v.sentido, v.oficina_id);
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

-- Consulta pública (sin sesión) con el número completo de una entrada. Devuelve
-- solo etapas, fechas y dependencia: ni nombres, ni asunto, ni motivos. Lo
-- radicado antes no tiene código de verificación y no se consulta.
create or replace function public.consultar_radicado(p_radicado text)
returns jsonb
language plpgsql stable security definer set search_path = public
as $$
declare
  v_radicado text := upper(btrim(p_radicado));
  c public.correspondencia;
begin
  if v_radicado !~ '^E-[A-Z0-9]+-[0-9]{4}-[0-9]{4,}-[2-9A-HJ-NP-Z]{4}$' then
    return null;
  end if;
  select * into c from public.correspondencia where radicado = v_radicado and sentido = 'entrada';
  if c.id is null then
    -- Recibida con etiqueta, pero aún sin registrar.
    if exists (select 1 from public.correspondencia_etiquetas
               where radicado = v_radicado and anulada_en is null) then
      return jsonb_build_object('radicado', v_radicado, 'estado', 'sin_registrar');
    end if;
    return null;
  end if;
  return jsonb_build_object(
    'radicado', c.radicado,
    'estado', case when c.estado = 'cerrada' and exists (
        select 1 from public.correspondencia r where r.respuesta_a = c.id and r.estado = 'enviada')
      then 'respondida' else c.estado::text end,
    'recibida', c.recepcion_fecha,
    'registrada', c.radicado_en,
    'asignada', (select min(b.creado_en) from public.correspondencia_bitacora b
                 where b.correspondencia_id = c.id and b.accion = 'repartida'),
    'finalizada', c.cerrado_en,
    'dependencia', (select nombre from public.oficinas
                    where id = coalesce(c.oficina_id, c.destino_oficina_id)));
end $$;

-- Lotes para reimprimir y ver cuántas etiquetas quedan.
create or replace function public.lotes_etiquetas_correspondencia()
returns table (lote uuid, oficina_id uuid, primera text, ultima text, total bigint,
               usadas bigint, anuladas bigint, creado_por_nombre text, creado_en timestamptz)
language sql stable security invoker set search_path = public
as $$
  select e.lote, e.oficina_id,
         (array_agg(e.radicado order by e.orden))[1],
         (array_agg(e.radicado order by e.orden desc))[1],
         count(*), count(e.usada_en), count(e.anulada_en),
         min(e.creado_por_nombre), min(e.creado_en)
  from public.correspondencia_etiquetas e
  group by e.lote, e.oficina_id
  order by min(e.creado_en) desc
  limit 100
$$;

-- Quiénes pueden aprobar una salida: gestor o superior.
create or replace function public.listar_aprobadores_correspondencia()
returns table (usuario_id uuid, nombre text)
language sql stable security definer set search_path = public
as $$
  select p.usuario_id, public.correspondencia_nombre(p.usuario_id)
  from public.perfiles p
  where public.es_lector() and p.activo
    and p.rol in ('superadmin', 'rector', 'administrador', 'gestor')
  order by 2
$$;

-- La reemplaza la versión con dependencia.
drop function public.correspondencia_siguiente_radicado(public.sentido_correspondencia);

comment on table public.correspondencia_firmas is
  'Histórico: desde 0028 las aprobaciones de correspondencia no llevan firma electrónica.';

revoke all on function
  public.correspondencia_siguiente_radicado(public.sentido_correspondencia, uuid),
  public.correspondencia_cita(text)
  from public, anon, authenticated;
revoke all on function
  public.generar_etiquetas_correspondencia(uuid, int),
  public.anular_etiqueta_correspondencia(text, text),
  public.recibe_correspondencia(uuid),
  public.lotes_etiquetas_correspondencia(),
  public.listar_aprobadores_correspondencia(),
  public.consultar_radicado(text)
  from public, anon;
grant execute on function
  public.generar_etiquetas_correspondencia(uuid, int),
  public.anular_etiqueta_correspondencia(text, text),
  public.recibe_correspondencia(uuid),
  public.lotes_etiquetas_correspondencia(),
  public.listar_aprobadores_correspondencia()
  to authenticated;
grant execute on function public.consultar_radicado(text) to anon, authenticated;

NOTIFY pgrst, 'reload schema';

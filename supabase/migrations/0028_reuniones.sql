-- =============================================================================
-- DocuNOVA — 0028 Reuniones y actas (spec 011)
-- Programación, participantes, excusas, acta con revisión y aprobación. El
-- cliente solo lee (RLS): todo cambio pasa por funciones SECURITY DEFINER que
-- validan al actor con auth.uid() y anotan la bitácora.
-- Depende de 0001, 0009, 0017, 0018 y 0020.
-- =============================================================================

-- Los valores nuevos no se usan dentro de esta migración.
alter type public.tipo_notificacion add value if not exists 'reunion_convocada';
alter type public.tipo_notificacion add value if not exists 'reunion_recordatorio';
alter type public.tipo_notificacion add value if not exists 'reunion_novedad';
alter type public.tipo_notificacion add value if not exists 'acta_por_aprobar';
alter type public.tipo_notificacion add value if not exists 'acta_novedad';

create type public.modalidad_reunion as enum ('presencial', 'virtual', 'mixta');
create type public.estado_reunion as enum
  ('programada', 'cancelada', 'en_acta', 'en_revision', 'aprobada');
create type public.clase_participante as enum ('convocado', 'invitado');
create type public.respuesta_reunion as enum ('pendiente', 'confirmada', 'excusa');

-- -----------------------------------------------------------------------------
-- 1. Tablas
-- -----------------------------------------------------------------------------
create table public.reunion_tipos (
  id     uuid primary key default gen_random_uuid(),
  nombre text not null unique check (btrim(nombre) <> ''),
  activo boolean not null default true
);
insert into public.reunion_tipos (nombre) values
  ('Comité de Gestión Documental'),
  ('Comité'),
  ('Reunión de proceso'),
  ('Consejo Directivo'),
  ('Consejo Académico'),
  ('Capacitación');

-- Lo que ve toda la institución (CA-3).
create table public.reuniones (
  id                     uuid primary key default gen_random_uuid(),
  tipo_id                uuid not null references public.reunion_tipos (id) on delete restrict,
  unidad_id              uuid not null references public.unidades (id) on delete restrict,
  asunto                 text not null check (btrim(asunto) <> '' and length(asunto) <= 300),
  inicio                 timestamptz not null,
  fin                    timestamptz not null,
  modalidad              public.modalidad_reunion not null,
  lugar                  text,
  estado                 public.estado_reunion not null default 'programada',
  repeticion_id          uuid,
  convocante_id          uuid not null references public.perfiles (usuario_id) on delete restrict,
  convocante_nombre      text not null,
  encargado_id           uuid not null references public.perfiles (usuario_id) on delete restrict,
  encargado_nombre       text not null,
  cancelacion_motivo     text,
  anio                   int,
  consecutivo            int,
  recordatorio_en        timestamptz,
  calendar_en            timestamptz,
  calendar_error         text,
  creado_en              timestamptz not null default now(),
  actualizado_en         timestamptz not null default now(),
  constraint reuniones_horario check (fin > inicio and fin <= inicio + interval '24 hours'),
  constraint reuniones_lugar check (modalidad = 'virtual' or btrim(coalesce(lugar, '')) <> ''),
  constraint reuniones_consecutivo check ((anio is null) = (consecutivo is null)),
  unique (unidad_id, tipo_id, anio, consecutivo)
);
create index reuniones_inicio_idx on public.reuniones (inicio);
create index reuniones_estado_idx on public.reuniones (estado, inicio);
create index reuniones_repeticion_idx on public.reuniones (repeticion_id);
create trigger reuniones_tocar_before_update
  before update on public.reuniones
  for each row execute function public.tocar_actualizado();

create table public.reunion_participantes (
  id         uuid primary key default gen_random_uuid(),
  reunion_id uuid not null references public.reuniones (id) on delete restrict,
  -- Nulo: invitado externo, sin cuenta en DocuNOVA.
  usuario_id uuid references public.perfiles (usuario_id) on delete restrict,
  nombre     text not null check (btrim(nombre) <> ''),
  cargo      text,
  email      text,
  clase      public.clase_participante not null,
  respuesta  public.respuesta_reunion not null default 'pendiente',
  asistio    boolean,
  orden      int not null default 0,
  constraint convocado_con_cuenta check (clase = 'invitado' or usuario_id is not null)
);
create unique index reunion_participantes_usuario_idx
  on public.reunion_participantes (reunion_id, usuario_id) where usuario_id is not null;
create index reunion_participantes_mios_idx on public.reunion_participantes (usuario_id);

-- Aparte por privacidad: el motivo no lo ven los demás participantes.
create table public.reunion_excusas (
  reunion_id uuid not null references public.reuniones (id) on delete restrict,
  usuario_id uuid not null references public.perfiles (usuario_id) on delete restrict,
  motivo     text not null,
  creado_en  timestamptz not null default now(),
  primary key (reunion_id, usuario_id)
);

-- Lo que solo ven los participantes: orden del día, enlace y acta.
create table public.reunion_actas (
  reunion_id     uuid primary key references public.reuniones (id) on delete restrict,
  orden_dia      text[] not null,
  enlace_virtual text check (enlace_virtual ~ '^https://[^\s]+$'),
  -- El enlace lo creó Google Calendar (no lo escribió una persona).
  enlace_de_meet boolean not null default false,
  contenido      jsonb,
  version        int not null default 0,
  ronda          int not null default 0,
  sha256         text,
  enviada_en     timestamptz,
  aprobada_en    timestamptz
);

create table public.reunion_observaciones (
  id           uuid primary key default gen_random_uuid(),
  reunion_id   uuid not null references public.reuniones (id) on delete restrict,
  ronda        int not null,
  autor_id     uuid not null references public.perfiles (usuario_id) on delete restrict,
  autor_nombre text not null,
  texto        text not null check (btrim(texto) <> '' and length(texto) <= 4000),
  aceptada     boolean,
  respuesta    text,
  creado_en    timestamptz not null default now(),
  resuelta_en  timestamptz
);
create index reunion_observaciones_idx on public.reunion_observaciones (reunion_id, creado_en);

create table public.reunion_aprobaciones (
  id             uuid primary key default gen_random_uuid(),
  reunion_id     uuid not null references public.reuniones (id) on delete restrict,
  ronda          int not null,
  usuario_id     uuid not null references public.perfiles (usuario_id) on delete restrict,
  usuario_nombre text not null,
  sha256         text not null,
  aprobado_en    timestamptz not null default now(),
  unique (reunion_id, ronda, usuario_id)
);

create table public.reunion_bitacora (
  id           bigint generated always as identity primary key,
  reunion_id   uuid not null references public.reuniones (id) on delete restrict,
  actor_id     uuid,
  actor_nombre text not null,
  accion       text not null,
  detalle      text,
  creado_en    timestamptz not null default now()
);
create index reunion_bitacora_idx on public.reunion_bitacora (reunion_id, id);

create table public.reunion_consecutivos (
  unidad_id uuid not null references public.unidades (id) on delete restrict,
  tipo_id   uuid not null references public.reunion_tipos (id) on delete restrict,
  anio      int not null,
  ultimo    int not null,
  primary key (unidad_id, tipo_id, anio)
);

create trigger reunion_aprobaciones_append_only
  before update or delete on public.reunion_aprobaciones
  for each row execute function public.bloquear_modificacion();
create trigger reunion_bitacora_append_only
  before update or delete on public.reunion_bitacora
  for each row execute function public.bloquear_modificacion();

-- -----------------------------------------------------------------------------
-- 2. Permisos
-- -----------------------------------------------------------------------------
-- Líder de proceso (marca del perfil u oficina a cargo), gestor o administrador.
create or replace function public.puede_convocar_reuniones()
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(public.puede_elaborar(), false)
      or (coalesce(public.puede_crear_registros(), false) and (
            exists (select 1 from public.perfiles p
                    where p.usuario_id = auth.uid() and p.es_responsable)
         or exists (select 1 from public.responsables_oficina r
                    where r.usuario_id = auth.uid())))
$$;

create or replace function public.puede_gestionar_reunion(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(public.puede_aprobar_trd(), false)
      or (coalesce(public.puede_crear_registros(), false)
          and exists (select 1 from public.reuniones r
                      where r.id = p_id and auth.uid() in (r.convocante_id, r.encargado_id)))
$$;

create or replace function public.puede_ver_acta(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.es_lector() and (
    public.puede_gestionar_reunion(p_id)
    or exists (select 1 from public.reunion_participantes p
               where p.reunion_id = p_id and p.usuario_id = auth.uid()))
$$;

create or replace function public.puede_redactar_acta(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.puede_gestionar_reunion(p_id)
     and exists (select 1 from public.reuniones r where r.id = p_id and r.estado = 'en_acta')
$$;

-- Usuarios que se pueden convocar. La RLS de perfiles solo deja ver el propio.
create or replace function public.listar_directorio_reuniones()
returns table (usuario_id uuid, nombre text, cargo text, puede_redactar boolean)
language sql stable security definer set search_path = public
as $$
  select p.usuario_id, coalesce(nullif(btrim(p.nombre_completo), ''), p.email),
         p.titulo_cargo,
         p.rol in ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador')
  from public.perfiles p
  where public.es_lector() and p.activo and p.rol <> 'pendiente'
  order by 2
$$;

-- CA-13: actas cuyo asunto o contenido incluye p_texto, sin distinguir tildes.
-- SECURITY INVOKER: la RLS limita a las que el usuario puede ver.
create or replace function public.buscar_actas(p_texto text)
returns setof uuid
language sql stable set search_path = public
as $$
  with q as (select translate(lower(btrim(p_texto)), 'áéíóúü', 'aeiouu') as t)
  select r.id
  from public.reunion_actas a join public.reuniones r on r.id = a.reunion_id, q
  where strpos(translate(lower(r.asunto), 'áéíóúü', 'aeiouu'), q.t) > 0
     or exists (select 1
                from unnest(array['$.**.text', '$.**.titulo', '$.**.tarea', '$.**.responsable']::jsonpath[]) ruta,
                     jsonb_path_query(a.contenido, ruta) x
                where strpos(translate(lower(x #>> '{}'), 'áéíóúü', 'aeiouu'), q.t) > 0)
$$;

-- -----------------------------------------------------------------------------
-- 3. Auxiliares internas (sin permiso de ejecución para el cliente)
-- -----------------------------------------------------------------------------
create or replace function public.reunion_anotar(p_id uuid, p_accion text, p_detalle text default null)
returns void
language sql security definer set search_path = public
as $$
  insert into public.reunion_bitacora (reunion_id, actor_id, actor_nombre, accion, detalle)
  values (p_id, auth.uid(), coalesce(public.correspondencia_nombre(auth.uid()), 'Sistema'),
          p_accion, nullif(btrim(coalesce(p_detalle, '')), ''))
$$;

-- Nunca se avisa a quien ejecuta la acción.
create or replace function public.reunion_avisar(
  p_id uuid, p_usuarios uuid[], p_tipo text, p_asunto text, p_mensaje text
) returns void
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.notificaciones
    (destinatario, tipo, asunto, mensaje, entidad_tipo, entidad_id)
  select distinct u, p_tipo::public.tipo_notificacion, p_asunto, p_mensaje, 'reunion', p_id
  from unnest(p_usuarios) u
  where u is not null and u is distinct from auth.uid();
end $$;

create or replace function public.reunion_fecha(p timestamptz)
returns text
language sql stable set search_path = public
as $$
  select to_char(p at time zone 'America/Bogota', 'DD/MM/YYYY HH24:MI')
$$;

-- Bloquea la fila y comprueba que el actor gestiona la reunión.
create or replace function public.reunion_bloquear(
  p_id uuid, p_estados public.estado_reunion[]
) returns public.reuniones
language plpgsql security definer set search_path = public
as $$
declare r public.reuniones;
begin
  select * into r from public.reuniones where id = p_id for update;
  if r.id is null then
    raise exception 'La reunión no existe.';
  end if;
  if not public.puede_gestionar_reunion(p_id) then
    raise exception 'Solo quien convoca, el encargado del acta o un administrador puede hacerlo.';
  end if;
  if not r.estado = any (p_estados) then
    raise exception 'La reunión ya cambió de estado. Actualiza la página.';
  end if;
  return r;
end $$;

-- CA-10: quiénes deben aprobar. Una cuenta desactivada no frena el acta.
create or replace function public.reunion_aprobadores(p_id uuid)
returns setof uuid
language sql stable security definer set search_path = public
as $$
  select p.usuario_id
  from public.reunion_participantes p
  join public.perfiles f on f.usuario_id = p.usuario_id and f.activo
  where p.reunion_id = p_id and p.clase = 'convocado'
    and (p.asistio or p.respuesta = 'excusa')
$$;

-- Reemplaza los participantes conservando la respuesta de quienes siguen.
-- Devuelve los usuarios que se agregaron.
create or replace function public.reunion_fijar_participantes(
  p_id uuid, p_convocados uuid[], p_invitados jsonb
) returns uuid[]
language plpgsql security definer set search_path = public
as $$
declare
  v_invitados uuid[];
  v_nuevos uuid[];
begin
  select coalesce(array_agg(distinct (i ->> 'usuario_id')::uuid), '{}') into v_invitados
  from jsonb_array_elements(p_invitados) i
  where nullif(i ->> 'usuario_id', '') is not null
    and not (i ->> 'usuario_id')::uuid = any (p_convocados);

  if exists (select 1 from unnest(p_convocados || v_invitados) u
             where not exists (select 1 from public.perfiles f
                               where f.usuario_id = u and f.rol <> 'pendiente'
                                 and (f.activo or exists (
                                   select 1 from public.reunion_participantes q
                                   where q.reunion_id = p_id and q.usuario_id = u)))) then
    raise exception 'Alguno de los participantes ya no tiene una cuenta activa.';
  end if;

  delete from public.reunion_excusas e
  where e.reunion_id = p_id and not e.usuario_id = any (p_convocados || v_invitados);
  delete from public.reunion_participantes q
  where q.reunion_id = p_id
    and (q.usuario_id is null or not q.usuario_id = any (p_convocados || v_invitados));

  select coalesce(array_agg(u), '{}') into v_nuevos
  from unnest(p_convocados || v_invitados) u
  where not exists (select 1 from public.reunion_participantes q
                    where q.reunion_id = p_id and q.usuario_id = u);

  insert into public.reunion_participantes
    (reunion_id, usuario_id, nombre, cargo, email, clase, orden)
  select p_id, f.usuario_id, coalesce(nullif(btrim(f.nombre_completo), ''), f.email),
         f.titulo_cargo, f.email,
         case when f.usuario_id = any (p_convocados) then 'convocado' else 'invitado' end
           ::public.clase_participante,
         min(t.n)::int
  from unnest(p_convocados || v_invitados) with ordinality t (u, n)
  join public.perfiles f on f.usuario_id = t.u
  group by f.usuario_id
  on conflict (reunion_id, usuario_id) where usuario_id is not null
  do update set clase = excluded.clase, orden = excluded.orden,
                nombre = excluded.nombre, cargo = excluded.cargo, email = excluded.email;

  insert into public.reunion_participantes (reunion_id, nombre, cargo, email, clase, orden)
  select p_id, btrim(i.v ->> 'nombre'), nullif(btrim(coalesce(i.v ->> 'cargo', '')), ''),
         nullif(lower(btrim(coalesce(i.v ->> 'email', ''))), ''), 'invitado', 1000 + i.n::int
  from jsonb_array_elements(p_invitados) with ordinality i (v, n)
  where nullif(i.v ->> 'usuario_id', '') is null;

  return v_nuevos;
end $$;

-- -----------------------------------------------------------------------------
-- 4. Programación (CA-1, CA-2, CA-5)
-- -----------------------------------------------------------------------------
-- Crea (p_id nulo) una reunión por cada elemento de p.horarios
-- [{inicio, fin}], o modifica una programada con el primero. Devuelve los ids.
create or replace function public.guardar_reunion(p_id uuid, p jsonb)
returns uuid[]
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  r public.reuniones;
  h jsonb;
  v_id uuid;
  v_ids uuid[] := '{}';
  v_nuevos uuid[];
  v_convocante uuid := v_uid;
  v_encargado uuid := (p ->> 'encargado_id')::uuid;
  v_convocados uuid[];
  v_orden text[];
  v_enlace text := nullif(btrim(coalesce(p ->> 'enlace', '')), '');
  v_modalidad public.modalidad_reunion := (p ->> 'modalidad')::public.modalidad_reunion;
  v_n int := coalesce(jsonb_array_length(p -> 'horarios'), 0);
  v_repeticion uuid;
  v_movida boolean;
begin
  if p_id is null then
    if not public.puede_convocar_reuniones() then
      raise exception 'Solo los líderes de proceso, gestores y administradores pueden convocar.';
    end if;
    if v_n not between 1 and 24 then
      raise exception 'Elige entre 1 y 24 fechas.';
    end if;
  else
    r := public.reunion_bloquear(p_id, array['programada']::public.estado_reunion[]);
    v_convocante := r.convocante_id;
    if v_n <> 1 then
      raise exception 'Indica la fecha de la reunión.';
    end if;
  end if;

  if (p_id is null or v_encargado <> r.encargado_id) and not exists (
      select 1 from public.perfiles f
      where f.usuario_id = v_encargado and f.activo
        and f.rol in ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador')) then
    raise exception 'El encargado del acta debe ser un usuario activo con rol de trabajo.';
  end if;
  if (p_id is null or r.tipo_id <> (p ->> 'tipo_id')::uuid) and not exists (
      select 1 from public.reunion_tipos t where t.id = (p ->> 'tipo_id')::uuid and t.activo) then
    raise exception 'Elige un tipo de reunión.';
  end if;

  select coalesce(array_agg(btrim(x) order by n), '{}') into v_orden
  from jsonb_array_elements_text(p -> 'orden_dia') with ordinality t (x, n)
  where btrim(x) <> '';
  if cardinality(v_orden) not between 1 and 30 then
    raise exception 'Escribe al menos un punto del orden del día (máximo 30).';
  end if;

  -- Quien convoca y quien redacta siempre son convocados.
  select array_agg(u order by n) into v_convocados from (
    select u, min(n) as n from (
      select x::uuid as u, n
      from jsonb_array_elements_text(p -> 'convocados') with ordinality t (x, n)
      union all select v_convocante, 1000
      union all select v_encargado, 1001) a
    group by u) b;

  if v_n > 1 then v_repeticion := gen_random_uuid(); end if;

  for h in select * from jsonb_array_elements(p -> 'horarios') loop
    if p_id is null then
      insert into public.reuniones
        (tipo_id, unidad_id, asunto, inicio, fin, modalidad, lugar, repeticion_id,
         convocante_id, convocante_nombre, encargado_id, encargado_nombre)
      values
        ((p ->> 'tipo_id')::uuid, (p ->> 'unidad_id')::uuid, btrim(p ->> 'asunto'),
         (h ->> 'inicio')::timestamptz, (h ->> 'fin')::timestamptz, v_modalidad,
         nullif(btrim(coalesce(p ->> 'lugar', '')), ''), v_repeticion,
         v_uid, public.correspondencia_nombre(v_uid),
         v_encargado, public.correspondencia_nombre(v_encargado))
      returning id into v_id;
      insert into public.reunion_actas (reunion_id, orden_dia, enlace_virtual)
      values (v_id, v_orden, case when v_modalidad <> 'presencial' then v_enlace end);
      perform public.reunion_anotar(v_id, 'Programó la reunión');
    else
      v_id := p_id;
      v_movida := r.inicio <> (h ->> 'inicio')::timestamptz or r.fin <> (h ->> 'fin')::timestamptz;
      update public.reuniones set
        tipo_id = (p ->> 'tipo_id')::uuid, unidad_id = (p ->> 'unidad_id')::uuid,
        asunto = btrim(p ->> 'asunto'), inicio = (h ->> 'inicio')::timestamptz,
        fin = (h ->> 'fin')::timestamptz, modalidad = v_modalidad,
        lugar = nullif(btrim(coalesce(p ->> 'lugar', '')), ''),
        encargado_id = v_encargado,
        encargado_nombre = public.correspondencia_nombre(v_encargado),
        recordatorio_en = case when v_movida then null else recordatorio_en end
      where id = p_id;
      update public.reunion_actas set
        orden_dia = v_orden,
        enlace_de_meet = enlace_de_meet and v_modalidad <> 'presencial'
                         and v_enlace is not distinct from enlace_virtual,
        enlace_virtual = case when v_modalidad <> 'presencial' then v_enlace end
      where reunion_id = p_id;
      if v_movida then
        delete from public.reunion_excusas where reunion_id = p_id;
        update public.reunion_participantes set respuesta = 'pendiente' where reunion_id = p_id;
      end if;
      perform public.reunion_anotar(p_id, 'Modificó la reunión',
        case when v_movida then 'Antes: ' || public.reunion_fecha(r.inicio) end);
    end if;
    v_ids := v_ids || v_id;
    v_nuevos := public.reunion_fijar_participantes(v_id, v_convocados, coalesce(p -> 'invitados', '[]'));
  end loop;

  -- Un solo aviso aunque sea una serie.
  select * into r from public.reuniones where id = v_ids[1];
  perform public.reunion_avisar(r.id, v_nuevos, 'reunion_convocada',
    'Reunión: ' || r.asunto,
    case when v_n > 1 then v_n || ' fechas desde el ' else '' end || public.reunion_fecha(r.inicio)
      || coalesce(' · ' || r.lugar, ' · Virtual'));
  if v_movida then
    perform public.reunion_avisar(r.id,
      array(select usuario_id from public.reunion_participantes
            where reunion_id = r.id and not coalesce(usuario_id = any (v_nuevos), true)),
      'reunion_novedad', 'Cambió la fecha: ' || r.asunto,
      'Ahora: ' || public.reunion_fecha(r.inicio) || '. Confirma de nuevo tu asistencia.');
  end if;
  return v_ids;
end $$;

-- Devuelve los ids cancelados, para retirar sus eventos de Calendar.
create or replace function public.cancelar_reunion(p_id uuid, p_motivo text, p_siguientes boolean)
returns uuid[]
language plpgsql security definer set search_path = public
as $$
declare
  r public.reuniones;
  v_ids uuid[];
  v uuid;
begin
  r := public.reunion_bloquear(p_id, array['programada']::public.estado_reunion[]);
  if btrim(coalesce(p_motivo, '')) = '' then
    raise exception 'Escribe el motivo de la cancelación.';
  end if;
  with c as (
    update public.reuniones set estado = 'cancelada', cancelacion_motivo = btrim(p_motivo)
    where id = p_id
       or (p_siguientes and repeticion_id = r.repeticion_id
           and estado = 'programada' and inicio > r.inicio
           and public.puede_gestionar_reunion(id))
    returning id)
  select array_agg(id) into v_ids from c;
  foreach v in array v_ids loop
    perform public.reunion_anotar(v, 'Canceló la reunión', p_motivo);
  end loop;
  perform public.reunion_avisar(p_id,
    array(select distinct usuario_id from public.reunion_participantes where reunion_id = any (v_ids)),
    'reunion_novedad',
    'Reunión cancelada: ' || r.asunto,
    public.reunion_fecha(r.inicio)
      || case when cardinality(v_ids) > 1
              then ' y ' || cardinality(v_ids) - 1 || ' fecha(s) siguiente(s)' else '' end
      || '. ' || btrim(p_motivo));
  return v_ids;
end $$;

create or replace function public.responder_reunion(p_id uuid, p_asistira boolean, p_motivo text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  r public.reuniones;
  v_clase public.clase_participante;
  v_motivo text := btrim(coalesce(p_motivo, ''));
begin
  select * into r from public.reuniones where id = p_id for update;
  select clase into v_clase from public.reunion_participantes
  where reunion_id = p_id and usuario_id = v_uid;
  if v_clase is null or not public.es_lector() then
    raise exception 'No estás entre los participantes de esta reunión.';
  end if;
  -- La excusa se admite hasta que el acta sale a revisión.
  if r.estado <> 'programada' and not (r.estado = 'en_acta' and not p_asistira) then
    raise exception 'La reunión ya no admite respuestas.';
  end if;
  if not p_asistira and v_clase = 'convocado' and v_motivo = '' then
    raise exception 'Escribe el motivo de tu excusa.';
  end if;
  delete from public.reunion_excusas where reunion_id = p_id and usuario_id = v_uid;
  if not p_asistira and v_motivo <> '' then
    insert into public.reunion_excusas (reunion_id, usuario_id, motivo)
    values (p_id, v_uid, left(v_motivo, 1000));
  end if;
  update public.reunion_participantes
    set respuesta = case when p_asistira then 'confirmada' else 'excusa' end::public.respuesta_reunion
    where reunion_id = p_id and usuario_id = v_uid;
  perform public.reunion_anotar(p_id,
    case when p_asistira then 'Confirmó su asistencia' else 'Dejó excusa' end);
  if not p_asistira then
    perform public.reunion_avisar(p_id, array[r.convocante_id, r.encargado_id], 'reunion_novedad',
      'Excusa: ' || r.asunto,
      public.correspondencia_nombre(v_uid) || ' no asistirá el ' || public.reunion_fecha(r.inicio) || '.');
  end if;
end $$;

-- Resultado de la sincronización con Google Calendar (CA-4). p_confirmados:
-- correos que aceptaron allí; solo completa a quien no ha respondido aquí.
create or replace function public.anotar_calendar_reunion(
  p_id uuid, p_error text, p_meet text, p_confirmados text[]
) returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public.puede_gestionar_reunion(p_id) then
    raise exception 'No puedes gestionar esta reunión.';
  end if;
  update public.reuniones set
    calendar_error = left(p_error, 500),
    calendar_en = case when p_error is null then now() else calendar_en end
  where id = p_id;
  if p_meet ~ '^https://meet\.google\.com/[a-z0-9-]+$' then
    update public.reunion_actas a set enlace_virtual = p_meet, enlace_de_meet = true
    from public.reuniones r
    where a.reunion_id = p_id and r.id = p_id and r.modalidad <> 'presencial'
      and (a.enlace_virtual is null or a.enlace_de_meet);
  end if;
  update public.reunion_participantes p set respuesta = 'confirmada'
  from public.reuniones r
  where p.reunion_id = p_id and r.id = p_id and r.estado = 'programada'
    and p.respuesta = 'pendiente' and lower(p.email) = any (p_confirmados);
end $$;

-- CA-6: aviso automático un día antes. Cada reunión se avisa una sola vez.
create or replace function public.avisar_reuniones()
returns void
language plpgsql security definer set search_path = public
as $$
declare r record;
begin
  for r in
    update public.reuniones set recordatorio_en = now()
    where estado = 'programada' and recordatorio_en is null
      and inicio between now() and now() + interval '24 hours'
    returning id, asunto, inicio, lugar
  loop
    insert into public.notificaciones
      (destinatario, tipo, asunto, mensaje, entidad_tipo, entidad_id)
    select p.usuario_id, 'reunion_recordatorio', 'Recordatorio: ' || r.asunto,
           public.reunion_fecha(r.inicio) || coalesce(' · ' || r.lugar, ' · Virtual'),
           'reunion', r.id
    from public.reunion_participantes p
    where p.reunion_id = r.id and p.usuario_id is not null and p.respuesta <> 'excusa';
  end loop;
end $$;

-- Recordatorio a mano: de asistencia o, con el acta en revisión, de aprobación.
-- Devuelve a cuántas personas se avisó.
create or replace function public.recordar_reunion(p_id uuid)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  r public.reuniones;
  v_ids uuid[];
begin
  r := public.reunion_bloquear(p_id, array['programada', 'en_revision']::public.estado_reunion[]);
  if r.estado = 'programada' then
    v_ids := array(select usuario_id from public.reunion_participantes
                   where reunion_id = p_id and usuario_id <> auth.uid() and respuesta <> 'excusa');
    perform public.reunion_avisar(p_id, v_ids, 'reunion_recordatorio', 'Recordatorio: ' || r.asunto,
      public.reunion_fecha(r.inicio) || coalesce(' · ' || r.lugar, ' · Virtual'));
  else
    v_ids := array(select u from public.reunion_aprobadores(p_id) u
                   where u <> auth.uid() and not exists (
                     select 1 from public.reunion_aprobaciones a
                     join public.reunion_actas t on t.reunion_id = a.reunion_id and t.ronda = a.ronda
                     where a.reunion_id = p_id and a.usuario_id = u));
    perform public.reunion_avisar(p_id, v_ids, 'acta_por_aprobar', 'Acta pendiente: ' || r.asunto,
      'Falta tu aprobación.');
  end if;
  perform public.reunion_anotar(p_id, 'Envió un recordatorio', cardinality(v_ids) || ' persona(s)');
  return cardinality(v_ids);
end $$;

-- -----------------------------------------------------------------------------
-- 5. Acta (CA-7 a CA-11)
-- -----------------------------------------------------------------------------
create or replace function public.registrar_asistencia(p_id uuid, p_asistentes uuid[])
returns void
language plpgsql security definer set search_path = public
as $$
declare r public.reuniones;
begin
  r := public.reunion_bloquear(p_id, array['programada', 'en_acta']::public.estado_reunion[]);
  if (r.inicio at time zone 'America/Bogota')::date > public.hoy_colombia() then
    raise exception 'La asistencia se registra desde el día de la reunión.';
  end if;
  if not exists (select 1 from public.reunion_participantes
                 where reunion_id = p_id and clase = 'convocado' and id = any (p_asistentes)) then
    raise exception 'Marca al menos un convocado que haya asistido.';
  end if;
  update public.reunion_participantes set asistio = (id = any (p_asistentes)) where reunion_id = p_id;
  update public.reuniones set estado = 'en_acta' where id = p_id;
  perform public.reunion_anotar(p_id, 'Registró la asistencia',
    (select count(*) from public.reunion_participantes where reunion_id = p_id and asistio) || ' asistentes');
end $$;

-- p_version evita que dos personas se sobrescriban. Devuelve la nueva versión.
create or replace function public.guardar_acta(p_id uuid, p_version int, p_contenido jsonb)
returns int
language plpgsql security definer set search_path = public
as $$
declare v int;
begin
  perform public.reunion_bloquear(p_id, array['en_acta']::public.estado_reunion[]);
  if jsonb_typeof(p_contenido) is distinct from 'object'
     or jsonb_typeof(p_contenido -> 'puntos') is distinct from 'array'
     or jsonb_typeof(p_contenido -> 'anexos') is distinct from 'array' then
    raise exception 'El contenido del acta no es válido.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_contenido -> 'anexos') a
             where coalesce(a ->> 'url', '') !~ '^https://(drive|docs)\.google\.com/[^\s]+$'
                or btrim(coalesce(a ->> 'titulo', '')) = '') then
    raise exception 'Cada anexo necesita un título y un enlace de Google Drive.';
  end if;
  update public.reunion_actas set contenido = p_contenido, version = version + 1
  where reunion_id = p_id and version = p_version
  returning version into v;
  if v is null then
    raise exception 'Otra persona guardó cambios en el acta. Copia lo tuyo y actualiza la página.';
  end if;
  return v;
end $$;

create or replace function public.enviar_acta(p_id uuid)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  r public.reuniones;
  a public.reunion_actas;
  v_anio int;
  v_n int;
  v_hash text;
  v_aprobadores uuid[];
begin
  r := public.reunion_bloquear(p_id, array['en_acta']::public.estado_reunion[]);
  select * into a from public.reunion_actas where reunion_id = p_id;
  if a.contenido is null then
    raise exception 'Guarda el acta antes de enviarla.';
  end if;
  v_aprobadores := array(select public.reunion_aprobadores(p_id));
  if cardinality(v_aprobadores) = 0 then
    raise exception 'Ningún convocado con cuenta activa puede aprobar el acta.';
  end if;

  if r.consecutivo is null then
    v_anio := extract(year from r.inicio at time zone 'America/Bogota')::int;
    insert into public.reunion_consecutivos as k (unidad_id, tipo_id, anio, ultimo)
    values (r.unidad_id, r.tipo_id, v_anio, 1)
    on conflict (unidad_id, tipo_id, anio) do update set ultimo = k.ultimo + 1
    returning k.ultimo into v_n;
    update public.reuniones set anio = v_anio, consecutivo = v_n where id = p_id returning * into r;
  end if;

  v_hash := encode(sha256(convert_to(jsonb_build_object(
    'reunion', jsonb_build_object('id', r.id, 'tipo', r.tipo_id, 'proceso', r.unidad_id,
      'anio', r.anio, 'consecutivo', r.consecutivo, 'asunto', r.asunto,
      'inicio', extract(epoch from r.inicio), 'lugar', r.lugar, 'modalidad', r.modalidad,
      'encargado', r.encargado_nombre),
    'participantes', (select jsonb_agg(jsonb_build_array(p.nombre, p.cargo, p.clase, p.respuesta, p.asistio)
                                       order by p.orden, p.id)
                      from public.reunion_participantes p where p.reunion_id = p_id),
    'acta', a.contenido)::text, 'UTF8')), 'hex');

  update public.reunion_actas
    set ronda = ronda + 1, sha256 = v_hash, enviada_en = now() where reunion_id = p_id;
  update public.reuniones set estado = 'en_revision' where id = p_id;
  perform public.reunion_anotar(p_id, 'Envió el acta a aprobación', 'Revisión ' || a.ronda + 1);
  perform public.reunion_avisar(p_id, v_aprobadores, 'acta_por_aprobar', 'Acta por aprobar: ' || r.asunto,
    case when a.ronda > 0 then 'El acta se corrigió y necesita de nuevo tu aprobación.'
         else 'Revísala, propón cambios o apruébala.' end);
  return v_hash;
end $$;

create or replace function public.retomar_acta(p_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public.reunion_bloquear(p_id, array['en_revision']::public.estado_reunion[]);
  update public.reuniones set estado = 'en_acta' where id = p_id;
  perform public.reunion_anotar(p_id, 'Retomó el acta para corregirla');
end $$;

create or replace function public.observar_acta(p_id uuid, p_texto text)
returns void
language plpgsql security definer set search_path = public
as $$
declare r public.reuniones;
begin
  select * into r from public.reuniones where id = p_id for share;
  if r.id is null or not public.puede_ver_acta(p_id) then
    raise exception 'No estás entre los participantes de esta reunión.';
  end if;
  if r.estado <> 'en_revision' then
    raise exception 'El acta no está en revisión.';
  end if;
  if btrim(coalesce(p_texto, '')) = '' then
    raise exception 'Escribe el cambio que propones.';
  end if;
  insert into public.reunion_observaciones (reunion_id, ronda, autor_id, autor_nombre, texto)
  select p_id, a.ronda, auth.uid(), public.correspondencia_nombre(auth.uid()), btrim(p_texto)
  from public.reunion_actas a where a.reunion_id = p_id;
  perform public.reunion_anotar(p_id, 'Propuso un cambio al acta');
  perform public.reunion_avisar(p_id, array[r.encargado_id], 'acta_novedad',
    'Cambio propuesto: ' || r.asunto, left(btrim(p_texto), 200));
end $$;

create or replace function public.resolver_observacion(p_observacion uuid, p_aceptada boolean, p_respuesta text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  o public.reunion_observaciones;
  r public.reuniones;
begin
  select * into o from public.reunion_observaciones where id = p_observacion;
  r := public.reunion_bloquear(o.reunion_id, array['en_acta', 'en_revision']::public.estado_reunion[]);
  if not p_aceptada and btrim(coalesce(p_respuesta, '')) = '' then
    raise exception 'Explica por qué no se acepta el cambio.';
  end if;
  update public.reunion_observaciones
    set aceptada = p_aceptada, respuesta = nullif(btrim(coalesce(p_respuesta, '')), ''), resuelta_en = now()
    where id = p_observacion and aceptada is null;
  if not found then
    raise exception 'Este cambio ya fue respondido.';
  end if;
  perform public.reunion_anotar(r.id,
    case when p_aceptada then 'Aceptó un cambio' else 'No aceptó un cambio' end, 'De ' || o.autor_nombre);
  perform public.reunion_avisar(r.id, array[o.autor_id], 'acta_novedad',
    case when p_aceptada then 'Cambio aceptado: ' else 'Cambio no aceptado: ' end || r.asunto, p_respuesta);
end $$;

-- p_sha256 es la huella de lo que la persona tiene en pantalla. Devuelve si el
-- acta quedó aprobada por todos.
create or replace function public.aprobar_acta(p_id uuid, p_sha256 text)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  r public.reuniones;
  a public.reunion_actas;
begin
  -- El bloqueo serializa las aprobaciones: la última siempre ve las demás.
  select * into r from public.reuniones where id = p_id for update;
  select * into a from public.reunion_actas where reunion_id = p_id;
  if r.id is null or not exists (select 1 from public.reunion_aprobadores(p_id) u where u = v_uid) then
    raise exception 'Solo aprueban los convocados que asistieron o dejaron excusa.';
  end if;
  if r.estado <> 'en_revision' or a.sha256 is distinct from p_sha256 then
    raise exception 'El acta cambió. Actualiza la página y revísala de nuevo.';
  end if;
  insert into public.reunion_aprobaciones (reunion_id, ronda, usuario_id, usuario_nombre, sha256)
  values (p_id, a.ronda, v_uid, public.correspondencia_nombre(v_uid), a.sha256)
  on conflict do nothing;
  if not found then
    raise exception 'Ya aprobaste esta acta.';
  end if;
  perform public.reunion_anotar(p_id, 'Aprobó el acta');

  if exists (select 1 from public.reunion_aprobadores(p_id) u
             where not exists (select 1 from public.reunion_aprobaciones x
                               where x.reunion_id = p_id and x.ronda = a.ronda and x.usuario_id = u)) then
    return false;
  end if;
  update public.reuniones set estado = 'aprobada' where id = p_id;
  update public.reunion_actas set aprobada_en = now() where reunion_id = p_id;
  perform public.reunion_anotar(p_id, 'El acta quedó aprobada');
  perform public.reunion_avisar(p_id,
    array(select usuario_id from public.reunion_participantes where reunion_id = p_id),
    'acta_novedad', 'Acta aprobada: ' || r.asunto, 'Ya puedes consultarla en el archivo de actas.');
  return true;
end $$;

-- Cada hora. Nunca debe tumbar la migración (ver 0013).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('docunova-reuniones', '5 * * * *',
      $cron$select public.avisar_reuniones();$cron$);
  else
    raise notice 'pg_cron no está disponible: los recordatorios se emiten al abrir el módulo.';
  end if;
exception
  when others then
    raise notice 'No se pudo programar el recordatorio de reuniones (%).', sqlerrm;
end $$;

-- -----------------------------------------------------------------------------
-- 6. Imágenes del acta: bucket privado, sin reemplazo ni borrado para que lo
--    aprobado no cambie. Ruta: <reunion_id>/<uuid>.<ext>
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('reuniones', 'reuniones', false, 5242880, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "reuniones_objetos_insert" on storage.objects;
drop policy if exists "reuniones_objetos_select" on storage.objects;
-- CASE: el ::uuid no debe evaluarse con objetos de otros buckets.
create policy "reuniones_objetos_insert" on storage.objects
  for insert to authenticated
  with check (case when bucket_id = 'reuniones' and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(png|jpg|webp)$'
              then public.puede_redactar_acta(left(name, 36)::uuid) else false end);
create policy "reuniones_objetos_select" on storage.objects
  for select to authenticated
  using (case when bucket_id = 'reuniones' and name ~ '^[0-9a-f-]{36}/'
         then public.puede_ver_acta(left(name, 36)::uuid) else false end);

-- -----------------------------------------------------------------------------
-- 7. RLS y privilegios
-- -----------------------------------------------------------------------------
alter table public.reunion_tipos         enable row level security;
alter table public.reuniones             enable row level security;
alter table public.reunion_participantes enable row level security;
alter table public.reunion_excusas       enable row level security;
alter table public.reunion_actas         enable row level security;
alter table public.reunion_observaciones enable row level security;
alter table public.reunion_aprobaciones  enable row level security;
alter table public.reunion_bitacora      enable row level security;
alter table public.reunion_consecutivos  enable row level security;

create policy "reunion_tipos_select" on public.reunion_tipos
  for select to authenticated using (public.es_lector());
create policy "reunion_tipos_insert" on public.reunion_tipos
  for insert to authenticated with check (public.puede_aprobar_trd());
create policy "reunion_tipos_update" on public.reunion_tipos
  for update to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());
create policy "reuniones_select" on public.reuniones
  for select to authenticated using (public.es_lector());
create policy "reunion_participantes_select" on public.reunion_participantes
  for select to authenticated using (public.puede_ver_acta(reunion_id));
create policy "reunion_excusas_select" on public.reunion_excusas
  for select to authenticated
  using (usuario_id = auth.uid() or public.puede_gestionar_reunion(reunion_id));
create policy "reunion_actas_select" on public.reunion_actas
  for select to authenticated using (public.puede_ver_acta(reunion_id));
create policy "reunion_observaciones_select" on public.reunion_observaciones
  for select to authenticated using (public.puede_ver_acta(reunion_id));
create policy "reunion_aprobaciones_select" on public.reunion_aprobaciones
  for select to authenticated using (public.puede_ver_acta(reunion_id));
create policy "reunion_bitacora_select" on public.reunion_bitacora
  for select to authenticated using (public.puede_ver_acta(reunion_id));

revoke all on public.reunion_tipos, public.reuniones, public.reunion_participantes,
  public.reunion_excusas, public.reunion_actas, public.reunion_observaciones,
  public.reunion_aprobaciones, public.reunion_bitacora, public.reunion_consecutivos
  from anon, authenticated;
grant select on public.reunion_tipos, public.reuniones, public.reunion_participantes,
  public.reunion_excusas, public.reunion_actas, public.reunion_observaciones,
  public.reunion_aprobaciones, public.reunion_bitacora to authenticated;
grant insert, update on public.reunion_tipos to authenticated;

-- Internas: ni siquiera un usuario autenticado puede invocarlas.
revoke all on function
  public.reunion_anotar(uuid, text, text),
  public.reunion_avisar(uuid, uuid[], text, text, text),
  public.reunion_fecha(timestamptz),
  public.reunion_bloquear(uuid, public.estado_reunion[]),
  public.reunion_aprobadores(uuid),
  public.reunion_fijar_participantes(uuid, uuid[], jsonb)
  from public, anon, authenticated;

revoke all on function
  public.puede_convocar_reuniones(),
  public.puede_gestionar_reunion(uuid),
  public.puede_ver_acta(uuid),
  public.puede_redactar_acta(uuid),
  public.listar_directorio_reuniones(),
  public.buscar_actas(text),
  public.guardar_reunion(uuid, jsonb),
  public.cancelar_reunion(uuid, text, boolean),
  public.responder_reunion(uuid, boolean, text),
  public.anotar_calendar_reunion(uuid, text, text, text[]),
  public.avisar_reuniones(),
  public.recordar_reunion(uuid),
  public.registrar_asistencia(uuid, uuid[]),
  public.guardar_acta(uuid, int, jsonb),
  public.enviar_acta(uuid),
  public.retomar_acta(uuid),
  public.observar_acta(uuid, text),
  public.resolver_observacion(uuid, boolean, text),
  public.aprobar_acta(uuid, text)
  from public, anon;
grant execute on function
  public.puede_convocar_reuniones(),
  public.puede_gestionar_reunion(uuid),
  public.puede_ver_acta(uuid),
  public.puede_redactar_acta(uuid),
  public.listar_directorio_reuniones(),
  public.buscar_actas(text),
  public.guardar_reunion(uuid, jsonb),
  public.cancelar_reunion(uuid, text, boolean),
  public.responder_reunion(uuid, boolean, text),
  public.anotar_calendar_reunion(uuid, text, text, text[]),
  public.avisar_reuniones(),
  public.recordar_reunion(uuid),
  public.registrar_asistencia(uuid, uuid[]),
  public.guardar_acta(uuid, int, jsonb),
  public.enviar_acta(uuid),
  public.retomar_acta(uuid),
  public.observar_acta(uuid, text),
  public.resolver_observacion(uuid, boolean, text),
  public.aprobar_acta(uuid, text)
  to authenticated;

NOTIFY pgrst, 'reload schema';

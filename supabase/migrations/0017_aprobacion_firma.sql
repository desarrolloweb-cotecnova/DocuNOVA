-- =============================================================================
-- DocuNOVA — 0017 Flujo de aprobación y firma electrónica simple (spec 009)
-- Lo diligenciado/adjuntado (registros) pasa por aprobadores en secuencia. Al
-- aprobar se firma (firmante, rol, fecha, IP, hash SHA-256). Firmas y bitácora
-- son append-only. Toda la lógica vive en funciones SECURITY DEFINER que validan
-- al actor con auth.uid(); el cliente solo lee (RLS) e invoca. Depende de 0015.
-- =============================================================================

-- Avisos del flujo (los valores nuevos no se usan dentro de esta migración).
-- Solo si existe el módulo de notificaciones (0006): en algunas instalaciones
-- no se aplicó, y el flujo debe funcionar igual sin avisos.
do $$
begin
  if exists (select 1 from pg_type
             where typname = 'tipo_notificacion'
               and typnamespace = 'public'::regnamespace) then
    execute $q$alter type public.tipo_notificacion add value if not exists 'aprobacion_pendiente'$q$;
    execute $q$alter type public.tipo_notificacion add value if not exists 'aprobacion_aprobada'$q$;
    execute $q$alter type public.tipo_notificacion add value if not exists 'aprobacion_rechazada'$q$;
  end if;
end $$;

-- SHA-256 del archivo según Drive, guardado al cargarlo (base del hash firmado).
alter table public.registros
  add column if not exists archivo_sha256 text;

create type public.estado_solicitud as enum ('en_curso', 'aprobada', 'rechazada');
create type public.estado_paso as enum ('pendiente', 'aprobado', 'rechazado');

-- -----------------------------------------------------------------------------
-- 1. Tablas
-- -----------------------------------------------------------------------------
create table public.aprobacion_solicitudes (
  id          uuid primary key default gen_random_uuid(),
  registro_id uuid not null references public.registros (id) on delete restrict,
  estado      public.estado_solicitud not null default 'en_curso',
  paso_actual int not null default 1,
  creado_por  uuid not null references public.perfiles (usuario_id) on delete restrict,
  creado_en   timestamptz not null default now(),
  cerrado_en  timestamptz
);
create index aprobacion_solicitudes_registro_idx on public.aprobacion_solicitudes (registro_id);
-- CA-2: a lo sumo un flujo en curso o aprobado por registro.
create unique index aprobacion_solicitudes_vigente_idx
  on public.aprobacion_solicitudes (registro_id)
  where estado in ('en_curso', 'aprobada');

create table public.aprobacion_pasos (
  id           uuid primary key default gen_random_uuid(),
  solicitud_id uuid not null references public.aprobacion_solicitudes (id) on delete restrict,
  orden        int not null check (orden >= 1),
  aprobador_id uuid not null references public.perfiles (usuario_id) on delete restrict,
  estado       public.estado_paso not null default 'pendiente',
  comentario   text,
  decidido_en  timestamptz,
  unique (solicitud_id, orden)
);
create index aprobacion_pasos_aprobador_idx on public.aprobacion_pasos (aprobador_id, estado);

create table public.firmas (
  id              uuid primary key default gen_random_uuid(),
  paso_id         uuid not null unique references public.aprobacion_pasos (id) on delete restrict,
  solicitud_id    uuid not null references public.aprobacion_solicitudes (id) on delete restrict,
  registro_id     uuid not null references public.registros (id) on delete restrict,
  firmante_id     uuid not null references public.perfiles (usuario_id) on delete restrict,
  firmante_nombre text not null,
  rol             text not null,
  tipo_firma      text not null default 'simple',  -- extensión: 'certificada'
  hash_sha256     text not null,
  ip              text,
  firmado_en      timestamptz not null default now()
);

create table public.aprobacion_bitacora (
  id           bigint generated always as identity primary key,
  solicitud_id uuid not null references public.aprobacion_solicitudes (id) on delete restrict,
  registro_id  uuid not null,
  actor_id     uuid,
  accion       text not null,   -- enviada | aprobado | rechazado | aprobada
  detalle      jsonb not null default '{}'::jsonb,
  creado_en    timestamptz not null default now()
);

-- CA-7: firmas y bitácora no admiten UPDATE ni DELETE, ni siquiera desde
-- funciones SECURITY DEFINER.
create or replace function public.bloquear_modificacion()
returns trigger language plpgsql as $$
begin
  raise exception 'La tabla % es de solo inserción (append-only).', tg_table_name;
end $$;

create trigger firmas_append_only
  before update or delete on public.firmas
  for each row execute function public.bloquear_modificacion();
create trigger aprobacion_bitacora_append_only
  before update or delete on public.aprobacion_bitacora
  for each row execute function public.bloquear_modificacion();

-- -----------------------------------------------------------------------------
-- 2. Hash del contenido del registro (CA-6)
-- -----------------------------------------------------------------------------
create or replace function public.hash_registro(p_registro uuid)
returns text
language sql stable security definer set search_path = public
as $$
  select encode(sha256(convert_to(
    r.id::text || '|' || r.documento_id::text || '|' ||
    coalesce(r.drive_file_id, '') || '|' || coalesce(r.archivo_sha256, '') || '|' ||
    r.datos_formulario::text,
  'UTF8')), 'hex')
  from public.registros r where r.id = p_registro
$$;

-- Con un flujo en curso o aprobado, el contenido del registro queda congelado.
create or replace function public.congelar_registro_en_flujo()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (new.datos_formulario is distinct from old.datos_formulario
      or new.drive_file_id is distinct from old.drive_file_id
      or new.archivo_sha256 is distinct from old.archivo_sha256)
     and exists (select 1 from public.aprobacion_solicitudes s
                 where s.registro_id = old.id and s.estado in ('en_curso', 'aprobada')) then
    raise exception 'El registro está en aprobación o aprobado; su contenido no puede cambiar.';
  end if;
  return new;
end $$;

create trigger registros_congelar_en_flujo
  before update on public.registros
  for each row execute function public.congelar_registro_en_flujo();

-- -----------------------------------------------------------------------------
-- 3. Lógica del flujo
-- -----------------------------------------------------------------------------
create or replace function public.implicado_en_solicitud(p_solicitud uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.puede_aprobar_trd()
      or exists (select 1 from public.aprobacion_solicitudes s
                 join public.registros r on r.id = s.registro_id
                 where s.id = p_solicitud and r.usuario_id = auth.uid())
      or exists (select 1 from public.aprobacion_pasos p
                 where p.solicitud_id = p_solicitud and p.aprobador_id = auth.uid())
$$;

-- CA-1 / CA-2: envía un registro a aprobación con aprobadores en orden.
create or replace function public.enviar_a_aprobacion(
  p_registro uuid,
  p_aprobadores uuid[]
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_reg public.registros;
  v_sol uuid;
  v_i int;
begin
  select * into v_reg from public.registros where id = p_registro;
  if v_reg.id is null then
    raise exception 'El registro no existe.';
  end if;
  if v_reg.usuario_id <> v_uid and not public.puede_aprobar_trd() then
    raise exception 'Solo el autor o un administrador puede enviar el registro a aprobación.';
  end if;
  if v_reg.estado = 'anulado' then
    raise exception 'El registro está anulado.';
  end if;
  if exists (select 1 from public.aprobacion_solicitudes
             where registro_id = p_registro and estado in ('en_curso', 'aprobada')) then
    raise exception 'El registro ya tiene un flujo en curso o aprobado.';
  end if;
  if coalesce(array_length(p_aprobadores, 1), 0) = 0 or array_length(p_aprobadores, 1) > 10 then
    raise exception 'Elige entre 1 y 10 aprobadores.';
  end if;
  if (select count(distinct a) from unnest(p_aprobadores) a) <> array_length(p_aprobadores, 1) then
    raise exception 'Un aprobador no puede repetirse.';
  end if;
  if v_reg.usuario_id = any (p_aprobadores) then
    raise exception 'El autor no puede aprobar su propio registro.';
  end if;
  if exists (select 1 from unnest(p_aprobadores) a
             where not exists (select 1 from public.perfiles p
                               where p.usuario_id = a and p.activo
                                 and p.rol in ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador'))) then
    raise exception 'Todos los aprobadores deben ser usuarios activos con rol de trabajo.';
  end if;

  insert into public.aprobacion_solicitudes (registro_id, creado_por)
  values (p_registro, v_uid) returning id into v_sol;

  for v_i in 1 .. array_length(p_aprobadores, 1) loop
    insert into public.aprobacion_pasos (solicitud_id, orden, aprobador_id)
    values (v_sol, v_i, p_aprobadores[v_i]);
  end loop;

  insert into public.aprobacion_bitacora (solicitud_id, registro_id, actor_id, accion, detalle)
  values (v_sol, p_registro, v_uid, 'enviada', jsonb_build_object('aprobadores', p_aprobadores));

  return v_sol;
end $$;

-- CA-3 / CA-4 / CA-5: el aprobador en turno aprueba (y firma) o rechaza.
-- Devuelve el nuevo estado y, si sigue en curso, el siguiente aprobador.
create or replace function public.decidir_aprobacion(
  p_solicitud uuid,
  p_aprobar boolean,
  p_comentario text,
  p_ip text
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_sol public.aprobacion_solicitudes;
  v_paso public.aprobacion_pasos;
  v_total int;
  v_nombre text;
  v_hash text;
  v_siguiente uuid;
begin
  select * into v_sol from public.aprobacion_solicitudes where id = p_solicitud for update;
  if v_sol.id is null or v_sol.estado <> 'en_curso' then
    raise exception 'La solicitud no está en curso.';
  end if;
  select * into v_paso from public.aprobacion_pasos
  where solicitud_id = p_solicitud and orden = v_sol.paso_actual;
  if v_paso.aprobador_id is distinct from v_uid then
    raise exception 'No es tu turno para decidir esta solicitud.';
  end if;

  if not p_aprobar then
    if coalesce(btrim(p_comentario), '') = '' then
      raise exception 'Para rechazar escribe el motivo.';
    end if;
    update public.aprobacion_pasos
      set estado = 'rechazado', comentario = btrim(p_comentario), decidido_en = now()
      where id = v_paso.id;
    update public.aprobacion_solicitudes
      set estado = 'rechazada', cerrado_en = now() where id = p_solicitud;
    insert into public.aprobacion_bitacora (solicitud_id, registro_id, actor_id, accion, detalle)
    values (p_solicitud, v_sol.registro_id, v_uid, 'rechazado',
            jsonb_build_object('orden', v_paso.orden, 'comentario', btrim(p_comentario)));
    return jsonb_build_object('estado', 'rechazada');
  end if;

  select coalesce(nullif(btrim(nombre_completo), ''), email) into v_nombre
  from public.perfiles where usuario_id = v_uid;
  v_hash := public.hash_registro(v_sol.registro_id);

  update public.aprobacion_pasos
    set estado = 'aprobado', comentario = nullif(btrim(coalesce(p_comentario, '')), ''),
        decidido_en = now()
    where id = v_paso.id;
  insert into public.firmas
    (paso_id, solicitud_id, registro_id, firmante_id, firmante_nombre, rol, hash_sha256, ip)
  values
    (v_paso.id, p_solicitud, v_sol.registro_id, v_uid, v_nombre,
     coalesce(public.rol_actual()::text, ''), v_hash, nullif(btrim(coalesce(p_ip, '')), ''));
  insert into public.aprobacion_bitacora (solicitud_id, registro_id, actor_id, accion, detalle)
  values (p_solicitud, v_sol.registro_id, v_uid, 'aprobado',
          jsonb_build_object('orden', v_paso.orden, 'hash', v_hash));

  select count(*) into v_total from public.aprobacion_pasos where solicitud_id = p_solicitud;
  if v_paso.orden >= v_total then
    update public.aprobacion_solicitudes
      set estado = 'aprobada', cerrado_en = now() where id = p_solicitud;
    update public.registros set estado = 'completado' where id = v_sol.registro_id;
    insert into public.aprobacion_bitacora (solicitud_id, registro_id, actor_id, accion)
    values (p_solicitud, v_sol.registro_id, v_uid, 'aprobada');
    return jsonb_build_object('estado', 'aprobada');
  end if;

  update public.aprobacion_solicitudes set paso_actual = paso_actual + 1 where id = p_solicitud;
  select aprobador_id into v_siguiente from public.aprobacion_pasos
  where solicitud_id = p_solicitud and orden = v_paso.orden + 1;
  return jsonb_build_object('estado', 'en_curso', 'siguiente', v_siguiente);
end $$;

revoke all on function public.enviar_a_aprobacion(uuid, uuid[]) from public, anon;
revoke all on function public.decidir_aprobacion(uuid, boolean, text, text) from public, anon;
revoke all on function public.hash_registro(uuid) from public, anon;
grant execute on function public.enviar_a_aprobacion(uuid, uuid[]) to authenticated;
grant execute on function public.decidir_aprobacion(uuid, boolean, text, text) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. RLS: solo lectura para los implicados (CA-9). Sin políticas de escritura:
--    todo cambio pasa por las funciones de arriba.
-- -----------------------------------------------------------------------------
alter table public.aprobacion_solicitudes enable row level security;
alter table public.aprobacion_pasos       enable row level security;
alter table public.firmas                 enable row level security;
alter table public.aprobacion_bitacora    enable row level security;

create policy "aprobacion_solicitudes_select" on public.aprobacion_solicitudes
  for select to authenticated using (public.implicado_en_solicitud(id));
create policy "aprobacion_pasos_select" on public.aprobacion_pasos
  for select to authenticated using (public.implicado_en_solicitud(solicitud_id));
create policy "firmas_select" on public.firmas
  for select to authenticated using (public.implicado_en_solicitud(solicitud_id));
create policy "aprobacion_bitacora_select" on public.aprobacion_bitacora
  for select to authenticated using (public.implicado_en_solicitud(solicitud_id));

-- Los aprobadores deben poder leer el registro que firman (además del autor).
-- Función SECURITY DEFINER para no encadenar políticas RLS entre tablas.
create or replace function public.es_aprobador_de_registro(p_registro uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.aprobacion_solicitudes s
                 join public.aprobacion_pasos p on p.solicitud_id = s.id
                 where s.registro_id = p_registro and p.aprobador_id = auth.uid())
$$;

create policy "registros_select_aprobador" on public.registros
  for select to authenticated
  using (public.es_aprobador_de_registro(id));

NOTIFY pgrst, 'reload schema';

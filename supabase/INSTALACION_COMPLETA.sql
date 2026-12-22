-- =============================================================================
-- DocuNOVA — INSTALACIÓN COMPLETA (generado desde supabase/migrations/)
-- Pega TODO este archivo en el SQL Editor de Supabase y presiona RUN una vez.
-- Regenerar con: node scripts/build-installer.mjs
--
-- PASO 0 (limpieza): elimina cualquier objeto de DocuNOVA de un intento previo
-- (esquema nuevo y también el antiguo), para que la instalación sea siempre
-- limpia. No afecta el esquema `auth` (Google/MFA) ni nada ajeno a DocuNOVA.
-- =============================================================================

drop trigger if exists on_auth_user_created on auth.users;

-- Políticas de almacenamiento (bucket 'memoria'): se recrean en la migración.
drop policy if exists "memoria_objetos_insert" on storage.objects;
drop policy if exists "memoria_objetos_update" on storage.objects;
drop policy if exists "memoria_objetos_delete" on storage.objects;
drop policy if exists "memoria_objetos_select" on storage.objects;

-- Tablas del esquema NUEVO
drop table if exists
  public.memoria_documentos,
  public.memoria_componentes,
  public.notificaciones,
  public.registros,
  public.documentos,
  public.aprobaciones_trd,
  public.series,
  public.responsables_oficina,
  public.datos_personales,
  public.usuarios_semilla,
  public.oficinas,
  public.perfiles,
  public.unidades
  cascade;

-- Tablas del esquema ANTIGUO (por si se actualiza desde una versión previa)
drop table if exists
  public.notificaciones,
  public.auditoria,
  public.firmas,
  public.aprobacion_pasos,
  public.aprobacion_solicitudes,
  public.documentos_old,
  public.expedientes,
  public.datos_sensibles,
  public.subseries,
  public.oficinas_productoras,
  public.procesos,
  public.macroprocesos,
  public.ejes,
  public.profiles,
  public.dependencias
  cascade;

-- Funciones (nuevas y antiguas)
drop function if exists
  public.handle_new_user(),
  public.proteger_privilegios_perfil(),
  public.proteger_estado_trd(),
  public.tocar_actualizado(),
  public.rol_actual(),
  public.es_admin_usuarios(),
  public.puede_aprobar_trd(),
  public.puede_elaborar(),
  public.puede_crear_registros(),
  public.es_lector(),
  public.current_user_role(),
  public.current_user_proceso(),
  public.is_archivo_admin(),
  public.is_super_admin(),
  public.can_manage_proceso(uuid),
  public.protect_profile_privileges()
  cascade;

-- Tipos (nuevos y antiguos)
drop type if exists
  public.categoria_memoria,
  public.visibilidad_memoria,
  public.estado_memoria,
  public.tipo_notificacion,
  public.estado_registro,
  public.estado_documento,
  public.tipo_documento,
  public.estado_trd,
  public.nivel_serie,
  public.tipo_unidad,
  public.rol_usuario,
  public.user_role
  cascade;

-- =============================================================================
-- Migraciones (en orden)
-- =============================================================================


-- >>>>>>>>>> 0001_fundacion.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0001 Fundación (rediseño)
-- Modelo base: organización (unidades/oficinas), perfiles de usuario con roles,
-- datos personales sensibles aparte (habeas data — Ley 1581 de 2012) y
-- pre-registro (usuarios_semilla). RLS activa por defecto; rol por defecto
-- 'pendiente' (mínimo privilegio: sin acceso hasta que se asigne un rol).
--
-- El segundo factor (TOTP) NO vive aquí: es MFA nativo de Supabase (esquema
-- `auth`, nivel de sesión aal2). Esta migración no toca el esquema `auth`.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enumeraciones
-- -----------------------------------------------------------------------------
-- Roles del sistema (deben coincidir con src/lib/roles.ts).
create type public.rol_usuario as enum (
  'superadmin',     -- administra todo (usuarios, TRD, documentos)
  'rector',         -- igual que superadmin en capacidades de gestión
  'administrador',  -- aprueba TRD y crea documentos; no edita roles de usuarios
  'gestor',         -- elabora TRD y documentos; no aprueba
  'colaborador',    -- solo crea registros
  'consulta',       -- solo lectura
  'pendiente'       -- sin acceso, a la espera de asignación de rol (por defecto)
);

-- Tipo de nodo en el catálogo organizacional.
create type public.tipo_unidad as enum ('eje', 'macroproceso', 'proceso');

-- -----------------------------------------------------------------------------
-- 2. Catálogo organizacional (árbol autorreferente): eje -> macroproceso ->
--    proceso. Reemplaza las antiguas tablas ejes/macroprocesos/procesos.
-- -----------------------------------------------------------------------------
create table public.unidades (
  id        uuid primary key default gen_random_uuid(),
  tipo      public.tipo_unidad not null,
  codigo    text not null unique,
  nombre    text not null,
  padre_id  uuid references public.unidades (id) on delete restrict,
  activo    boolean not null default true,
  creado_en timestamptz not null default now(),
  -- Un eje no tiene padre; macroprocesos y procesos sí.
  constraint unidades_padre_coherente check (
    (tipo = 'eje' and padre_id is null)
    or (tipo <> 'eje' and padre_id is not null)
  )
);
create index unidades_padre_idx on public.unidades (padre_id);

comment on table public.unidades is
  'Catálogo organizacional de Cotecnova (ejes, macroprocesos y procesos).';

-- -----------------------------------------------------------------------------
-- 3. Oficinas productoras (dependencias que producen documentos).
-- -----------------------------------------------------------------------------
create table public.oficinas (
  id                uuid primary key default gen_random_uuid(),
  unidad_id         uuid not null references public.unidades (id) on delete restrict,
  codigo            text not null unique,
  nombre            text not null,
  ubicacion_fisica  text,
  ubicacion_digital text,
  activo            boolean not null default true,
  creado_en         timestamptz not null default now()
);
create index oficinas_unidad_idx on public.oficinas (unidad_id);

comment on table public.oficinas is
  'Oficinas/dependencias productoras de documentos, ancladas a un proceso.';

-- -----------------------------------------------------------------------------
-- 4. Perfiles (1:1 con auth.users). Sin PII sensible (ver datos_personales).
-- -----------------------------------------------------------------------------
create table public.perfiles (
  usuario_id      uuid primary key references auth.users (id) on delete cascade,
  email           text not null,
  nombre_completo text,
  titulo_cargo    text,
  supervisor_id   uuid references public.perfiles (usuario_id) on delete set null,
  es_responsable  boolean not null default false,
  activo          boolean not null default false,          -- nace inactivo
  rol             public.rol_usuario not null default 'pendiente',
  unidad_id       uuid references public.unidades (id) on delete set null,
  foto_url        text,
  creado_en       timestamptz not null default now(),
  actualizado_en  timestamptz not null default now()
);
create index perfiles_unidad_idx on public.perfiles (unidad_id);
create index perfiles_rol_idx on public.perfiles (rol);

comment on table public.perfiles is
  'Perfil de cada empleado (1:1 con auth.users). Rol por defecto: pendiente.';

-- -----------------------------------------------------------------------------
-- 5. Datos personales sensibles (cédula). Tabla aparte para poder ocultarla de
--    los listados generales con RLS: solo el dueño y superadmin/rector.
-- -----------------------------------------------------------------------------
create table public.datos_personales (
  usuario_id       uuid primary key references public.perfiles (usuario_id) on delete cascade,
  numero_documento text,
  actualizado_en   timestamptz not null default now()
);

comment on table public.datos_personales is
  'Datos personales reservados (Ley 1581/2012). Acceso: dueño y admin de usuarios.';

-- -----------------------------------------------------------------------------
-- 6. Responsables de oficina (asignación N:M perfiles<->oficinas).
-- -----------------------------------------------------------------------------
create table public.responsables_oficina (
  id           uuid primary key default gen_random_uuid(),
  oficina_id   uuid not null references public.oficinas (id) on delete cascade,
  usuario_id   uuid not null references public.perfiles (usuario_id) on delete cascade,
  es_principal boolean not null default false,
  creado_en    timestamptz not null default now(),
  unique (oficina_id, usuario_id)
);
create index responsables_usuario_idx on public.responsables_oficina (usuario_id);
-- Como máximo un responsable principal por oficina.
create unique index responsables_principal_idx
  on public.responsables_oficina (oficina_id) where es_principal;

-- -----------------------------------------------------------------------------
-- 7. Pre-registro (semilla): datos conocidos de un empleado ANTES de su primer
--    login. El perfil real lo crea el trigger handle_new_user al iniciar sesión.
--    Contiene numero_documento -> sensible: RLS solo admin de usuarios.
-- -----------------------------------------------------------------------------
create table public.usuarios_semilla (
  email            text primary key,
  nombre           text not null,
  numero_documento text,
  rol              public.rol_usuario not null default 'pendiente',
  unidad_id        uuid references public.unidades (id) on delete set null,
  oficina_id       uuid references public.oficinas (id) on delete set null,
  notas            text,
  creado_en        timestamptz not null default now()
);

comment on table public.usuarios_semilla is
  'Pre-registro de empleados. El perfil real se crea al primer login (trigger).';

-- -----------------------------------------------------------------------------
-- 8. Funciones auxiliares para RLS. SECURITY DEFINER para leer el rol sin
--    provocar recursión en las políticas de la propia tabla perfiles.
--    rol_actual() filtra por `activo`: un usuario inactivo o 'pendiente'
--    devuelve NULL y, por tanto, no supera ninguna comprobación de capacidad.
-- -----------------------------------------------------------------------------
create or replace function public.rol_actual()
returns public.rol_usuario
language sql stable security definer set search_path = public
as $$
  select rol from public.perfiles where usuario_id = auth.uid() and activo
$$;

-- Administra usuarios (edita rol/activo): solo superadmin y rector.
create or replace function public.es_admin_usuarios()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.rol_actual() in ('superadmin', 'rector')
$$;

-- Aprueba TRD y crea documentos.
create or replace function public.puede_aprobar_trd()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.rol_actual() in ('superadmin', 'rector', 'administrador')
$$;

-- Elabora TRD y crea/edita documentos (incluye gestor; no aprueba).
create or replace function public.puede_elaborar()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.rol_actual() in ('superadmin', 'rector', 'administrador', 'gestor')
$$;

-- Crea registros (incluye colaborador).
create or replace function public.puede_crear_registros()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.rol_actual() in
    ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador')
$$;

-- Cualquier rol asignado y activo (bloquea 'pendiente' e inactivos).
create or replace function public.es_lector()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.rol_actual() is not null
$$;

-- Función genérica para mantener actualizado_en (reutilizada por 0002/0003).
create or replace function public.tocar_actualizado()
returns trigger
language plpgsql
as $$
begin
  new.actualizado_en := now();
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- 9. Trigger: crear perfil automáticamente al registrarse un usuario.
--    - Por defecto: rol 'pendiente', inactivo.
--    - Bootstrap: desarrolloweb@cotecnova.edu.co -> superadmin activo.
--    - Si hay fila en usuarios_semilla: toma rol/unidad/nombre y activa.
-- -----------------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email   text := lower(new.email);
  v_semilla public.usuarios_semilla%rowtype;
  v_rol     public.rol_usuario := 'pendiente';
  v_activo  boolean := false;
  v_nombre  text;
  v_unidad  uuid;
  v_doc     text;
begin
  v_nombre := coalesce(
    new.raw_user_meta_data ->> 'full_name',
    new.raw_user_meta_data ->> 'name',
    new.email
  );

  if v_email = 'desarrolloweb@cotecnova.edu.co' then
    -- Super administrador: única cuenta que nace ACTIVA (activa a las demás).
    v_rol := 'superadmin';
    v_activo := true;
  else
    select * into v_semilla from public.usuarios_semilla where email = v_email;
    if found then
      v_rol := v_semilla.rol;
      v_nombre := coalesce(v_semilla.nombre, v_nombre);
      v_unidad := v_semilla.unidad_id;
      v_doc := v_semilla.numero_documento;
      -- Empleado pre-registrado con rol asignado -> entra activo.
      v_activo := (v_semilla.rol <> 'pendiente');
    end if;
  end if;

  insert into public.perfiles
    (usuario_id, email, nombre_completo, rol, unidad_id, activo)
  values
    (new.id, new.email, v_nombre, v_rol, v_unidad, v_activo);

  if v_doc is not null then
    insert into public.datos_personales (usuario_id, numero_documento)
    values (new.id, v_doc)
    on conflict (usuario_id) do update set numero_documento = excluded.numero_documento;
  end if;

  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function public.handle_new_user();

-- -----------------------------------------------------------------------------
-- 10. Guard anti-escalada: un usuario que no sea admin de usuarios
--     (superadmin/rector) no puede cambiar campos privilegiados de ningún
--     perfil, ni siquiera el suyo (aunque la política le deje editar el nombre).
-- -----------------------------------------------------------------------------
create or replace function public.proteger_privilegios_perfil()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.es_admin_usuarios() then
    new.rol := old.rol;
    new.activo := old.activo;
    new.unidad_id := old.unidad_id;
    new.es_responsable := old.es_responsable;
  end if;
  new.actualizado_en := now();
  return new;
end;
$$;

create trigger perfiles_proteger_before_update
  before update on public.perfiles
  for each row
  execute function public.proteger_privilegios_perfil();

-- -----------------------------------------------------------------------------
-- 11. Row Level Security
-- -----------------------------------------------------------------------------
alter table public.unidades enable row level security;
alter table public.oficinas enable row level security;
alter table public.perfiles enable row level security;
alter table public.datos_personales enable row level security;
alter table public.responsables_oficina enable row level security;
alter table public.usuarios_semilla enable row level security;

-- perfiles: cada quien ve el suyo; los aprobadores (admin+) ven todos.
create policy "perfiles_select" on public.perfiles
  for select to authenticated
  using (usuario_id = auth.uid() or public.puede_aprobar_trd());

-- perfiles: el propio perfil (campos no privilegiados, ver guard) o el admin
-- de usuarios (rol/activo/unidad). El INSERT lo hace el trigger, no el cliente.
create policy "perfiles_update" on public.perfiles
  for update to authenticated
  using (usuario_id = auth.uid() or public.es_admin_usuarios())
  with check (usuario_id = auth.uid() or public.es_admin_usuarios());

-- datos_personales: el dueño y el admin de usuarios (leer y escribir su propia
-- fila; el admin, cualquiera).
create policy "datos_personales_select" on public.datos_personales
  for select to authenticated
  using (usuario_id = auth.uid() or public.es_admin_usuarios());
create policy "datos_personales_write" on public.datos_personales
  for all to authenticated
  using (usuario_id = auth.uid() or public.es_admin_usuarios())
  with check (usuario_id = auth.uid() or public.es_admin_usuarios());

-- unidades / oficinas / responsables: lectura para cualquier rol activo;
-- escritura para aprobadores (admin+).
create policy "unidades_select" on public.unidades
  for select to authenticated using (public.es_lector());
create policy "unidades_write" on public.unidades
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());

create policy "oficinas_select" on public.oficinas
  for select to authenticated using (public.es_lector());
create policy "oficinas_write" on public.oficinas
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());

create policy "responsables_select" on public.responsables_oficina
  for select to authenticated using (public.es_lector());
create policy "responsables_write" on public.responsables_oficina
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());

-- usuarios_semilla (contiene cédulas): solo el admin de usuarios.
create policy "semilla_admin" on public.usuarios_semilla
  for all to authenticated
  using (public.es_admin_usuarios()) with check (public.es_admin_usuarios());

-- -----------------------------------------------------------------------------
-- 12. Privilegios de tabla (la RLS sigue gobernando el acceso por fila).
-- -----------------------------------------------------------------------------
grant usage on schema public to authenticated;
grant select, update on public.perfiles to authenticated;
grant select, insert, update, delete on public.datos_personales to authenticated;
grant select, insert, update, delete on public.unidades to authenticated;
grant select, insert, update, delete on public.oficinas to authenticated;
grant select, insert, update, delete on public.responsables_oficina to authenticated;
grant select, insert, update, delete on public.usuarios_semilla to authenticated;


-- >>>>>>>>>> 0002_trd.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0002 TRD (Tablas de Retención Documental)
-- Series como árbol autorreferente (serie -> subserie -> tipo) y bitácora de
-- aprobación por oficina. Depende de 0001 (oficinas, perfiles, helpers RLS).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enumeraciones
-- -----------------------------------------------------------------------------
create type public.nivel_serie as enum ('serie', 'subserie', 'tipo');
create type public.estado_trd as enum
  ('borrador', 'en_revision', 'aprobado', 'rechazado');

-- -----------------------------------------------------------------------------
-- 2. Series documentales (árbol autorreferente por oficina).
-- -----------------------------------------------------------------------------
create table public.series (
  id                uuid primary key default gen_random_uuid(),
  oficina_id        uuid not null references public.oficinas (id) on delete restrict,
  padre_id          uuid references public.series (id) on delete cascade,
  codigo            text not null,
  nombre            text not null,
  nivel             public.nivel_serie not null,
  -- Soportes
  soporte_fisico    boolean not null default false,
  soporte_digital   boolean not null default false,
  -- Retención (años)
  anios_gestion     int,
  anios_central     int,
  -- Disposición final
  disp_conservacion boolean not null default false,
  disp_seleccion    boolean not null default false,
  disp_eliminacion  boolean not null default false,
  disp_digital      boolean not null default false,
  procedimiento     text,
  -- Estado del flujo de aprobación de la TRD de la oficina
  estado_aprobacion public.estado_trd not null default 'borrador',
  version           int not null default 1,
  creado_en         timestamptz not null default now(),
  actualizado_en    timestamptz not null default now(),
  unique (oficina_id, codigo, nivel)
);
create index series_oficina_idx on public.series (oficina_id);
create index series_padre_idx on public.series (padre_id);

comment on table public.series is
  'Entradas de la TRD (series, subseries y tipos documentales) por oficina.';

create trigger series_tocar_before_update
  before update on public.series
  for each row execute function public.tocar_actualizado();

-- -----------------------------------------------------------------------------
-- 3. Bitácora de aprobación de la TRD (append-only) por oficina.
-- -----------------------------------------------------------------------------
create table public.aprobaciones_trd (
  id         uuid primary key default gen_random_uuid(),
  oficina_id uuid not null references public.oficinas (id) on delete cascade,
  estado     public.estado_trd not null,
  usuario_id uuid references public.perfiles (usuario_id) on delete set null,
  comentario text,
  creado_en  timestamptz not null default now()
);
create index aprobaciones_trd_oficina_idx on public.aprobaciones_trd (oficina_id);

comment on table public.aprobaciones_trd is
  'Historial de cambios de estado de la TRD de una oficina (solo inserciones).';

-- -----------------------------------------------------------------------------
-- 4. Protección del estado de aprobación: solo un aprobador (admin+) puede
--    pasar una serie a 'aprobado' o 'rechazado'. El gestor elabora pero no
--    aprueba.
-- -----------------------------------------------------------------------------
create or replace function public.proteger_estado_trd()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.estado_aprobacion in ('aprobado', 'rechazado')
     and old.estado_aprobacion is distinct from new.estado_aprobacion
     and not public.puede_aprobar_trd() then
    raise exception 'Solo un aprobador puede aprobar o rechazar la TRD';
  end if;
  return new;
end;
$$;

create trigger series_proteger_estado_before_update
  before update on public.series
  for each row execute function public.proteger_estado_trd();

-- -----------------------------------------------------------------------------
-- 5. Row Level Security
-- -----------------------------------------------------------------------------
alter table public.series enable row level security;
alter table public.aprobaciones_trd enable row level security;

-- series: lectura para cualquier rol activo; escritura para quien elabora
-- (gestor+). El cambio a aprobado/rechazado lo controla el trigger de arriba.
create policy "series_select" on public.series
  for select to authenticated using (public.es_lector());
create policy "series_insert" on public.series
  for insert to authenticated with check (public.puede_elaborar());
create policy "series_update" on public.series
  for update to authenticated
  using (public.puede_elaborar()) with check (public.puede_elaborar());
create policy "series_delete" on public.series
  for delete to authenticated using (public.puede_aprobar_trd());

-- aprobaciones_trd: lectura para cualquier rol activo; inserción solo aprobador.
create policy "aprobaciones_trd_select" on public.aprobaciones_trd
  for select to authenticated using (public.es_lector());
create policy "aprobaciones_trd_insert" on public.aprobaciones_trd
  for insert to authenticated with check (public.puede_aprobar_trd());

grant select, insert, update, delete on public.series to authenticated;
grant select, insert on public.aprobaciones_trd to authenticated;


-- >>>>>>>>>> 0003_documentos.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0003 Documentos y Registros
-- Documentos (plantillas/rutas de cargue asociadas a una serie/oficina) y los
-- registros que los usuarios crean a partir de ellos. Depende de 0001 y 0002.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enumeraciones
-- -----------------------------------------------------------------------------
create type public.tipo_documento as enum ('ruta_cargue', 'diligenciable');
create type public.estado_documento as enum ('borrador', 'activo', 'archivado');
create type public.estado_registro as enum ('borrador', 'completado', 'anulado');

-- -----------------------------------------------------------------------------
-- 2. Documentos (definición/plantilla). "activo" => disponible para registrar.
-- -----------------------------------------------------------------------------
create table public.documentos (
  id                uuid primary key default gen_random_uuid(),
  serie_id          uuid references public.series (id) on delete set null,
  oficina_id        uuid not null references public.oficinas (id) on delete restrict,
  codigo            text,
  nombre            text not null,
  tipo              public.tipo_documento not null,
  es_publico        boolean not null default false,
  estado            public.estado_documento not null default 'borrador',
  url_plantilla     text,
  requiere_descarga boolean not null default false,
  creado_por        uuid references public.perfiles (usuario_id) on delete set null,
  creado_en         timestamptz not null default now(),
  actualizado_en    timestamptz not null default now()
);
create index documentos_serie_idx on public.documentos (serie_id);
create index documentos_oficina_idx on public.documentos (oficina_id);

comment on table public.documentos is
  'Definición de documentos (ruta de cargue o diligenciable) por serie/oficina.';

create trigger documentos_tocar_before_update
  before update on public.documentos
  for each row execute function public.tocar_actualizado();

-- -----------------------------------------------------------------------------
-- 3. Registros (instancias creadas por los usuarios a partir de un documento).
-- -----------------------------------------------------------------------------
create table public.registros (
  id               uuid primary key default gen_random_uuid(),
  documento_id     uuid not null references public.documentos (id) on delete cascade,
  usuario_id       uuid not null references public.perfiles (usuario_id) on delete restrict,
  oficina_id       uuid references public.oficinas (id) on delete set null,
  url_archivo      text,
  datos_formulario jsonb not null default '{}'::jsonb,
  estado           public.estado_registro not null default 'borrador',
  creado_en        timestamptz not null default now(),
  actualizado_en   timestamptz not null default now()
);
create index registros_documento_idx on public.registros (documento_id);
create index registros_usuario_idx on public.registros (usuario_id);
create index registros_oficina_idx on public.registros (oficina_id);

comment on table public.registros is
  'Registros documentales creados por los usuarios a partir de un documento.';

create trigger registros_tocar_before_update
  before update on public.registros
  for each row execute function public.tocar_actualizado();

-- -----------------------------------------------------------------------------
-- 4. Row Level Security
-- -----------------------------------------------------------------------------
alter table public.documentos enable row level security;
alter table public.registros enable row level security;

-- documentos: los públicos los ve cualquier rol activo; los demás también
-- (la visibilidad fina por oficina puede endurecerse más adelante). Escritura:
-- quien elabora (gestor+). Borrado: aprobador.
create policy "documentos_select" on public.documentos
  for select to authenticated
  using (es_publico or public.es_lector());
create policy "documentos_insert" on public.documentos
  for insert to authenticated with check (public.puede_elaborar());
create policy "documentos_update" on public.documentos
  for update to authenticated
  using (public.puede_elaborar()) with check (public.puede_elaborar());
create policy "documentos_delete" on public.documentos
  for delete to authenticated using (public.puede_aprobar_trd());

-- registros: el autor ve/edita los suyos; los aprobadores ven todos. Crear:
-- cualquiera que pueda crear registros, siempre como autor de la fila.
create policy "registros_select" on public.registros
  for select to authenticated
  using (usuario_id = auth.uid() or public.puede_aprobar_trd());
create policy "registros_insert" on public.registros
  for insert to authenticated
  with check (public.puede_crear_registros() and usuario_id = auth.uid());
create policy "registros_update" on public.registros
  for update to authenticated
  using (usuario_id = auth.uid() or public.puede_aprobar_trd())
  with check (usuario_id = auth.uid() or public.puede_aprobar_trd());
create policy "registros_delete" on public.registros
  for delete to authenticated using (public.puede_aprobar_trd());

grant select, insert, update, delete on public.documentos to authenticated;
grant select, insert, update, delete on public.registros to authenticated;


-- >>>>>>>>>> 0004_seed.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0004 Semilla de datos (rediseño)
-- Estructura organizacional de ejemplo de una institución educativa, algunas
-- oficinas y el pre-registro de los usuarios semilla. Idempotente: UUIDs fijos
-- + `on conflict do nothing` sobre claves naturales.
--
-- Los perfiles reales se crean al primer login con Google (trigger
-- handle_new_user). El bloque de backfill del final crea perfiles para las
-- cuentas de auth.users que ya existieran (p. ej. tras reinstalar el esquema).
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- Ejes
-- -----------------------------------------------------------------------------
insert into public.unidades (id, tipo, codigo, nombre, padre_id) values
  ('11111111-1111-1111-1111-111111111101', 'eje', 'E1', 'Direccionamiento Estratégico', null),
  ('11111111-1111-1111-1111-111111111102', 'eje', 'E2', 'Misional / Académico', null),
  ('11111111-1111-1111-1111-111111111103', 'eje', 'E3', 'Apoyo', null),
  ('11111111-1111-1111-1111-111111111104', 'eje', 'E4', 'Evaluación y Control', null)
on conflict (codigo) do nothing;

-- -----------------------------------------------------------------------------
-- Macroprocesos
-- -----------------------------------------------------------------------------
insert into public.unidades (id, tipo, codigo, nombre, padre_id) values
  ('22222222-2222-2222-2222-222222222201', 'macroproceso', 'M1', 'Planeación', '11111111-1111-1111-1111-111111111101'),
  ('22222222-2222-2222-2222-222222222202', 'macroproceso', 'M2', 'Gestión de Calidad', '11111111-1111-1111-1111-111111111101'),
  ('22222222-2222-2222-2222-222222222203', 'macroproceso', 'M3', 'Docencia', '11111111-1111-1111-1111-111111111102'),
  ('22222222-2222-2222-2222-222222222204', 'macroproceso', 'M4', 'Investigación', '11111111-1111-1111-1111-111111111102'),
  ('22222222-2222-2222-2222-222222222205', 'macroproceso', 'M5', 'Extensión', '11111111-1111-1111-1111-111111111102'),
  ('22222222-2222-2222-2222-222222222206', 'macroproceso', 'M6', 'Gestión Documental', '11111111-1111-1111-1111-111111111103'),
  ('22222222-2222-2222-2222-222222222207', 'macroproceso', 'M7', 'Talento Humano', '11111111-1111-1111-1111-111111111103'),
  ('22222222-2222-2222-2222-222222222208', 'macroproceso', 'M8', 'Gestión Financiera', '11111111-1111-1111-1111-111111111103'),
  ('22222222-2222-2222-2222-222222222209', 'macroproceso', 'M9', 'Gestión de TI', '11111111-1111-1111-1111-111111111103'),
  ('22222222-2222-2222-2222-222222222210', 'macroproceso', 'M10', 'Control Interno', '11111111-1111-1111-1111-111111111104')
on conflict (codigo) do nothing;

-- -----------------------------------------------------------------------------
-- Procesos
-- -----------------------------------------------------------------------------
insert into public.unidades (id, tipo, codigo, nombre, padre_id) values
  ('33333333-3333-3333-3333-333333333301', 'proceso', 'P1', 'Planeación Institucional', '22222222-2222-2222-2222-222222222201'),
  ('33333333-3333-3333-3333-333333333302', 'proceso', 'P2', 'Aseguramiento de la Calidad', '22222222-2222-2222-2222-222222222202'),
  ('33333333-3333-3333-3333-333333333303', 'proceso', 'P3', 'Admisiones y Registro', '22222222-2222-2222-2222-222222222203'),
  ('33333333-3333-3333-3333-333333333304', 'proceso', 'P4', 'Investigación', '22222222-2222-2222-2222-222222222204'),
  ('33333333-3333-3333-3333-333333333305', 'proceso', 'P5', 'Proyección Social', '22222222-2222-2222-2222-222222222205'),
  ('33333333-3333-3333-3333-333333333306', 'proceso', 'P6', 'Archivo', '22222222-2222-2222-2222-222222222206'),
  ('33333333-3333-3333-3333-333333333307', 'proceso', 'P7', 'Nómina y Personal', '22222222-2222-2222-2222-222222222207'),
  ('33333333-3333-3333-3333-333333333308', 'proceso', 'P8', 'Tesorería', '22222222-2222-2222-2222-222222222208'),
  ('33333333-3333-3333-3333-333333333309', 'proceso', 'P9', 'Sistemas', '22222222-2222-2222-2222-222222222209'),
  ('33333333-3333-3333-3333-333333333310', 'proceso', 'P10', 'Auditoría Interna', '22222222-2222-2222-2222-222222222210')
on conflict (codigo) do nothing;

-- -----------------------------------------------------------------------------
-- Oficinas productoras (una por proceso clave)
-- -----------------------------------------------------------------------------
insert into public.oficinas (id, unidad_id, codigo, nombre, ubicacion_fisica, ubicacion_digital) values
  ('44444444-4444-4444-4444-444444444401', '33333333-3333-3333-3333-333333333301', '100', 'Rectoría', 'Bloque A - Piso 3', '/rectoria'),
  ('44444444-4444-4444-4444-444444444402', '33333333-3333-3333-3333-333333333306', '300', 'Gestión Documental', 'Bloque B - Archivo Central', '/gestion-documental'),
  ('44444444-4444-4444-4444-444444444403', '33333333-3333-3333-3333-333333333307', '310', 'Talento Humano', 'Bloque A - Piso 1', '/talento-humano'),
  ('44444444-4444-4444-4444-444444444404', '33333333-3333-3333-3333-333333333308', '320', 'Tesorería', 'Bloque A - Piso 1', '/tesoreria')
on conflict (codigo) do nothing;

-- -----------------------------------------------------------------------------
-- Usuarios semilla (pre-registro). El perfil real se crea al primer login.
-- desarrolloweb@cotecnova.edu.co NO necesita fila: el trigger lo activa como
-- superadmin directamente.
-- -----------------------------------------------------------------------------
insert into public.usuarios_semilla (email, nombre, rol, unidad_id, oficina_id, notas) values
  ('rector@cotecnova.edu.co', 'Rector Cotecnova', 'rector',
     '33333333-3333-3333-3333-333333333301', '44444444-4444-4444-4444-444444444401',
     'Cuenta institucional del Rector.'),
  ('gestiondocumental@cotecnova.edu.co', 'Gestión Documental', 'administrador',
     '33333333-3333-3333-3333-333333333306', '44444444-4444-4444-4444-444444444402',
     'Administrador del archivo y la TRD.')
on conflict (email) do nothing;

-- -----------------------------------------------------------------------------
-- Backfill: perfiles para cuentas de auth.users que ya existan. El trigger solo
-- dispara en nuevos INSERT; esto cubre cuentas creadas antes de esta migración.
-- -----------------------------------------------------------------------------
insert into public.perfiles (usuario_id, email, nombre_completo, rol, unidad_id, activo)
select
  u.id,
  u.email,
  coalesce(u.raw_user_meta_data ->> 'full_name', u.raw_user_meta_data ->> 'name', u.email),
  case
    when lower(u.email) = 'desarrolloweb@cotecnova.edu.co' then 'superadmin'::public.rol_usuario
    when s.rol is not null then s.rol
    else 'pendiente'::public.rol_usuario
  end,
  s.unidad_id,
  case
    when lower(u.email) = 'desarrolloweb@cotecnova.edu.co' then true
    when s.rol is not null and s.rol <> 'pendiente' then true
    else false
  end
from auth.users u
left join public.usuarios_semilla s on s.email = lower(u.email)
on conflict (usuario_id) do nothing;

commit;


-- >>>>>>>>>> 0005_carga_masiva.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0005 Carga masiva
-- Habilita el "upsert" por (oficina_id, codigo) en documentos para la carga
-- masiva por Excel. unidades.codigo, oficinas.codigo y
-- series(oficina_id, codigo, nivel) ya tienen las restricciones únicas
-- necesarias (ver 0001/0002).
-- =============================================================================

-- Índice único para permitir ON CONFLICT (oficina_id, codigo). Los códigos
-- nulos se consideran distintos entre sí, así que los documentos sin código
-- siguen permitiéndose (y siempre se insertan como nuevos en la importación).
create unique index if not exists documentos_oficina_codigo_key
  on public.documentos (oficina_id, codigo);


-- >>>>>>>>>> 0006_notificaciones.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0006 Notificaciones
-- Sistema de notificaciones internas: cada evento relevante (TRD enviada a
-- revisión, aprobada/rechazada; documento activado/archivado; registro
-- completado/anulado) genera notificaciones para sus destinatarios naturales.
-- El destinatario las ve en la campanita del topbar y en la página /notificaciones.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enumeración de tipos de notificación
-- -----------------------------------------------------------------------------
create type public.tipo_notificacion as enum (
  'trd_enviada_revision',
  'trd_aprobada',
  'trd_rechazada',
  'documento_activado',
  'documento_archivado',
  'registro_completado',
  'registro_anulado'
);

-- -----------------------------------------------------------------------------
-- 2. Tabla
-- -----------------------------------------------------------------------------
create table public.notificaciones (
  id            uuid primary key default gen_random_uuid(),
  destinatario  uuid not null references public.perfiles (usuario_id) on delete cascade,
  tipo          public.tipo_notificacion not null,
  asunto        text not null,
  mensaje       text,
  entidad_tipo  text,     -- 'serie' | 'oficina' | 'documento' | 'registro'
  entidad_id    uuid,
  leida         boolean not null default false,
  creado_en     timestamptz not null default now()
);
create index notificaciones_destinatario_idx
  on public.notificaciones (destinatario, leida, creado_en desc);

comment on table public.notificaciones is
  'Notificaciones internas dirigidas a un destinatario (usuario). Se emiten
   automáticamente desde las server actions al ocurrir eventos relevantes.';

-- -----------------------------------------------------------------------------
-- 3. Row Level Security
-- -----------------------------------------------------------------------------
alter table public.notificaciones enable row level security;

-- El destinatario ve sus notificaciones; el admin de usuarios ve todas.
create policy "notificaciones_select_propias" on public.notificaciones
  for select to authenticated
  using (destinatario = auth.uid() or public.es_admin_usuarios());

-- Solo el destinatario marca como leída (o cualquier otro cambio menor).
create policy "notificaciones_update_propias" on public.notificaciones
  for update to authenticated
  using (destinatario = auth.uid())
  with check (destinatario = auth.uid());

-- Cualquier rol activo puede insertar: las server actions actuales corren con
-- el rol authenticated del usuario que dispara el evento (elabora/aprueba/etc.)
-- y necesitan poder crear filas para otros destinatarios. La RLS de lectura
-- garantiza que el destinatario solo verá lo suyo.
create policy "notificaciones_insert_lector" on public.notificaciones
  for insert to authenticated
  with check (public.es_lector());

-- Borrado solo para el admin de usuarios (limpieza).
create policy "notificaciones_delete_admin" on public.notificaciones
  for delete to authenticated using (public.es_admin_usuarios());

grant select, insert, update, delete on public.notificaciones to authenticated;


-- >>>>>>>>>> 0007_impersonacion.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0007 Impersonación (auditoría)
-- Registro de auditoría de la función "iniciar sesión como" del módulo de
-- Gestión: un administrador de usuarios (superadmin/rector) puede abrir una
-- sesión como otro usuario para verificar lo que ese rol ve. Cada inicio y fin
-- queda registrado. La sesión se forja en el servidor con la service_role key;
-- estas inserciones las hace el cliente de servicio (omite RLS).
-- =============================================================================

create table public.impersonacion_log (
  id            uuid primary key default gen_random_uuid(),
  actor_id      uuid not null references auth.users (id) on delete cascade,
  actor_email   text not null,
  objetivo_id   uuid not null references auth.users (id) on delete cascade,
  objetivo_email text not null,
  accion        text not null check (accion in ('inicio', 'fin')),
  creado_en     timestamptz not null default now()
);
create index impersonacion_log_actor_idx on public.impersonacion_log (actor_id);
create index impersonacion_log_creado_idx on public.impersonacion_log (creado_en);

comment on table public.impersonacion_log is
  'Auditoría de la impersonación de usuarios (iniciar/terminar sesión como).';

alter table public.impersonacion_log enable row level security;

-- Solo el administrador de usuarios puede leer la auditoría. Las inserciones las
-- realiza el cliente de servicio (service_role), que no está sujeto a RLS.
create policy "impersonacion_log_select" on public.impersonacion_log
  for select to authenticated
  using (public.es_admin_usuarios());

grant select on public.impersonacion_log to authenticated;


-- >>>>>>>>>> 0008_trd_revision_gestor.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0008 TRD: quien elabora puede enviar a revisión
-- Corrige la RLS de `aprobaciones_trd`: el historial solo permitía insertar a
-- un aprobador (puede_aprobar_trd), pero enviar a revisión lo hace quien elabora
-- (gestor+). Al enviar, la serie cambiaba de estado pero el insert del historial
-- fallaba y se mostraba una página de error. Ahora quien elabora puede registrar
-- el estado 'en_revision'; 'aprobado'/'rechazado' siguen restringidos a
-- aprobadores (además del trigger proteger_estado_trd sobre `series`).
-- =============================================================================

drop policy if exists "aprobaciones_trd_insert" on public.aprobaciones_trd;

create policy "aprobaciones_trd_insert" on public.aprobaciones_trd
  for insert to authenticated
  with check (
    public.puede_aprobar_trd()
    or (public.puede_elaborar() and estado = 'en_revision')
  );


-- >>>>>>>>>> 0009_memoria_corporativa.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0009 Memoria Corporativa
-- Repositorio institucional de documentos (PDF, Word, Excel, etc.) organizado en
-- cuatro categorías: Memoria Histórica, Memoria de Gobierno, Memoria Activa y
-- Banco de Proyectos. Los documentos los cargan los gestores (queda en estado
-- 'pendiente') y los publican los aprobadores (administrador+). Cada documento
-- es público (lo consulta cualquier rol activo) o privado (solo gestor+).
-- Los archivos se guardan en el bucket privado 'memoria' de Supabase Storage.
-- Depende de 0001 (funciones de rol y perfiles).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Enumeraciones
-- -----------------------------------------------------------------------------
create type public.categoria_memoria as enum (
  'historica',        -- Memoria Histórica (documentos históricos)
  'gobierno',         -- Memoria de Gobierno (normativa vigente)
  'activa',           -- Memoria Activa (uso frecuente)
  'banco_proyectos'   -- Banco de Proyectos
);

create type public.visibilidad_memoria as enum (
  'publico',   -- lo consulta cualquier rol activo
  'privado'    -- solo lo consultan los gestores (gestor+)
);

create type public.estado_memoria as enum (
  'pendiente',   -- cargado por el gestor, a la espera de aprobación
  'publicado',   -- aprobado por un administrador y disponible para consulta
  'rechazado'    -- devuelto por el administrador
);

-- -----------------------------------------------------------------------------
-- 2. Tabla de documentos
-- -----------------------------------------------------------------------------
create table public.memoria_documentos (
  id                 uuid primary key default gen_random_uuid(),
  categoria          public.categoria_memoria not null,
  titulo             text not null,
  descripcion        text,
  archivo_ruta       text not null unique,   -- ruta del objeto en el bucket 'memoria'
  archivo_nombre     text not null,          -- nombre original del archivo
  archivo_tipo       text,                   -- extensión (pdf, docx, xlsx, ...)
  archivo_tamano     bigint,                 -- tamaño en bytes
  visibilidad        public.visibilidad_memoria not null default 'publico',
  estado             public.estado_memoria not null default 'pendiente',
  comentario_revision text,                  -- motivo del rechazo (opcional)
  cargado_por        uuid references public.perfiles (usuario_id) on delete set null,
  aprobado_por       uuid references public.perfiles (usuario_id) on delete set null,
  creado_en          timestamptz not null default now(),
  actualizado_en     timestamptz not null default now()
);
create index memoria_documentos_categoria_idx
  on public.memoria_documentos (categoria, estado);
create index memoria_documentos_cargado_por_idx
  on public.memoria_documentos (cargado_por);

comment on table public.memoria_documentos is
  'Documentos de la Memoria Corporativa por categoría. Los sube el gestor
   (pendiente) y los publica el aprobador. Público = cualquier rol; privado = gestor+.';

create trigger memoria_documentos_tocar_before_update
  before update on public.memoria_documentos
  for each row execute function public.tocar_actualizado();

-- -----------------------------------------------------------------------------
-- 3. Row Level Security (tabla)
-- -----------------------------------------------------------------------------
alter table public.memoria_documentos enable row level security;

-- Lectura:
--  * publicado + público  -> cualquier rol activo
--  * publicado + privado  -> gestor+ (puede_elaborar)
--  * no publicado         -> el autor o un aprobador (para revisar/aprobar)
create policy "memoria_select" on public.memoria_documentos
  for select to authenticated
  using (
    (estado = 'publicado' and visibilidad = 'publico' and public.es_lector())
    or (estado = 'publicado' and visibilidad = 'privado' and public.puede_elaborar())
    or (estado <> 'publicado'
        and (cargado_por = auth.uid() or public.puede_aprobar_trd()))
  );

-- Alta: gestor+; siempre como autor y en estado 'pendiente'.
create policy "memoria_insert" on public.memoria_documentos
  for insert to authenticated
  with check (
    public.puede_elaborar()
    and cargado_por = auth.uid()
    and estado = 'pendiente'
  );

-- Edición: los aprobadores hacen cualquier cambio (publicar/rechazar). El autor
-- solo puede tocar su documento mientras no esté publicado, y no puede
-- publicarlo él mismo (el estado resultante no puede ser 'publicado').
create policy "memoria_update" on public.memoria_documentos
  for update to authenticated
  using (
    public.puede_aprobar_trd()
    or (cargado_por = auth.uid() and estado <> 'publicado')
  )
  with check (
    public.puede_aprobar_trd()
    or (cargado_por = auth.uid() and estado <> 'publicado')
  );

-- Borrado: los aprobadores borran cualquiera; el autor solo los suyos no publicados.
create policy "memoria_delete" on public.memoria_documentos
  for delete to authenticated
  using (
    public.puede_aprobar_trd()
    or (cargado_por = auth.uid() and estado <> 'publicado')
  );

grant select, insert, update, delete on public.memoria_documentos to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Almacenamiento de archivos (bucket privado + políticas en storage.objects)
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('memoria', 'memoria', false)
on conflict (id) do nothing;

-- Subir/editar/borrar objetos del bucket: gestor+ (puede_elaborar).
create policy "memoria_objetos_insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'memoria' and public.puede_elaborar());

create policy "memoria_objetos_update" on storage.objects
  for update to authenticated
  using (bucket_id = 'memoria' and public.puede_elaborar())
  with check (bucket_id = 'memoria' and public.puede_elaborar());

create policy "memoria_objetos_delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'memoria' and public.puede_elaborar());

-- Descarga (crear URL firmada): mismo criterio de visibilidad que la tabla,
-- resuelto contra el documento cuyo archivo apunta a este objeto.
create policy "memoria_objetos_select" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'memoria'
    and exists (
      select 1
      from public.memoria_documentos d
      where d.archivo_ruta = storage.objects.name
        and (
          (d.estado = 'publicado' and d.visibilidad = 'publico' and public.es_lector())
          or (d.estado = 'publicado' and d.visibilidad = 'privado' and public.puede_elaborar())
          or (d.estado <> 'publicado'
              and (d.cargado_por = auth.uid() or public.puede_aprobar_trd()))
        )
    )
  );


-- >>>>>>>>>> 0010_memoria_componentes.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0010 Componentes de Memoria Corporativa
-- Catálogo de "componentes" (subcategorías) por cada memoria. Se gestionan desde
-- el módulo Gestión (superadmin/rector/administrador) y alimentan la lista
-- desplegable del formulario de carga y el filtro del listado. Cada documento de
-- memoria referencia un componente. También endurece el borrado de documentos:
-- solo los aprobadores (administrador+) pueden eliminar. Depende de 0009.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Catálogo de componentes por categoría
-- -----------------------------------------------------------------------------
create table public.memoria_componentes (
  id             uuid primary key default gen_random_uuid(),
  categoria      public.categoria_memoria not null,
  nombre         text not null,
  orden          integer not null default 0,
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (categoria, nombre)
);
create index memoria_componentes_categoria_idx
  on public.memoria_componentes (categoria, orden);

comment on table public.memoria_componentes is
  'Componentes (subcategorías) de cada memoria. Alimentan el formulario de carga
   y el filtro del listado de Memoria Corporativa.';

create trigger memoria_componentes_tocar_before_update
  before update on public.memoria_componentes
  for each row execute function public.tocar_actualizado();

alter table public.memoria_componentes enable row level security;

-- Lectura: cualquier rol activo (para poblar el desplegable y el filtro).
create policy "memoria_componentes_select" on public.memoria_componentes
  for select to authenticated using (public.es_lector());

-- Gestión (crear/editar/eliminar): aprobadores (superadmin/rector/administrador).
create policy "memoria_componentes_write" on public.memoria_componentes
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());

grant select, insert, update, delete on public.memoria_componentes to authenticated;

-- -----------------------------------------------------------------------------
-- 2. Relación documento -> componente
-- -----------------------------------------------------------------------------
alter table public.memoria_documentos
  add column componente_id uuid
    references public.memoria_componentes (id) on delete set null;
create index memoria_documentos_componente_idx
  on public.memoria_documentos (componente_id);

-- -----------------------------------------------------------------------------
-- 3. Borrado de documentos: solo aprobadores (administrador+).
--    (Sustituye la política de 0009 que también permitía al autor borrar los
--     suyos no publicados.)
-- -----------------------------------------------------------------------------
drop policy if exists "memoria_delete" on public.memoria_documentos;
create policy "memoria_delete" on public.memoria_documentos
  for delete to authenticated using (public.puede_aprobar_trd());

-- -----------------------------------------------------------------------------
-- 4. Semilla de componentes (según la especificación funcional de cada memoria).
-- -----------------------------------------------------------------------------
insert into public.memoria_componentes (categoria, nombre, orden) values
  -- Memoria Histórica
  ('historica', 'Documentos de hitos históricos institucionales', 1),
  ('historica', 'Documentos antiguos de programas', 2),
  ('historica', 'Reglamentos no vigentes', 3),
  ('historica', 'Informes de gestión de PDI y PEI', 4),
  ('historica', 'Otros (memoria histórica)', 5),
  -- Memoria de Gobierno
  ('gobierno', 'Estatutos', 1),
  ('gobierno', 'Reglamentos', 2),
  ('gobierno', 'Políticas y lineamientos', 3),
  ('gobierno', 'Actos administrativos', 4),
  ('gobierno', 'Actas', 5),
  ('gobierno', 'Contratos institucionales (convenios y similares)', 6),
  ('gobierno', 'Documentos de procesos legales', 7),
  ('gobierno', 'Otros (memoria de gobierno)', 8),
  -- Memoria Activa
  ('activa', 'SIGYC – Sistema Integrado de Gestión y Control', 1),
  ('activa', 'SAI – Sistema de Aseguramiento Interno de la Calidad', 2),
  ('activa', 'Documentos de programas académicos vigentes', 3),
  ('activa', 'Contratos laborales y otros contratos vigentes', 4),
  ('activa', 'Convenios activos', 5),
  ('activa', 'Otros (memoria activa)', 6),
  -- Banco de Proyectos
  ('banco_proyectos', 'Proyectos en formulación, ejecución y cierre', 1),
  ('banco_proyectos', 'Proyectos gestionados cerrados', 2),
  ('banco_proyectos', 'Iniciativas e ideas con aval institucional', 3),
  ('banco_proyectos', 'Lecciones aprendidas', 4)
on conflict (categoria, nombre) do nothing;


-- >>>>>>>>>> 0011_memoria_proceso.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0011 Proceso en documentos de Memoria Corporativa
-- Cada documento de memoria se asocia (además del componente) al proceso al que
-- pertenece, para poder clasificarlo y filtrarlo por Eje ▸ Macroproceso ▸
-- Proceso. Se referencia la unidad organizacional de tipo 'proceso'. Depende
-- de 0009/0010 y de 0001 (tabla `unidades`).
-- =============================================================================

alter table public.memoria_documentos
  add column unidad_id uuid references public.unidades (id) on delete set null;

create index memoria_documentos_unidad_idx
  on public.memoria_documentos (unidad_id);

comment on column public.memoria_documentos.unidad_id is
  'Proceso (unidad organizacional de tipo proceso) al que pertenece el documento.';


-- >>>>>>>>>> 0012_admin_revoke_user_sessions.sql <<<<<<<<<<

-- Migración 0012: revocar las sesiones de un usuario desde el servidor.
--
-- La usa el Server Action `restablecerMfa`: al restablecer el segundo factor de
-- alguien hay que cerrar sus sesiones abiertas, porque siguen elevadas a aal2 y
-- mantendrían el acceso pese al reset.
--
-- No existe un método admin en supabase-js para cerrar sesión por `userId`
-- (`auth.admin.signOut()` exige el JWT del propio usuario, que el servidor no
-- tiene), y el esquema `auth` no está expuesto por PostgREST. De ahí esta
-- función SECURITY DEFINER.
--
-- El permiso de ejecución es exclusivo de `service_role`: solo puede invocarla
-- el servidor, nunca el navegador.

CREATE OR REPLACE FUNCTION public.admin_revoke_user_sessions(target_user_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  eliminadas integer;
BEGIN
  IF target_user_id IS NULL THEN
    RAISE EXCEPTION 'target_user_id es obligatorio';
  END IF;

  DELETE FROM auth.sessions WHERE user_id = target_user_id;
  GET DIAGNOSTICS eliminadas = ROW_COUNT;
  RETURN eliminadas;
END;
$$;

COMMENT ON FUNCTION public.admin_revoke_user_sessions IS
  'Cierra todas las sesiones de un usuario. Reservada a service_role; la usa el Server Action restablecerMfa.';

REVOKE ALL ON FUNCTION public.admin_revoke_user_sessions(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_revoke_user_sessions(uuid) TO service_role;


-- >>>>>>>>>> 0013_monitoreo_supabase.sql <<<<<<<<<<

-- Migración 0013: Monitoreo de Supabase y keepalive del Plan Free.
--
-- El proyecto de Supabase está en Plan Free: si no recibe actividad durante una
-- semana, Supabase lo pausa y DocuNOVA queda sin base de datos. Esta migración
-- aporta dos cosas:
--
--   1. Funciones de solo lectura (monitor_*) con las métricas de uso del
--      proyecto (tamaño de la BD, tablas más pesadas, conexiones, usuarios de
--      Auth y Storage) que alimentan el módulo de Configuración.
--   2. El keepalive: una tabla con la marca del último "latido" y la función
--      que lo registra, más un cron interno de respaldo (pg_cron).
--
-- Cómo aplicarla: pega el archivo completo en Supabase → SQL Editor y ejecútalo.
-- El editor corre todo el script en una sola transacción, así que si una parte
-- fallara se desharía el resto; por eso el bloque de pg_cron (el único que puede
-- fallar según la configuración del proyecto) captura sus propios errores.
--
-- Seguridad: todas las funciones son SECURITY DEFINER porque leen catálogos del
-- sistema y los esquemas auth/storage, así que el permiso de ejecución queda
-- reservado a `service_role` (igual que en la migración 0012). Solo el servidor
-- de DocuNOVA las invoca, tras comprobar el rol del usuario; el navegador nunca
-- puede llamarlas.

-- ---------------------------------------------------------------------------
-- 1. Métricas
-- ---------------------------------------------------------------------------

-- Tamaño total de la base de datos.
CREATE OR REPLACE FUNCTION public.monitor_get_db_size()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT json_build_object(
    'size_bytes', pg_database_size(current_database()),
    'size_pretty', pg_size_pretty(pg_database_size(current_database()))
  );
$$;

-- Las 10 tablas que más espacio ocupan (datos + índices + toast).
CREATE OR REPLACE FUNCTION public.monitor_get_table_sizes()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE(json_agg(t), '[]'::json) FROM (
    SELECT
      schemaname,
      tablename,
      pg_total_relation_size(quote_ident(schemaname) || '.' || quote_ident(tablename)) AS size_bytes,
      pg_size_pretty(pg_total_relation_size(quote_ident(schemaname) || '.' || quote_ident(tablename))) AS size_pretty
    FROM pg_tables
    WHERE schemaname NOT IN ('pg_catalog', 'information_schema', 'pg_toast')
    ORDER BY pg_total_relation_size(quote_ident(schemaname) || '.' || quote_ident(tablename)) DESC
    LIMIT 10
  ) t;
$$;

-- Conexiones abiertas contra la base de datos.
CREATE OR REPLACE FUNCTION public.monitor_get_active_connections()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT json_build_object(
    'active_count', COUNT(*) FILTER (WHERE state = 'active'),
    'idle_count',   COUNT(*) FILTER (WHERE state = 'idle'),
    'total_count',  COUNT(*)
  )
  FROM pg_stat_activity
  WHERE datname = current_database();
$$;

-- Usuarios registrados en Auth.
CREATE OR REPLACE FUNCTION public.monitor_get_auth_users_count()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT json_build_object(
    'total_users',       COUNT(*),
    'confirmed_users',   COUNT(*) FILTER (WHERE email_confirmed_at IS NOT NULL),
    'unconfirmed_users', COUNT(*) FILTER (WHERE email_confirmed_at IS NULL)
  )
  FROM auth.users;
$$;

-- Uso de Storage (archivos y bytes) y buckets configurados.
CREATE OR REPLACE FUNCTION public.monitor_get_storage_stats()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT json_build_object(
    'total_files',       COUNT(*),
    'total_size_bytes',  COALESCE(SUM((metadata->>'size')::bigint), 0),
    'total_size_pretty', pg_size_pretty(COALESCE(SUM((metadata->>'size')::bigint), 0))
  )
  FROM storage.objects
  WHERE bucket_id IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION public.monitor_get_buckets()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT COALESCE(
    json_agg(json_build_object('name', name, 'public', public) ORDER BY name),
    '[]'::json
  )
  FROM storage.buckets;
$$;

-- ---------------------------------------------------------------------------
-- 2. Keepalive
-- ---------------------------------------------------------------------------

-- Bitácora del keepalive: una sola fila (id = 1) con la marca del último latido
-- y su origen ('cron-externo' desde GitHub Actions, 'cron-bd' desde pg_cron,
-- 'manual' desde el botón del módulo de Configuración).
CREATE TABLE IF NOT EXISTS public.monitoreo_keepalive (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  ultimo_latido timestamptz NOT NULL DEFAULT now(),
  origen text NOT NULL DEFAULT 'desconocido',
  total_latidos bigint NOT NULL DEFAULT 0
);

COMMENT ON TABLE public.monitoreo_keepalive IS
  'Marca del último latido que mantiene despierto el proyecto de Supabase (Plan Free).';

INSERT INTO public.monitoreo_keepalive (id, origen, total_latidos)
VALUES (1, 'inicial', 0)
ON CONFLICT (id) DO NOTHING;

-- RLS activa: la fila se lee desde el servidor (service_role, que omite RLS) y
-- nadie más tiene políticas, así que el navegador no puede tocarla.
ALTER TABLE public.monitoreo_keepalive ENABLE ROW LEVEL SECURITY;

-- Registra un latido y devuelve el estado resultante. La consulta a
-- pg_database_size() obliga a un trabajo real en la base de datos, no solo una
-- escritura en caché.
CREATE OR REPLACE FUNCTION public.monitor_keepalive(p_origen text DEFAULT 'desconocido')
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  fila public.monitoreo_keepalive;
BEGIN
  INSERT INTO public.monitoreo_keepalive AS k (id, ultimo_latido, origen, total_latidos)
  VALUES (1, now(), COALESCE(NULLIF(trim(p_origen), ''), 'desconocido'), 1)
  ON CONFLICT (id) DO UPDATE
    SET ultimo_latido = now(),
        origen = EXCLUDED.origen,
        total_latidos = k.total_latidos + 1
  RETURNING * INTO fila;

  RETURN json_build_object(
    'ultimo_latido', fila.ultimo_latido,
    'origen', fila.origen,
    'total_latidos', fila.total_latidos,
    'size_bytes', pg_database_size(current_database())
  );
END;
$$;

-- Estado del keepalive sin registrar un latido nuevo (lo lee el módulo de
-- Configuración al pintar la pantalla).
CREATE OR REPLACE FUNCTION public.monitor_keepalive_estado()
RETURNS json LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
  SELECT json_build_object(
    'ultimo_latido', ultimo_latido,
    'origen', origen,
    'total_latidos', total_latidos
  )
  FROM public.monitoreo_keepalive
  WHERE id = 1;
$$;

-- ---------------------------------------------------------------------------
-- 3. Permisos: solo el servidor (service_role)
-- ---------------------------------------------------------------------------

DO $$
DECLARE
  fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.monitor_get_db_size()',
    'public.monitor_get_table_sizes()',
    'public.monitor_get_active_connections()',
    'public.monitor_get_auth_users_count()',
    'public.monitor_get_storage_stats()',
    'public.monitor_get_buckets()',
    'public.monitor_keepalive(text)',
    'public.monitor_keepalive_estado()'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', fn);
  END LOOP;
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Cron interno de respaldo (pg_cron)
-- ---------------------------------------------------------------------------
-- El latido principal es el externo (GitHub Actions -> /api/keepalive), porque
-- Supabase mide la inactividad por peticiones al proyecto. Este cron interno es
-- la red de seguridad: mantiene la BD trabajando cada 3 días a las 06:00 UTC.
-- Este bloque nunca debe tumbar la migración: el SQL Editor de Supabase ejecuta
-- todo el archivo en una sola transacción, así que un fallo aquí (pg_cron no
-- habilitado, sin permisos para crear la extensión, etc.) desharía también las
-- funciones de arriba. Por eso captura cualquier excepción y sigue: el keepalive
-- externo (GitHub Actions) funciona igual sin este cron.

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;

    PERFORM cron.unschedule('docunova-keepalive')
    WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'docunova-keepalive');

    PERFORM cron.schedule(
      'docunova-keepalive',
      '0 6 */3 * *',
      $cron$SELECT public.monitor_keepalive('cron-bd');$cron$
    );
  ELSE
    RAISE NOTICE 'pg_cron no está disponible: se omite el cron interno de keepalive.';
  END IF;
EXCEPTION
  WHEN OTHERS THEN
    RAISE NOTICE 'No se pudo programar el cron interno de keepalive (%). El latido externo sigue funcionando.', SQLERRM;
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Refrescar el caché de esquema de la API
-- ---------------------------------------------------------------------------
-- Sin esto, PostgREST puede tardar en ver las funciones nuevas y las llamadas
-- fallan con "Could not find the function ... in the schema cache".

NOTIFY pgrst, 'reload schema';


-- >>>>>>>>>> 0014_memoria_drive.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0014 Memoria Corporativa en Google Drive
-- Permite que el archivo de un documento de Memoria Corporativa viva en el
-- Drive institucional (cuenta docunova@cotecnova.edu.co) en lugar del bucket
-- 'memoria' de Supabase Storage. Cada fila guarda UNO de los dos destinos:
--   * archivo_ruta   -> objeto del bucket 'memoria' (modo Supabase Storage)
--   * drive_file_id  -> archivo en la carpeta de Drive (modo Drive)
-- Mantener ambos modos permite conservar lo ya cargado y activar Drive sin
-- migrar nada. Depende de 0009.
-- =============================================================================

alter table public.memoria_documentos
  add column if not exists drive_file_id text,
  add column if not exists drive_enlace  text;

-- Con Drive no hay objeto en el bucket, así que la ruta pasa a ser opcional.
alter table public.memoria_documentos
  alter column archivo_ruta drop not null;

-- Un archivo de Drive no puede estar referenciado por dos documentos.
create unique index if not exists memoria_documentos_drive_file_id_idx
  on public.memoria_documentos (drive_file_id)
  where drive_file_id is not null;

-- Toda fila debe apuntar exactamente a un destino de almacenamiento.
alter table public.memoria_documentos
  drop constraint if exists memoria_documentos_destino_chk;
alter table public.memoria_documentos
  add constraint memoria_documentos_destino_chk
  check (num_nonnulls(archivo_ruta, drive_file_id) = 1);

comment on column public.memoria_documentos.drive_file_id is
  'ID del archivo en Google Drive cuando el almacenamiento es el Drive
   institucional. Excluyente con archivo_ruta (bucket de Supabase Storage).';
comment on column public.memoria_documentos.drive_enlace is
  'webViewLink de Drive: abre el archivo en la interfaz de Google Drive.';



-- >>>>>>>>>> 0015_tipos_documento_drive.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0015 Tipos de documento y almacenamiento en Drive (spec 007)
-- Tres tipos de documento:
--   * consulta               -> el usuario adjunta un PDF (Drive)
--   * formato                -> descarga plantilla, la diligencia y la adjunta (Drive)
--   * formulario_electronico -> formulario con campos definidos por el
--                               administrador; respuestas en registros.datos_formulario
-- Los archivos quedan en Drive bajo Proceso / Oficina / Documento.
-- Depende de 0003 y 0014.
-- =============================================================================

-- Renombrar conserva los datos existentes: ruta_cargue -> consulta,
-- diligenciable -> formulario_electronico.
alter type public.tipo_documento rename value 'ruta_cargue' to 'consulta';
alter type public.tipo_documento rename value 'diligenciable' to 'formulario_electronico';
alter type public.tipo_documento add value if not exists 'formato';

alter table public.documentos
  add column if not exists campos_formulario jsonb not null default '[]'::jsonb,
  add column if not exists drive_carpeta_id  text;

alter table public.documentos
  drop constraint if exists documentos_campos_formulario_chk;
alter table public.documentos
  add constraint documentos_campos_formulario_chk
  check (jsonb_typeof(campos_formulario) = 'array');

alter table public.registros
  add column if not exists drive_file_id      text,
  add column if not exists drive_enlace       text,
  add column if not exists archivo_nombre     text,
  add column if not exists cargado_por_nombre text;

-- Un archivo de Drive no puede estar referenciado por dos registros.
create unique index if not exists registros_drive_file_id_idx
  on public.registros (drive_file_id)
  where drive_file_id is not null;

comment on column public.documentos.campos_formulario is
  'Definición de campos del formulario electrónico: arreglo de
   {id, etiqueta, tipo, obligatorio, opciones}.';
comment on column public.documentos.drive_carpeta_id is
  'Carpeta de Drive del documento (Proceso / Oficina / Documento), creada en la
   primera carga.';
comment on column public.registros.drive_file_id is
  'Archivo adjunto en el Drive institucional (tipos consulta y formato).';
comment on column public.registros.cargado_por_nombre is
  'Nombre de quien cargó el archivo, tomado de su perfil al momento de la carga.';

NOTIFY pgrst, 'reload schema';


-- >>>>>>>>>> 0016_plantilla_formato_drive.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0016 Plantilla del tipo formato en Drive (spec 007)
-- La plantilla que el usuario descarga ya no es un enlace pegado a mano: quien
-- elabora sube el archivo y queda en la carpeta del documento en Drive. La app
-- la sirve con la cuenta de servicio, así el usuario no necesita permisos en
-- Drive. Solo agrega columnas; no modifica datos existentes. Depende de 0015.
-- =============================================================================

alter table public.documentos
  add column if not exists plantilla_drive_file_id text,
  add column if not exists plantilla_nombre        text;

comment on column public.documentos.plantilla_drive_file_id is
  'Archivo de la plantilla del tipo formato en Drive (carpeta del documento).';

NOTIFY pgrst, 'reload schema';


-- >>>>>>>>>> 0017_aprobacion_firma.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0018_reponer_notificaciones_y_sesiones.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0018 Reponer objetos que faltaban en producción
-- 0006 (notificaciones) y la función de 0012 quedaron marcadas como aplicadas
-- sin haberse ejecutado. Esta migración las repone sin chocar con lo existente
-- e incluye los avisos del flujo de aprobación (0017). Es idempotente.
-- =============================================================================

-- 1. Tipo de notificación (0006 + valores de 0017)
do $$
begin
  if not exists (select 1 from pg_type
                 where typname = 'tipo_notificacion'
                   and typnamespace = 'public'::regnamespace) then
    create type public.tipo_notificacion as enum (
      'trd_enviada_revision', 'trd_aprobada', 'trd_rechazada',
      'documento_activado', 'documento_archivado',
      'registro_completado', 'registro_anulado',
      'aprobacion_pendiente', 'aprobacion_aprobada', 'aprobacion_rechazada'
    );
  end if;
end $$;
alter type public.tipo_notificacion add value if not exists 'aprobacion_pendiente';
alter type public.tipo_notificacion add value if not exists 'aprobacion_aprobada';
alter type public.tipo_notificacion add value if not exists 'aprobacion_rechazada';

-- 2. Tabla (0006)
create table if not exists public.notificaciones (
  id            uuid primary key default gen_random_uuid(),
  destinatario  uuid not null references public.perfiles (usuario_id) on delete cascade,
  tipo          public.tipo_notificacion not null,
  asunto        text not null,
  mensaje       text,
  entidad_tipo  text,     -- 'serie' | 'oficina' | 'documento' | 'registro'
  entidad_id    uuid,
  leida         boolean not null default false,
  creado_en     timestamptz not null default now()
);
create index if not exists notificaciones_destinatario_idx
  on public.notificaciones (destinatario, leida, creado_en desc);

comment on table public.notificaciones is
  'Notificaciones internas dirigidas a un destinatario (usuario). Se emiten
   automáticamente desde las server actions al ocurrir eventos relevantes.';

-- 3. RLS (0006)
alter table public.notificaciones enable row level security;

drop policy if exists "notificaciones_select_propias" on public.notificaciones;
create policy "notificaciones_select_propias" on public.notificaciones
  for select to authenticated
  using (destinatario = auth.uid() or public.es_admin_usuarios());

drop policy if exists "notificaciones_update_propias" on public.notificaciones;
create policy "notificaciones_update_propias" on public.notificaciones
  for update to authenticated
  using (destinatario = auth.uid())
  with check (destinatario = auth.uid());

drop policy if exists "notificaciones_insert_lector" on public.notificaciones;
create policy "notificaciones_insert_lector" on public.notificaciones
  for insert to authenticated
  with check (public.es_lector());

drop policy if exists "notificaciones_delete_admin" on public.notificaciones;
create policy "notificaciones_delete_admin" on public.notificaciones
  for delete to authenticated using (public.es_admin_usuarios());

grant select, insert, update, delete on public.notificaciones to authenticated;

-- 4. Cierre de sesiones al restablecer MFA (0012)
create or replace function public.admin_revoke_user_sessions(target_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  eliminadas integer;
begin
  if target_user_id is null then
    raise exception 'target_user_id es obligatorio';
  end if;

  delete from auth.sessions where user_id = target_user_id;
  get diagnostics eliminadas = row_count;
  return eliminadas;
end;
$$;

comment on function public.admin_revoke_user_sessions is
  'Cierra todas las sesiones de un usuario. Reservada a service_role; la usa el Server Action restablecerMfa.';

revoke all on function public.admin_revoke_user_sessions(uuid) from public, anon, authenticated;
grant execute on function public.admin_revoke_user_sessions(uuid) to service_role;

notify pgrst, 'reload schema';


-- >>>>>>>>>> 0019_aprobadores_visibles.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0019 Aprobadores visibles para quien no es administrador
-- La RLS de perfiles solo deja ver el perfil propio (salvo administradores), así
-- que un gestor o colaborador no podía elegir aprobadores ni ver sus nombres en
-- el flujo. Se expone solo lo mínimo (id y nombre de usuarios activos con rol de
-- trabajo) por una función SECURITY DEFINER, y el nombre del aprobador queda
-- guardado en cada paso.
-- =============================================================================

alter table public.aprobacion_pasos
  add column if not exists aprobador_nombre text;

update public.aprobacion_pasos p
  set aprobador_nombre = coalesce(nullif(btrim(f.nombre_completo), ''), f.email)
  from public.perfiles f
  where f.usuario_id = p.aprobador_id and p.aprobador_nombre is null;

create or replace function public.listar_aprobadores()
returns table (usuario_id uuid, nombre text)
language sql stable security definer set search_path = public
as $$
  select p.usuario_id, coalesce(nullif(btrim(p.nombre_completo), ''), p.email)
  from public.perfiles p
  where public.es_lector()
    and p.activo
    and p.rol in ('superadmin', 'rector', 'administrador', 'gestor', 'colaborador')
  order by 2
$$;

revoke all on function public.listar_aprobadores() from public, anon;
grant execute on function public.listar_aprobadores() to authenticated;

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
    insert into public.aprobacion_pasos (solicitud_id, orden, aprobador_id, aprobador_nombre)
    select v_sol, v_i, p.usuario_id, coalesce(nullif(btrim(p.nombre_completo), ''), p.email)
    from public.perfiles p where p.usuario_id = p_aprobadores[v_i];
  end loop;

  insert into public.aprobacion_bitacora (solicitud_id, registro_id, actor_id, accion, detalle)
  values (v_sol, p_registro, v_uid, 'enviada', jsonb_build_object('aprobadores', p_aprobadores));

  return v_sol;
end $$;

NOTIFY pgrst, 'reload schema';

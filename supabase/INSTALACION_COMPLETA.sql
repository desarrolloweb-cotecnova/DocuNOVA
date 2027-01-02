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
drop policy if exists "reuniones_objetos_insert" on storage.objects;
drop policy if exists "reuniones_objetos_select" on storage.objects;

-- Tablas del esquema NUEVO
drop table if exists
  public.ventanilla_solicitudes,
  public.correspondencia_adjuntos,
  public.reunion_bitacora,
  public.reunion_aprobaciones,
  public.reunion_observaciones,
  public.reunion_actas,
  public.reunion_excusas,
  public.reunion_participantes,
  public.reunion_consecutivos,
  public.reuniones,
  public.reunion_tipos,
  public.correspondencia_bitacora,
  public.correspondencia_firmas,
  public.correspondencia_pasos,
  public.correspondencia,
  public.correspondencia_planillas,
  public.correspondencia_etiquetas,
  public.correspondencia_consecutivos,
  public.correspondencia_ventanilla,
  public.correspondencia_plazos,
  public.festivos,
  public.impersonacion_log,
  public.aprobacion_bitacora,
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
  public.modalidad_reunion,
  public.estado_reunion,
  public.clase_participante,
  public.respuesta_reunion,
  public.sentido_correspondencia,
  public.tipo_participante,
  public.formato_correspondencia,
  public.tipo_correspondencia,
  public.medio_correspondencia,
  public.estado_correspondencia,
  public.estado_solicitud,
  public.estado_paso,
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


-- >>>>>>>>>> 0020_correspondencia.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0020 Correspondencia / ventanilla única (spec 008)
-- Radicación, reparto, seguimiento con plazos en días hábiles, y respuesta con
-- aprobación en secuencia y firma electrónica simple. El cliente solo lee (RLS):
-- todo cambio pasa por funciones SECURITY DEFINER que validan al actor con
-- auth.uid() y anotan la bitácora. Depende de 0001, 0002, 0017, 0018 y 0019.
-- =============================================================================

-- Los valores nuevos no se usan dentro de esta migración.
alter type public.tipo_notificacion add value if not exists 'correspondencia_asignada';
alter type public.tipo_notificacion add value if not exists 'correspondencia_vencimiento';
alter type public.tipo_notificacion add value if not exists 'correspondencia_por_firmar';
alter type public.tipo_notificacion add value if not exists 'correspondencia_decidida';

create type public.sentido_correspondencia as enum ('entrada', 'salida', 'interna');
create type public.tipo_correspondencia as enum ('carta', 'memorando', 'pqrsf', 'correo_oficial');
create type public.medio_correspondencia as enum
  ('ventanilla', 'mensajeria', 'correo_electronico', 'formulario_web');
create type public.estado_correspondencia as enum (
  'radicada', 'en_tramite', 'cerrada',                              -- recibidas
  'proyectada', 'en_aprobacion', 'devuelta', 'aprobada', 'enviada', -- proyectos
  'anulada'
);

-- -----------------------------------------------------------------------------
-- 1. Parámetros: ventanilla, plazos legales y festivos
-- -----------------------------------------------------------------------------
create table public.correspondencia_ventanilla (
  usuario_id uuid primary key references public.perfiles (usuario_id) on delete cascade,
  creado_en  timestamptz not null default now()
);
comment on table public.correspondencia_ventanilla is
  'Usuarios designados para radicar y repartir (además de los administradores).';

create table public.correspondencia_plazos (
  id           uuid primary key default gen_random_uuid(),
  nombre       text not null unique check (btrim(nombre) <> ''),
  dias_habiles int not null check (dias_habiles between 1 and 365),
  activo       boolean not null default true
);
insert into public.correspondencia_plazos (nombre, dias_habiles) values
  ('Petición general', 15),
  ('Solicitud de documentos o información', 10),
  ('Consulta', 30),
  ('Petición entre autoridades', 10);

create table public.festivos (
  fecha  date primary key,
  nombre text not null check (btrim(nombre) <> '')
);

-- Festivos de Colombia (Ley 51 de 1983): fijos, trasladables al lunes y los que
-- dependen de la Pascua (algoritmo de Meeus/Butcher).
create or replace function public.festivos_colombia(p_anio int)
returns table (fecha date, nombre text)
language plpgsql immutable set search_path = public
as $$
declare
  a int := p_anio % 19;
  b int := p_anio / 100;
  c int := p_anio % 100;
  h int := (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30;
  l int := (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7;
  m int := (a + 11 * h + 22 * l) / 451;
  v_pascua date := make_date(p_anio, (h + l - 7 * m + 114) / 31, (h + l - 7 * m + 114) % 31 + 1);
begin
  return query
    select make_date(p_anio, f.mes, f.dia), f.n
    from (values (1, 1, 'Año Nuevo'), (5, 1, 'Día del Trabajo'),
                 (7, 20, 'Independencia'), (8, 7, 'Batalla de Boyacá'),
                 (12, 8, 'Inmaculada Concepción'), (12, 25, 'Navidad')) f (mes, dia, n)
    union all
    select d.x + ((8 - extract(isodow from d.x)::int) % 7), d.n
    from (select make_date(p_anio, f.mes, f.dia) as x, f.n
          from (values (1, 6, 'Reyes Magos'), (3, 19, 'San José'),
                       (6, 29, 'San Pedro y San Pablo'), (8, 15, 'Asunción de la Virgen'),
                       (10, 12, 'Día de la Raza'), (11, 1, 'Todos los Santos'),
                       (11, 11, 'Independencia de Cartagena')) f (mes, dia, n)) d
    union all
    select v_pascua + f.dias, f.n
    from (values (-3, 'Jueves Santo'), (-2, 'Viernes Santo'), (43, 'Ascensión del Señor'),
                 (64, 'Corpus Christi'), (71, 'Sagrado Corazón')) f (dias, n);
end $$;

-- Dos festivos pueden caer el mismo día (p. ej. San Pedro y Sagrado Corazón).
insert into public.festivos (fecha, nombre)
select f.fecha, string_agg(f.nombre, ' / ')
from generate_series(2026, 2040) a, lateral public.festivos_colombia(a) f
group by f.fecha;

create or replace function public.hoy_colombia()
returns date language sql stable as $$
  select (now() at time zone 'America/Bogota')::date
$$;

-- Fecha que cae p_dias hábiles después de p_desde (sin contar p_desde).
create or replace function public.sumar_dias_habiles(p_desde date, p_dias int)
returns date
language plpgsql stable security definer set search_path = public
as $$
declare
  v date := p_desde;
  n int := 0;
begin
  if p_dias > 1000 then
    raise exception 'Demasiados días.';
  end if;
  while n < p_dias loop
    v := v + 1;
    if extract(isodow from v) < 6
       and not exists (select 1 from public.festivos f where f.fecha = v) then
      n := n + 1;
    end if;
  end loop;
  return v;
end $$;

-- -----------------------------------------------------------------------------
-- 2. Comunicaciones
-- -----------------------------------------------------------------------------
create table public.correspondencia_consecutivos (
  anio    int not null,
  sentido public.sentido_correspondencia not null,
  ultimo  int not null,
  primary key (anio, sentido)
);

create table public.correspondencia (
  id                 uuid primary key default gen_random_uuid(),
  sentido            public.sentido_correspondencia not null,
  -- true: la proyecta una oficina y pasa por aprobación (salidas y respuestas).
  es_proyecto        boolean not null default false,
  estado             public.estado_correspondencia not null,
  radicado           text unique,
  radicado_en        timestamptz,
  tipo               public.tipo_correspondencia not null,
  plazo_id           uuid references public.correspondencia_plazos (id) on delete restrict,
  serie_id           uuid references public.series (id) on delete set null,
  remitente          text not null check (btrim(remitente) <> ''),
  destinatario       text not null check (btrim(destinatario) <> ''),
  contacto           text,
  asunto             text not null check (btrim(asunto) <> '' and length(asunto) <= 500),
  descripcion        text,
  medio              public.medio_correspondencia,
  folios             int not null default 1 check (folios >= 0),
  anexos             text,
  oficina_id         uuid references public.oficinas (id) on delete restrict,
  responsable_id     uuid references public.perfiles (usuario_id) on delete restrict,
  responsable_nombre text,
  vence_en           date,
  aviso_previo_en    timestamptz,
  aviso_vencido_en   timestamptz,
  respuesta_a        uuid references public.correspondencia (id) on delete restrict,
  ronda              int not null default 0,
  paso_actual        int,
  cierre_motivo      text,
  cerrado_en         timestamptz,
  drive_file_id      text unique,
  drive_enlace       text,
  archivo_nombre     text,
  archivo_sha256     text,
  creado_por         uuid not null references public.perfiles (usuario_id) on delete restrict,
  creado_por_nombre  text not null,
  creado_en          timestamptz not null default now(),
  actualizado_en     timestamptz not null default now(),
  constraint correspondencia_radicado_coherente check (
    (radicado is null) = (radicado_en is null)
    and (radicado is not null or es_proyecto)
  )
);
create index correspondencia_estado_idx on public.correspondencia (estado, vence_en);
create index correspondencia_oficina_idx on public.correspondencia (oficina_id);
create index correspondencia_responsable_idx on public.correspondencia (responsable_id);
create index correspondencia_creado_idx on public.correspondencia (creado_en desc);
-- A lo sumo una respuesta vigente por comunicación.
create unique index correspondencia_respuesta_idx
  on public.correspondencia (respuesta_a)
  where respuesta_a is not null and estado <> 'anulada';

create trigger correspondencia_tocar_before_update
  before update on public.correspondencia
  for each row execute function public.tocar_actualizado();

create table public.correspondencia_pasos (
  id                 uuid primary key default gen_random_uuid(),
  correspondencia_id uuid not null references public.correspondencia (id) on delete restrict,
  ronda              int not null,
  orden              int not null check (orden >= 1),
  aprobador_id       uuid not null references public.perfiles (usuario_id) on delete restrict,
  aprobador_nombre   text not null,
  estado             public.estado_paso not null default 'pendiente',
  comentario         text,
  decidido_en        timestamptz,
  unique (correspondencia_id, ronda, orden)
);
create index correspondencia_pasos_aprobador_idx
  on public.correspondencia_pasos (aprobador_id, estado);

create table public.correspondencia_firmas (
  id                 uuid primary key default gen_random_uuid(),
  paso_id            uuid not null unique references public.correspondencia_pasos (id) on delete restrict,
  correspondencia_id uuid not null references public.correspondencia (id) on delete restrict,
  firmante_id        uuid not null references public.perfiles (usuario_id) on delete restrict,
  firmante_nombre    text not null,
  rol                text not null,
  tipo_firma         text not null default 'simple',
  hash_sha256        text not null,
  ip                 text,
  firmado_en         timestamptz not null default now()
);
create index correspondencia_firmas_corr_idx on public.correspondencia_firmas (correspondencia_id);

create table public.correspondencia_bitacora (
  id                 bigint generated always as identity primary key,
  correspondencia_id uuid not null references public.correspondencia (id) on delete restrict,
  actor_id           uuid,
  actor_nombre       text not null,
  accion             text not null,
  detalle            text,
  creado_en          timestamptz not null default now()
);
create index correspondencia_bitacora_corr_idx
  on public.correspondencia_bitacora (correspondencia_id, id);

-- CA-8: append-only (función de 0017).
create trigger correspondencia_firmas_append_only
  before update or delete on public.correspondencia_firmas
  for each row execute function public.bloquear_modificacion();
create trigger correspondencia_bitacora_append_only
  before update or delete on public.correspondencia_bitacora
  for each row execute function public.bloquear_modificacion();

-- -----------------------------------------------------------------------------
-- 3. Permisos
-- -----------------------------------------------------------------------------
create or replace function public.es_ventanilla()
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(public.puede_aprobar_trd(), false)
      or (coalesce(public.puede_crear_registros(), false)
          and exists (select 1 from public.correspondencia_ventanilla v
                      where v.usuario_id = auth.uid()))
$$;

-- Vínculo directo del usuario con una comunicación.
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
                 where r.oficina_id = c.oficina_id and r.usuario_id = auth.uid())
      or exists (select 1 from public.correspondencia_pasos p
                 where p.correspondencia_id = c.id and p.aprobador_id = auth.uid())))
$$;

-- CA-9. La entrada y su respuesta se ven juntas.
create or replace function public.puede_ver_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.es_lector() and (
    public.es_ventanilla()
    or public.participa_en_correspondencia(p_id)
    or exists (select 1 from public.correspondencia c
               where (c.id = p_id and public.participa_en_correspondencia(c.respuesta_a))
                  or (c.respuesta_a = p_id and public.participa_en_correspondencia(c.id))))
$$;

-- Actuar sobre ella: ventanilla, responsable, su oficina o el autor del proyecto.
-- No basta con ser aprobador, y el rol 'consulta' nunca actúa.
create or replace function public.puede_gestionar_correspondencia(p_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.es_ventanilla() or (
    coalesce(public.puede_crear_registros(), false) and exists (
      select 1 from public.correspondencia c
      where c.id = p_id and (
        c.responsable_id = auth.uid()
        or (c.es_proyecto and c.creado_por = auth.uid())
        or exists (select 1 from public.responsables_oficina r
                   where r.oficina_id = c.oficina_id and r.usuario_id = auth.uid()))))
$$;

-- -----------------------------------------------------------------------------
-- 4. Auxiliares internas (sin permiso de ejecución para el cliente)
-- -----------------------------------------------------------------------------
create or replace function public.correspondencia_nombre(p_usuario uuid)
returns text
language sql stable security definer set search_path = public
as $$
  select coalesce(nullif(btrim(nombre_completo), ''), email)
  from public.perfiles where usuario_id = p_usuario
$$;

create or replace function public.correspondencia_anotar(p_id uuid, p_accion text, p_detalle text)
returns void
language sql security definer set search_path = public
as $$
  insert into public.correspondencia_bitacora
    (correspondencia_id, actor_id, actor_nombre, accion, detalle)
  values (p_id, auth.uid(), coalesce(public.correspondencia_nombre(auth.uid()), 'Sistema'),
          p_accion, nullif(btrim(coalesce(p_detalle, '')), ''))
$$;

-- CA-1: el bloqueo de la fila del consecutivo serializa las radicaciones.
create or replace function public.correspondencia_siguiente_radicado(
  p_sentido public.sentido_correspondencia
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_anio int := extract(year from public.hoy_colombia())::int;
  v_n int;
begin
  insert into public.correspondencia_consecutivos as k (anio, sentido, ultimo)
  values (v_anio, p_sentido, 1)
  on conflict (anio, sentido) do update set ultimo = k.ultimo + 1
  returning k.ultimo into v_n;
  return upper(left(p_sentido::text, 1)) || '-' || v_anio || '-' || lpad(v_n::text, 6, '0');
end $$;

create or replace function public.correspondencia_vencimiento(p_plazo uuid, p_desde date)
returns date
language sql stable security definer set search_path = public
as $$
  select public.sumar_dias_habiles(p_desde, dias_habiles)
  from public.correspondencia_plazos where id = p_plazo
$$;

-- Lee y bloquea la comunicación, o falla.
create or replace function public.correspondencia_bloquear(p_id uuid)
returns public.correspondencia
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia;
begin
  select * into v from public.correspondencia where id = p_id for update;
  if v.id is null then
    raise exception 'La comunicación no existe.';
  end if;
  return v;
end $$;

-- -----------------------------------------------------------------------------
-- 5. Entradas e internas: radicar, clasificar, repartir y cerrar
-- -----------------------------------------------------------------------------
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
     contacto, asunto, descripcion, medio, folios, anexos, vence_en, creado_por, creado_por_nombre)
  values
    (v_sentido, 'radicada', v_radicado, now(), v_tipo, v_plazo,
     nullif(p ->> 'serie_id', '')::uuid,
     btrim(coalesce(p ->> 'remitente', '')), btrim(coalesce(p ->> 'destinatario', '')),
     nullif(btrim(p ->> 'contacto'), ''), btrim(coalesce(p ->> 'asunto', '')),
     nullif(btrim(p ->> 'descripcion'), ''),
     (p ->> 'medio')::public.medio_correspondencia,
     coalesce(nullif(p ->> 'folios', '')::int, 1), nullif(btrim(p ->> 'anexos'), ''),
     public.correspondencia_vencimiento(v_plazo, public.hoy_colombia()),
     auth.uid(), public.correspondencia_nombre(auth.uid()))
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'radicada', v_radicado);
  return jsonb_build_object('id', v_id, 'radicado', v_radicado);
end $$;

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
      p_plazo, (v.radicado_en at time zone 'America/Bogota')::date) end;
  update public.correspondencia
    set tipo = p_tipo, plazo_id = p_plazo, serie_id = p_serie, vence_en = v_vence,
        aviso_previo_en = case when v_vence is distinct from v.vence_en then null else aviso_previo_en end,
        aviso_vencido_en = case when v_vence is distinct from v.vence_en then null else aviso_vencido_en end
    where id = p_id;
  perform public.correspondencia_anotar(p_id, 'clasificada',
    'Tipo: ' || p_tipo || coalesce('; vence ' || v_vence, '; sin vencimiento')
    || coalesce('; serie ' || (select codigo || ' ' || nombre from public.series where id = p_serie), ''));
end $$;

-- CA-4: reparto y reasignación. Devuelve true si es una reasignación.
create or replace function public.repartir_correspondencia(
  p_id uuid, p_oficina uuid, p_responsable uuid, p_motivo text
) returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
  v_oficina text;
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
  update public.correspondencia
    set estado = 'en_tramite', oficina_id = p_oficina, responsable_id = p_responsable,
        responsable_nombre = public.correspondencia_nombre(p_responsable),
        aviso_previo_en = null, aviso_vencido_en = null
    where id = p_id;
  perform public.correspondencia_anotar(p_id,
    case when v.estado = 'radicada' then 'repartida' else 'reasignada' end,
    v_oficina || ' — ' || public.correspondencia_nombre(p_responsable)
    || coalesce('. Motivo: ' || nullif(btrim(p_motivo), ''), ''));
  return v.estado = 'en_tramite';
end $$;

-- CA-7: cierre sin respuesta, con justificación.
create or replace function public.cerrar_correspondencia(p_id uuid, p_motivo text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
begin
  if not public.puede_gestionar_correspondencia(p_id) then
    raise exception 'No tienes permiso para cerrar esta comunicación.';
  end if;
  if v.estado not in ('radicada', 'en_tramite') then
    raise exception 'La comunicación no está abierta.';
  end if;
  if coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Justifica por qué no requiere respuesta.';
  end if;
  if exists (select 1 from public.correspondencia
             where respuesta_a = p_id and estado <> 'anulada') then
    raise exception 'Hay una respuesta en curso: radícala o anúlala primero.';
  end if;
  update public.correspondencia
    set estado = 'cerrada', cierre_motivo = btrim(p_motivo), cerrado_en = now()
    where id = p_id;
  perform public.correspondencia_anotar(p_id, 'cerrada', 'No requiere respuesta: ' || btrim(p_motivo));
end $$;

create or replace function public.anular_correspondencia(p_id uuid, p_motivo text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v public.correspondencia := public.correspondencia_bloquear(p_id);
begin
  if not (case when v.es_proyecto then public.puede_gestionar_correspondencia(p_id)
               else public.es_ventanilla() end) then
    raise exception 'No tienes permiso para anular esta comunicación.';
  end if;
  if v.estado in ('cerrada', 'enviada', 'anulada') then
    raise exception 'La comunicación ya no se puede anular.';
  end if;
  if coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Escribe el motivo de la anulación.';
  end if;
  if exists (select 1 from public.correspondencia
             where respuesta_a = p_id and estado <> 'anulada') then
    raise exception 'Hay una respuesta en curso: anúlala primero.';
  end if;
  update public.correspondencia
    set estado = 'anulada', cierre_motivo = btrim(p_motivo), cerrado_en = now()
    where id = p_id;
  perform public.correspondencia_anotar(p_id, 'anulada', p_motivo);
end $$;

-- CA-3: vincula el PDF ya subido a Drive. El soporte de lo radicado se adjunta
-- una sola vez; el de un proyecto se reemplaza mientras no esté en aprobación.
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
    if not public.es_ventanilla() then
      raise exception 'Solo la ventanilla adjunta el soporte de lo radicado.';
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

-- -----------------------------------------------------------------------------
-- 6. Salidas y respuestas: proyectar, aprobar (firma) y radicar
-- -----------------------------------------------------------------------------
-- p_id null crea el proyecto; con valor, lo corrige.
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
          serie_id = nullif(p ->> 'serie_id', '')::uuid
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
     creado_por, creado_por_nombre)
  select
    -- La respuesta a una interna también es interna.
    case when v_origen.sentido = 'interna' then 'interna' else 'salida' end::public.sentido_correspondencia,
    true, 'proyectada', (p ->> 'tipo')::public.tipo_correspondencia,
    nullif(p ->> 'serie_id', '')::uuid, o.nombre,
    btrim(coalesce(p ->> 'destinatario', '')), nullif(btrim(p ->> 'contacto'), ''),
    btrim(coalesce(p ->> 'asunto', '')), nullif(btrim(p ->> 'descripcion'), ''),
    coalesce(nullif(p ->> 'folios', '')::int, 1), nullif(btrim(p ->> 'anexos'), ''),
    v_oficina, auth.uid(), public.correspondencia_nombre(auth.uid()), v_origen_id,
    auth.uid(), public.correspondencia_nombre(auth.uid())
  from public.oficinas o where o.id = v_oficina
  returning id into v_id;
  perform public.correspondencia_anotar(v_id, 'proyectada',
    case when v_origen_id is not null then 'Respuesta a ' || v_origen.radicado end);
  if v_origen_id is not null then
    perform public.correspondencia_anotar(v_origen_id, 'respuesta_proyectada', p ->> 'asunto');
  end if;
  return v_id;
end $$;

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

-- CA-6: solo decide el aprobador en turno; aprobar deja la firma.
create or replace function public.decidir_correspondencia(
  p_id uuid, p_aprobar boolean, p_comentario text, p_ip text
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
  insert into public.correspondencia_firmas
    (paso_id, correspondencia_id, firmante_id, firmante_nombre, rol, hash_sha256, ip)
  values (v_paso.id, p_id, auth.uid(), public.correspondencia_nombre(auth.uid()),
          public.rol_actual()::text, v.archivo_sha256, nullif(btrim(coalesce(p_ip, '')), ''));
  perform public.correspondencia_anotar(p_id, 'firmada',
    'SHA-256 ' || v.archivo_sha256 || coalesce('. ' || v_nota, ''));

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

-- CA-7: radica la salida aprobada y cierra la comunicación que responde.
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
  if not public.es_ventanilla() then
    raise exception 'Solo la ventanilla puede radicar.';
  end if;
  -- Mismo orden de bloqueo que al proyectar: primero la comunicación de origen.
  select respuesta_a into v_origen from public.correspondencia where id = p_id;
  if v_origen is not null then
    perform public.correspondencia_bloquear(v_origen);
  end if;
  v := public.correspondencia_bloquear(p_id);
  if v.estado <> 'aprobada' then
    raise exception 'Solo se radica una comunicación aprobada.';
  end if;
  if p_medio is null then
    raise exception 'Indica el medio de envío.';
  end if;
  v_radicado := public.correspondencia_siguiente_radicado(v.sentido);
  update public.correspondencia
    set estado = 'enviada', radicado = v_radicado, radicado_en = now(), medio = p_medio
    where id = p_id;
  perform public.correspondencia_anotar(p_id, 'radicada', v_radicado);
  if v_origen is not null then
    update public.correspondencia
      set estado = 'cerrada', cerrado_en = now(), cierre_motivo = 'Respondida con ' || v_radicado
      where id = v_origen;
    perform public.correspondencia_anotar(v_origen, 'cerrada', 'Respondida con ' || v_radicado);
  end if;
  return v_radicado;
end $$;

-- -----------------------------------------------------------------------------
-- 7. Alertas de vencimiento (CA-5): una antes (3 días hábiles) y otra al vencer
-- -----------------------------------------------------------------------------
create or replace function public.avisar_vencimientos_correspondencia()
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_hoy date := public.hoy_colombia();
  v_limite date := public.sumar_dias_habiles(v_hoy, 3);
  r record;
begin
  for r in
    select c.id, c.radicado, c.asunto, c.vence_en, c.responsable_id, c.vence_en < v_hoy as vencida
    from public.correspondencia c
    where c.estado in ('radicada', 'en_tramite')
      and ((c.vence_en < v_hoy and c.aviso_vencido_en is null)
        or (c.vence_en between v_hoy and v_limite and c.aviso_previo_en is null))
    for update skip locked
  loop
    -- Al responsable siempre; a la ventanilla si venció o si nadie la tiene.
    insert into public.notificaciones
      (destinatario, tipo, asunto, mensaje, entidad_tipo, entidad_id)
    select d.uid, 'correspondencia_vencimiento',
           case when r.vencida then 'Vencida — ' else 'Por vencer — ' end || r.radicado,
           r.asunto || ' (vence ' || to_char(r.vence_en, 'DD/MM/YYYY') || ')',
           'correspondencia', r.id
    from (select r.responsable_id as uid where r.responsable_id is not null
          union
          select usuario_id from public.correspondencia_ventanilla
          where r.vencida or r.responsable_id is null) d;
    update public.correspondencia
      set aviso_vencido_en = case when r.vencida then now() else aviso_vencido_en end,
          aviso_previo_en = case when r.vencida then aviso_previo_en else now() end
      where id = r.id;
  end loop;
end $$;

-- Límite de "por vencer" para el tablero.
create or replace function public.limite_por_vencer_correspondencia()
returns date
language sql stable security definer set search_path = public
as $$
  select public.sumar_dias_habiles(public.hoy_colombia(), 3)
$$;

-- Cada día a las 06:00 de Colombia. Nunca debe tumbar la migración (ver 0013).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('docunova-correspondencia', '0 11 * * *',
      $cron$select public.avisar_vencimientos_correspondencia();$cron$);
  else
    raise notice 'pg_cron no está disponible: las alertas se emiten al abrir el módulo.';
  end if;
exception
  when others then
    raise notice 'No se pudo programar la alerta de correspondencia (%).', sqlerrm;
end $$;

-- -----------------------------------------------------------------------------
-- 8. RLS y privilegios
-- -----------------------------------------------------------------------------
alter table public.correspondencia              enable row level security;
alter table public.correspondencia_pasos        enable row level security;
alter table public.correspondencia_firmas       enable row level security;
alter table public.correspondencia_bitacora     enable row level security;
alter table public.correspondencia_consecutivos enable row level security;
alter table public.correspondencia_ventanilla   enable row level security;
alter table public.correspondencia_plazos       enable row level security;
alter table public.festivos                     enable row level security;

create policy "correspondencia_select" on public.correspondencia
  for select to authenticated using (public.puede_ver_correspondencia(id));
create policy "correspondencia_pasos_select" on public.correspondencia_pasos
  for select to authenticated using (public.puede_ver_correspondencia(correspondencia_id));
create policy "correspondencia_firmas_select" on public.correspondencia_firmas
  for select to authenticated using (public.puede_ver_correspondencia(correspondencia_id));
create policy "correspondencia_bitacora_select" on public.correspondencia_bitacora
  for select to authenticated using (public.puede_ver_correspondencia(correspondencia_id));

create policy "correspondencia_ventanilla_select" on public.correspondencia_ventanilla
  for select to authenticated using (public.es_lector());
create policy "correspondencia_ventanilla_write" on public.correspondencia_ventanilla
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());
create policy "correspondencia_plazos_select" on public.correspondencia_plazos
  for select to authenticated using (public.es_lector());
create policy "correspondencia_plazos_write" on public.correspondencia_plazos
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());
create policy "festivos_select" on public.festivos
  for select to authenticated using (public.es_lector());
create policy "festivos_write" on public.festivos
  for all to authenticated
  using (public.puede_aprobar_trd()) with check (public.puede_aprobar_trd());

-- Supabase concede todo por defecto a anon/authenticated: se deja lo justo.
revoke all on public.correspondencia, public.correspondencia_pasos,
  public.correspondencia_firmas, public.correspondencia_bitacora,
  public.correspondencia_consecutivos, public.correspondencia_ventanilla,
  public.correspondencia_plazos, public.festivos from anon, authenticated;
grant select on public.correspondencia, public.correspondencia_pasos,
  public.correspondencia_firmas, public.correspondencia_bitacora to authenticated;
grant select, insert, update, delete on public.correspondencia_ventanilla,
  public.correspondencia_plazos, public.festivos to authenticated;

-- Internas: ni siquiera un usuario autenticado puede invocarlas.
revoke all on function
  public.correspondencia_nombre(uuid),
  public.correspondencia_anotar(uuid, text, text),
  public.correspondencia_siguiente_radicado(public.sentido_correspondencia),
  public.correspondencia_vencimiento(uuid, date),
  public.correspondencia_bloquear(uuid)
  from public, anon, authenticated;

revoke all on function
  public.es_ventanilla(),
  public.participa_en_correspondencia(uuid),
  public.puede_ver_correspondencia(uuid),
  public.puede_gestionar_correspondencia(uuid),
  public.sumar_dias_habiles(date, int),
  public.radicar_correspondencia(jsonb),
  public.clasificar_correspondencia(uuid, public.tipo_correspondencia, uuid, uuid),
  public.repartir_correspondencia(uuid, uuid, uuid, text),
  public.cerrar_correspondencia(uuid, text),
  public.anular_correspondencia(uuid, text),
  public.adjuntar_soporte_correspondencia(uuid, text, text, text, text),
  public.guardar_proyecto_correspondencia(uuid, jsonb),
  public.enviar_correspondencia_aprobacion(uuid, uuid[]),
  public.decidir_correspondencia(uuid, boolean, text, text),
  public.radicar_salida_correspondencia(uuid, public.medio_correspondencia),
  public.avisar_vencimientos_correspondencia(),
  public.limite_por_vencer_correspondencia()
  from public, anon;
grant execute on function
  public.es_ventanilla(),
  public.participa_en_correspondencia(uuid),
  public.puede_ver_correspondencia(uuid),
  public.puede_gestionar_correspondencia(uuid),
  public.sumar_dias_habiles(date, int),
  public.radicar_correspondencia(jsonb),
  public.clasificar_correspondencia(uuid, public.tipo_correspondencia, uuid, uuid),
  public.repartir_correspondencia(uuid, uuid, uuid, text),
  public.cerrar_correspondencia(uuid, text),
  public.anular_correspondencia(uuid, text),
  public.adjuntar_soporte_correspondencia(uuid, text, text, text, text),
  public.guardar_proyecto_correspondencia(uuid, jsonb),
  public.enviar_correspondencia_aprobacion(uuid, uuid[]),
  public.decidir_correspondencia(uuid, boolean, text, text),
  public.radicar_salida_correspondencia(uuid, public.medio_correspondencia),
  public.avisar_vencimientos_correspondencia(),
  public.limite_por_vencer_correspondencia()
  to authenticated;

NOTIFY pgrst, 'reload schema';


-- >>>>>>>>>> 0021_correspondencia_participantes.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0022_correspondencia_entregas.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0023_correspondencia_internas.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0024_correspondencia_salidas.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0025_correspondencia_correcciones.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0026_documentos_correcciones.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0026 Documentos y Registros: correcciones (specs 007 y 009)
-- Eliminar un documento ya no arrastra lo diligenciado, cada registro conserva
-- las preguntas que respondió y el flujo de firmas congela el registro completo.
-- No borra datos. Depende de 0019. La versión anterior de la aplicación sigue
-- funcionando. Después de publicar la nueva se aplica 0027.
-- =============================================================================

-- 1. Un documento con registros no se elimina: se archiva (007, CA-8).
alter table public.registros drop constraint registros_documento_id_fkey;
alter table public.registros
  add constraint registros_documento_id_fkey
  foreign key (documento_id) references public.documentos (id) on delete restrict;

-- 2. Copia de las preguntas tal como estaban al diligenciar (007, CA-9).
alter table public.registros
  add column formulario_campos jsonb not null default '[]'::jsonb;
comment on column public.registros.formulario_campos is
  'Campos del formulario al momento de diligenciarlo; los pone la base de datos.';

-- Lo ya diligenciado toma la definición vigente: es la única que se conserva.
alter table public.registros disable trigger registros_tocar_before_update;
update public.registros r
  set formulario_campos = d.campos_formulario
  from public.documentos d
  where d.id = r.documento_id and d.tipo = 'formulario_electronico';
alter table public.registros enable trigger registros_tocar_before_update;

create or replace function public.copiar_campos_formulario()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.formulario_campos := coalesce(
    (select d.campos_formulario from public.documentos d
     where d.id = new.documento_id and d.tipo = 'formulario_electronico'),
    '[]'::jsonb);
  return new;
end $$;
create trigger registros_copiar_campos
  before insert on public.registros
  for each row execute function public.copiar_campos_formulario();

-- 3. Con un flujo en curso o aprobado no cambia nada del registro, tampoco su
--    documento ni su estado; al aprobarse, el flujo lo completa (009, CA-6).
create or replace function public.congelar_registro_en_flujo()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_flujo public.estado_solicitud;
  -- oficina_id queda libre: se vacía si se elimina la oficina (0003).
  v_libres text[] := array['estado', 'oficina_id', 'actualizado_en'];
begin
  select s.estado into v_flujo from public.aprobacion_solicitudes s
  where s.registro_id = old.id and s.estado in ('en_curso', 'aprobada');
  if v_flujo is null then
    return new;
  end if;
  if to_jsonb(new) - v_libres is distinct from to_jsonb(old) - v_libres then
    raise exception 'El registro está en aprobación o aprobado; su contenido no puede cambiar.';
  end if;
  if new.estado is distinct from old.estado
     and not (v_flujo = 'aprobada' and new.estado = 'completado') then
    raise exception 'El registro está en aprobación o aprobado; su estado lo decide el flujo.';
  end if;
  return new;
end $$;

NOTIFY pgrst, 'reload schema';


-- >>>>>>>>>> 0027_registros_permisos.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0027 Registros: permisos mínimos (spec 007, CA-10)
-- Los datos del archivo de Drive los escribe solo el servidor, tras comprobar que
-- está en la carpeta del documento. Un usuario crea registros de formulario y
-- cambia el estado; nada más. No toca datos. Depende de 0026.
-- APLICAR DESPUÉS de publicar la aplicación: con la versión anterior no se
-- podrían adjuntar archivos.
-- =============================================================================

revoke insert, update on public.registros from anon, authenticated;
grant insert (documento_id, usuario_id, oficina_id, datos_formulario, cargado_por_nombre)
  on public.registros to authenticated;
grant update (estado) on public.registros to authenticated;

NOTIFY pgrst, 'reload schema';


-- >>>>>>>>>> 0028_reuniones.sql <<<<<<<<<<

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


-- >>>>>>>>>> 0029_correspondencia_etiquetas.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0029 Correspondencia: etiquetas preimpresas (spec 011)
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
  'Histórico: desde 0029 las aprobaciones de correspondencia no llevan firma electrónica.';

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


-- >>>>>>>>>> 0030_ventanilla_virtual.sql <<<<<<<<<<

-- =============================================================================
-- DocuNOVA — 0030 Ventanilla virtual y orden de los radicados (spec 012)
-- 1. Las etiquetas se activan en orden: no se puede usar una si falta registrar
--    (o anular) otra anterior de la misma dependencia.
-- 2. Una persona sin usuario radica en línea con PDF e imágenes. Lo hace el
--    servidor con la clave de servicio, después de comprobar los archivos.
-- Depende de 0029.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Orden de los números
-- -----------------------------------------------------------------------------
create or replace function public.correspondencia_codigo(p_oficina uuid)
returns text
language plpgsql stable security definer set search_path = public
as $$
declare
  v text;
begin
  select regexp_replace(upper(codigo), '[^A-Z0-9]', '', 'g') into v
    from public.oficinas where id = p_oficina and activo;
  if coalesce(v, '') = '' then
    raise exception 'Elige una dependencia activa y con código.';
  end if;
  return v;
end $$;

-- Siguiente número de una serie. Mismo formato que en 0029.
create or replace function public.correspondencia_numero(
  p_sentido public.sentido_correspondencia, p_codigo text
) returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_anio int := extract(year from public.hoy_colombia())::int;
  v_n int;
  v_azar bytea := uuid_send(gen_random_uuid());
  v_radicado text;
begin
  insert into public.correspondencia_consecutivos as k (anio, sentido, codigo, ultimo)
  values (v_anio, p_sentido, p_codigo, 1)
  on conflict (anio, sentido, codigo) do update set ultimo = k.ultimo + 1
  returning k.ultimo into v_n;
  v_radicado := upper(left(p_sentido::text, 1)) || '-' || p_codigo || '-' || v_anio || '-'
    || lpad(v_n::text, greatest(4, length(v_n::text)), '0');
  if p_sentido = 'entrada' then
    select v_radicado || '-' || string_agg(
        substr('23456789ABCDEFGHJKLMNPQRSTUVWXYZ', get_byte(v_azar, i) % 32 + 1, 1), '' order by i)
      into v_radicado from generate_series(0, 3) i;
  end if;
  return v_radicado;
end $$;

-- Una entrada sin etiqueta lleva su propia serie (E-1011D-…): si tomara el número
-- siguiente al de las etiquetas impresas, saltaría las que aún no se han usado.
create or replace function public.correspondencia_siguiente_radicado(
  p_sentido public.sentido_correspondencia, p_oficina uuid
) returns text
language sql security definer set search_path = public
as $$
  select public.correspondencia_numero(p_sentido,
    public.correspondencia_codigo(p_oficina) || case when p_sentido = 'entrada' then 'D' else '' end)
$$;

-- Igual que en 0029, con la serie propia de las etiquetas.
create or replace function public.generar_etiquetas_correspondencia(p_oficina uuid, p_hojas int)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_lote uuid := gen_random_uuid();
  v_codigo text;
begin
  if not coalesce(public.puede_aprobar_trd(), false) then
    raise exception 'Solo un administrador genera etiquetas.';
  end if;
  if p_hojas is null or p_hojas not between 1 and 20 then
    raise exception 'Genera entre 1 y 20 hojas a la vez.';
  end if;
  v_codigo := public.correspondencia_codigo(p_oficina);
  for i in 1 .. p_hojas * 16 loop
    insert into public.correspondencia_etiquetas
      (radicado, lote, orden, oficina_id, creado_por, creado_por_nombre)
    values (public.correspondencia_numero('entrada', v_codigo), v_lote, i, p_oficina,
            auth.uid(), public.correspondencia_nombre(auth.uid()));
  end loop;
  return v_lote;
end $$;

-- El mensaje no muestra los cuatro caracteres finales: dan acceso a la consulta.
create or replace function public.etiquetas_en_orden()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_falta text;
begin
  select radicado into v_falta from public.correspondencia_etiquetas
    where usada_en is null and anulada_en is null
      and split_part(radicado, '-', 2) = split_part(new.radicado, '-', 2)
      and (split_part(radicado, '-', 3)::int, split_part(radicado, '-', 4)::int)
        < (split_part(new.radicado, '-', 3)::int, split_part(new.radicado, '-', 4)::int)
    order by split_part(radicado, '-', 3)::int, split_part(radicado, '-', 4)::int
    limit 1;
  if v_falta is not null then
    raise exception 'Las etiquetas se registran en orden: falta la %. Regístrala primero o, si se dañó o se perdió, pide a un administrador que la anule.',
      left(v_falta, -5);
  end if;
  return new;
end $$;
create trigger correspondencia_etiquetas_orden
  before update of usada_en on public.correspondencia_etiquetas
  for each row when (old.usada_en is null and new.usada_en is not null)
  execute function public.etiquetas_en_orden();

-- -----------------------------------------------------------------------------
-- 2. Ventanilla virtual
-- -----------------------------------------------------------------------------
-- Lo que radica una persona externa no tiene usuario que lo haya creado.
alter table public.correspondencia
  alter column creado_por drop not null,
  add constraint correspondencia_autor check (creado_por is not null or sentido = 'entrada');

create table public.correspondencia_adjuntos (
  id                 uuid primary key default gen_random_uuid(),
  correspondencia_id uuid not null references public.correspondencia (id) on delete restrict,
  orden              int not null check (orden >= 1),
  nombre             text not null check (btrim(nombre) <> '' and length(nombre) <= 200),
  tipo               text not null check (tipo in ('application/pdf', 'image/jpeg', 'image/png')),
  tamano             bigint not null check (tamano > 0),
  drive_file_id      text not null unique,
  sha256             text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  creado_en          timestamptz not null default now(),
  unique (correspondencia_id, orden)
);
create trigger correspondencia_adjuntos_append_only
  before update or delete on public.correspondencia_adjuntos
  for each row execute function public.bloquear_modificacion();
alter table public.correspondencia_adjuntos enable row level security;
create policy "correspondencia_adjuntos_select" on public.correspondencia_adjuntos
  for select to authenticated using (public.puede_ver_correspondencia(correspondencia_id));
revoke all on public.correspondencia_adjuntos from anon, authenticated;
grant select on public.correspondencia_adjuntos to authenticated;

-- Radicaciones en curso: lo diligenciado mientras suben los archivos. Solo las
-- usa el servidor y se borran al día siguiente.
create table public.ventanilla_solicitudes (
  id         uuid primary key default gen_random_uuid(),
  datos      jsonb not null,
  archivos   jsonb not null,
  carpeta_id text,
  -- Huella de la dirección IP, para limitar los envíos masivos.
  origen     text not null,
  correo     text not null,
  resultado  jsonb,
  creado_en  timestamptz not null default now()
);
create index ventanilla_solicitudes_creado_idx on public.ventanilla_solicitudes (creado_en);
alter table public.ventanilla_solicitudes enable row level security;
revoke all on public.ventanilla_solicitudes from anon, authenticated;
grant select, update, delete on public.ventanilla_solicitudes to service_role;

-- Guarda lo diligenciado antes de subir los archivos.
create or replace function public.iniciar_ventanilla_virtual(
  p jsonb, p_archivos jsonb, p_origen text
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_correo text := lower(btrim(coalesce(p ->> 'contacto_correo', '')));
  v_id uuid;
begin
  if btrim(coalesce(p ->> 'remitente', '')) = '' or btrim(coalesce(p ->> 'remitente_documento', '')) = ''
     or btrim(coalesce(p ->> 'asunto', '')) = '' then
    raise exception 'Escribe tu nombre, tu documento y el asunto.';
  end if;
  if v_correo !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Escribe un correo electrónico válido.';
  end if;
  if coalesce(p ->> 'autoriza', '') <> 'si' then
    raise exception 'Para radicar debes autorizar el tratamiento de tus datos personales.';
  end if;
  if jsonb_typeof(p_archivos) is distinct from 'array' or jsonb_array_length(p_archivos) not between 1 and 5 then
    raise exception 'Adjunta entre 1 y 5 archivos.';
  end if;
  perform public.correspondencia_cita(p ->> 'cita_radicado');

  -- De a una, para que los límites no se salten con envíos simultáneos.
  perform pg_advisory_xact_lock(hashtext('ventanilla_virtual'));
  if (select count(*) >= 10 from public.ventanilla_solicitudes
      where origen = p_origen and creado_en > now() - interval '1 hour')
     or (select count(*) >= 10 from public.ventanilla_solicitudes
         where correo = v_correo and creado_en > now() - interval '1 day')
     or (select count(*) >= 200 from public.ventanilla_solicitudes
         where creado_en > now() - interval '1 hour') then
    raise exception 'Hay demasiadas radicaciones seguidas. Inténtalo más tarde o acércate a la ventanilla.';
  end if;
  insert into public.ventanilla_solicitudes (datos, archivos, origen, correo)
  values (p, p_archivos, p_origen, v_correo) returning id into v_id;
  return v_id;
end $$;

-- Radica con los archivos ya comprobados por el servidor. Repetirla con la misma
-- solicitud devuelve el mismo radicado.
create or replace function public.radicar_ventanilla_virtual(p_solicitud uuid, p_archivos jsonb)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  s public.ventanilla_solicitudes;
  p jsonb;
  v_id uuid;
  v_radicado text;
  v_tipo public.tipo_correspondencia;
  v_plazo uuid;
  v_cita text;
  v_n int := jsonb_array_length(p_archivos);
  v_resultado jsonb;
begin
  select * into s from public.ventanilla_solicitudes where id = p_solicitud for update;
  if s.id is null then
    raise exception 'La radicación venció. Diligencia el formulario de nuevo.';
  end if;
  if s.resultado is not null then
    return s.resultado || '{"nueva": false}';
  end if;
  if v_n is distinct from jsonb_array_length(s.archivos) then
    raise exception 'Faltan archivos por subir.';
  end if;
  p := s.datos;
  v_cita := public.correspondencia_cita(p ->> 'cita_radicado');
  v_tipo := case when p ->> 'tipo' = 'pqrsf' then 'pqrsf' else 'carta' end;
  if v_tipo = 'pqrsf' then
    -- Plazo general mientras la ventanilla la clasifica; si no está, el más corto.
    select id into v_plazo from public.correspondencia_plazos where activo
      order by (nombre = 'Petición general') desc, dias_habiles limit 1;
  end if;
  v_radicado := public.correspondencia_numero('entrada', 'WEB');
  insert into public.correspondencia
    (sentido, estado, radicado, radicado_en, tipo, plazo_id, remitente, remitente_tipo,
     remitente_documento, destinatario, destinatario_tipo, contacto_correo, contacto_telefono,
     contacto_direccion, asunto, descripcion, medio, formato, folios, anexos, vence_en,
     recepcion_fecha, recepcion_nombre, cita_radicado, creado_por, creado_por_nombre)
  values
    ('entrada', 'radicada', v_radicado, now(), v_tipo, v_plazo, btrim(p ->> 'remitente'),
     coalesce(nullif(p ->> 'remitente_tipo', ''), 'particular')::public.tipo_participante,
     btrim(p ->> 'remitente_documento'),
     coalesce(nullif(btrim(p ->> 'destinatario'), ''), 'Cotecnova'), 'administrativo',
     s.correo, nullif(btrim(p ->> 'contacto_telefono'), ''),
     nullif(btrim(p ->> 'contacto_direccion'), ''), btrim(p ->> 'asunto'),
     nullif(btrim(p ->> 'descripcion'), ''), 'formulario_web', 'digital', 0,
     v_n || case when v_n = 1 then ' archivo digital' else ' archivos digitales' end,
     public.correspondencia_vencimiento(v_plazo, public.hoy_colombia()),
     public.hoy_colombia(), 'Ventanilla virtual', v_cita, null, 'Ventanilla virtual')
  returning id into v_id;
  insert into public.correspondencia_adjuntos
    (correspondencia_id, orden, nombre, tipo, tamano, drive_file_id, sha256)
  select v_id, a.orden, a.x ->> 'nombre', a.x ->> 'tipo', (a.x ->> 'tamano')::bigint,
         a.x ->> 'drive_file_id', a.x ->> 'sha256'
  from jsonb_array_elements(p_archivos) with ordinality a (x, orden);
  perform public.correspondencia_anotar(v_id, 'radicada',
    v_radicado || ' por la ventanilla virtual. Autorizó el tratamiento de sus datos personales'
    || coalesce('. Responde a ' || v_cita, ''));
  v_resultado := jsonb_build_object('id', v_id, 'radicado', v_radicado, 'radicado_en', now());
  update public.ventanilla_solicitudes set resultado = v_resultado, datos = '{}' where id = s.id;
  return v_resultado || '{"nueva": true}';
end $$;

-- Borra las de más de un día y devuelve las carpetas de las que no terminaron.
create or replace function public.limpiar_ventanilla_virtual()
returns setof text
language sql security definer set search_path = public
as $$
  with borradas as (
    delete from public.ventanilla_solicitudes
      where creado_en < now() - interval '1 day' returning carpeta_id, resultado)
  select carpeta_id from borradas where resultado is null and carpeta_id is not null
$$;

revoke all on function
  public.correspondencia_codigo(uuid),
  public.correspondencia_numero(public.sentido_correspondencia, text),
  public.etiquetas_en_orden(),
  public.iniciar_ventanilla_virtual(jsonb, jsonb, text),
  public.radicar_ventanilla_virtual(uuid, jsonb),
  public.limpiar_ventanilla_virtual()
  from public, anon, authenticated;
grant execute on function
  public.iniciar_ventanilla_virtual(jsonb, jsonb, text),
  public.radicar_ventanilla_virtual(uuid, jsonb),
  public.limpiar_ventanilla_virtual()
  to service_role;

NOTIFY pgrst, 'reload schema';


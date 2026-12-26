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

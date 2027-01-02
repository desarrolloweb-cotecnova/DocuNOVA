-- =============================================================================
-- DocuNOVA — 0029 Ventanilla virtual y orden de los radicados (spec 012)
-- 1. Las etiquetas se activan en orden: no se puede usar una si falta registrar
--    (o anular) otra anterior de la misma dependencia.
-- 2. Una persona sin usuario radica en línea con PDF e imágenes. Lo hace el
--    servidor con la clave de servicio, después de comprobar los archivos.
-- Depende de 0028.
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

-- Siguiente número de una serie. Mismo formato que en 0028.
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

-- Igual que en 0028, con la serie propia de las etiquetas.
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

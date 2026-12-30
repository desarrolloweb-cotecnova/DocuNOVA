-- =============================================================================
-- DocuNOVA — Prueba de documentos, registros y su aprobación (specs 007 y 009)
-- Usa usuarios ficticios y termina en ROLLBACK: no deja datos. Ejecutar en una
-- base de PRUEBAS con todas las migraciones aplicadas:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/documentos.sql
-- =============================================================================
begin;

create function pg_temp.soy(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p::text, true)
$$;
create function pg_temp.falla(p_sql text, p_msg text) returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm not ilike '%' || p_msg || '%' then
      raise exception 'Falló con otro error: "%" (se esperaba "%")', sqlerrm, p_msg;
    end if;
    return;
  end;
  raise exception 'Debió fallar (%): %', p_msg, p_sql;
end $$;
create function pg_temp.afirma(p boolean, p_que text) returns void language plpgsql as $$
begin
  if p is not true then raise exception 'NO SE CUMPLE: %', p_que; end if;
end $$;

-- 1: administrador · 2: autor · 3: aprobador · 4: consulta
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-00000000000' || n)::uuid, 'prueba' || n || '@cotecnova.edu.co'
from generate_series(1, 4) n;
alter table public.perfiles disable trigger perfiles_proteger_before_update;
update public.perfiles set activo = true, rol = case right(usuario_id::text, 1)
    when '1' then 'administrador' when '4' then 'consulta' else 'colaborador' end::public.rol_usuario
  where usuario_id::text like '00000000-0000-4000-8000-%';
alter table public.perfiles enable trigger perfiles_proteger_before_update;
insert into public.unidades (id, tipo, codigo, nombre)
  values ('00000000-0000-4000-9000-000000000001', 'eje', 'PRUEBA-E', 'Eje prueba');
insert into public.oficinas (id, unidad_id, codigo, nombre)
  values ('00000000-0000-4000-9000-000000000002', '00000000-0000-4000-9000-000000000001', 'PRUEBA-O', 'Oficina prueba');
insert into public.documentos (id, oficina_id, nombre, tipo, estado, campos_formulario) values
  ('00000000-0000-4000-a000-000000000001', '00000000-0000-4000-9000-000000000002', 'Formulario', 'formulario_electronico', 'activo',
   '[{"id":"campo_1","etiqueta":"Pregunta original","tipo":"texto","obligatorio":false}]'),
  ('00000000-0000-4000-a000-000000000002', '00000000-0000-4000-9000-000000000002', 'Sin registros', 'consulta', 'activo', '[]');

set local role authenticated;

-- Permisos de registros (007, CA-7 y CA-10)
select pg_temp.soy('00000000-0000-4000-8000-000000000004');
select pg_temp.falla($$insert into public.registros (documento_id, usuario_id)
  values ('00000000-0000-4000-a000-000000000001', '00000000-0000-4000-8000-000000000004')$$, 'row-level security');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.falla($$insert into public.registros (documento_id, usuario_id, drive_file_id)
  values ('00000000-0000-4000-a000-000000000002', '00000000-0000-4000-8000-000000000002', 'AJENO')$$, 'permission denied');
select pg_temp.falla($$insert into public.registros (documento_id, usuario_id, estado)
  values ('00000000-0000-4000-a000-000000000001', '00000000-0000-4000-8000-000000000002', 'completado')$$, 'permission denied');
insert into public.registros (documento_id, usuario_id, oficina_id, datos_formulario, cargado_por_nombre)
values ('00000000-0000-4000-a000-000000000001', '00000000-0000-4000-8000-000000000002',
        '00000000-0000-4000-9000-000000000002', '{"campo_1":"respuesta"}', 'Autor');
select pg_temp.falla('update public.registros set drive_file_id = ''AJENO''', 'permission denied');
select pg_temp.falla('update public.registros set datos_formulario = ''{}''', 'permission denied');

-- El registro conserva sus preguntas (007, CA-9)
select pg_temp.soy('00000000-0000-4000-8000-000000000001');
update public.documentos
  set campos_formulario = '[{"id":"campo_1","etiqueta":"Otra pregunta","tipo":"texto","obligatorio":false}]'
  where id = '00000000-0000-4000-a000-000000000001';
select pg_temp.afirma((select formulario_campos -> 0 ->> 'etiqueta' = 'Pregunta original' from public.registros), 'conserva la pregunta');

-- Eliminar (007, CA-8)
select pg_temp.falla('delete from public.documentos where id = ''00000000-0000-4000-a000-000000000001''', 'registros_documento_id_fkey');
delete from public.documentos where id = '00000000-0000-4000-a000-000000000002';
select pg_temp.afirma((select count(*) = 1 from public.documentos), 'sin registros sí se elimina');

-- El flujo congela el registro, incluso para funciones y el servidor (009, CA-6)
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select public.enviar_a_aprobacion((select id from public.registros), array['00000000-0000-4000-8000-000000000003']::uuid[]);
select pg_temp.falla('update public.registros set estado = ''completado''', 'lo decide el flujo');
select pg_temp.falla('update public.registros set estado = ''anulado''', 'lo decide el flujo');
reset role;
select pg_temp.falla('update public.registros set cargado_por_nombre = ''Otro''', 'no puede cambiar');
set local role authenticated;
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select public.decidir_aprobacion((select id from public.aprobacion_solicitudes), true, '', '127.0.0.1');
select pg_temp.afirma((select estado = 'completado' from public.registros), 'aprobado queda completado');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.falla('update public.registros set estado = ''anulado''', 'lo decide el flujo');

-- Sin flujo, el autor cambia el estado como siempre
insert into public.registros (documento_id, usuario_id, datos_formulario)
values ('00000000-0000-4000-a000-000000000001', '00000000-0000-4000-8000-000000000002', '{}');
update public.registros set estado = 'anulado' where estado = 'borrador';
select pg_temp.afirma((select count(*) = 1 from public.registros where estado = 'anulado'), 'anula un borrador sin flujo');

rollback;

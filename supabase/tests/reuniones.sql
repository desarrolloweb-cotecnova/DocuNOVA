-- =============================================================================
-- DocuNOVA — Prueba de reuniones y actas (spec 011)
-- Recorre programación → respuestas → asistencia → acta → aprobación y los
-- permisos. Usa usuarios ficticios y termina en ROLLBACK. Ejecutar en una base
-- de PRUEBAS con todas las migraciones aplicadas:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/reuniones.sql
-- =============================================================================
begin;

create function pg_temp.soy(n int) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-4000-8000-00000000000' || n, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-00000000000' || n, true)
$$;
create function pg_temp.u(n int) returns uuid language sql immutable as $$
  select ('00000000-0000-4000-8000-00000000000' || n)::uuid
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

-- 1: administrador · 2: líder que convoca · 3: encargado · 4: convocado (consulta)
-- 5: convocado que se excusa · 6: convocado que falta · 7: invitado · 8: ajeno
insert into auth.users (id, email)
select pg_temp.u(n), 'prueba' || n || '@cotecnova.edu.co' from generate_series(1, 8) n;
alter table public.perfiles disable trigger perfiles_proteger_before_update;
update public.perfiles set activo = true, es_responsable = (usuario_id = pg_temp.u(2)),
  rol = case right(usuario_id::text, 1) when '1' then 'administrador' when '4' then 'consulta'
    else 'colaborador' end::public.rol_usuario
  where usuario_id::text like '00000000-0000-4000-8000-%';
alter table public.perfiles enable trigger perfiles_proteger_before_update;
insert into public.unidades (id, tipo, codigo, nombre)
  values ('00000000-0000-4000-9000-000000000001', 'eje', 'PRUEBA-E', 'Eje prueba');

create function pg_temp.datos(p_horarios jsonb) returns jsonb language sql as $$
  select jsonb_build_object(
    'tipo_id', (select id from public.reunion_tipos where nombre = 'Comité'),
    'unidad_id', '00000000-0000-4000-9000-000000000001', 'asunto', 'Prueba',
    'modalidad', 'mixta', 'lugar', 'Salón', 'enlace', '', 'encargado_id', pg_temp.u(3),
    'convocados', jsonb_build_array(pg_temp.u(4), pg_temp.u(5), pg_temp.u(6)),
    'invitados', jsonb_build_array(jsonb_build_object('usuario_id', pg_temp.u(7)),
                                   jsonb_build_object('nombre', 'Externa', 'email', 'Ana@Ejemplo.com')),
    'orden_dia', '["Informe", " "]'::jsonb, 'horarios', p_horarios)
$$;
create temp table t (id uuid, otra uuid, v int, h text);
grant all on t to authenticated;
insert into t default values;

set local role authenticated;

-- CA-1: quién convoca
select pg_temp.soy(8);
select pg_temp.falla($$select public.guardar_reunion(null, pg_temp.datos('[{"inicio":"2030-01-10T10:00-05","fin":"2030-01-10T11:00-05"}]'))$$, 'Solo los líderes');
select pg_temp.falla($$insert into public.reunion_consecutivos values (null, null, 1, 1)$$, 'permission denied');
select pg_temp.falla($$select public.reunion_anotar(null, 'x')$$, 'permission denied');
select pg_temp.soy(2);
select pg_temp.falla($$select public.guardar_reunion(null, pg_temp.datos('[]'))$$, 'fechas');
select pg_temp.falla($$select public.guardar_reunion(null, pg_temp.datos('[{"inicio":"2030-01-10T10:00-05","fin":"2030-01-10T09:00-05"}]'))$$, 'reuniones_horario');
select pg_temp.falla($$select public.guardar_reunion(null, pg_temp.datos('[{"inicio":"2030-01-10T10:00-05","fin":"2030-01-10T11:00-05"}]') || jsonb_build_object('encargado_id', pg_temp.u(4)))$$, 'encargado');
update t set id = (public.guardar_reunion(null, pg_temp.datos(jsonb_build_array(
  jsonb_build_object('inicio', now() + interval '2 hours', 'fin', now() + interval '3 hours')))))[1];
select pg_temp.afirma((select count(*) from public.reunion_participantes where reunion_id = (select id from t)) = 7, 'siete participantes');
select pg_temp.afirma((select count(*) from public.reunion_participantes where reunion_id = (select id from t) and clase = 'convocado') = 5, 'convocante y encargado convocados');
select pg_temp.afirma((select orden_dia from public.reunion_actas where reunion_id = (select id from t)) = array['Informe'], 'orden del día limpio');

-- CA-2: serie y cancelación de las siguientes, sin tocar las anteriores
update t set otra = (public.guardar_reunion(null, pg_temp.datos('[{"inicio":"2030-01-10T10:00-05","fin":"2030-01-10T11:00-05"},{"inicio":"2030-02-10T10:00-05","fin":"2030-02-10T11:00-05"},{"inicio":"2030-03-10T10:00-05","fin":"2030-03-10T11:00-05"}]')))[2];
select pg_temp.falla($$select public.cancelar_reunion((select otra from t), ' ', true)$$, 'motivo');
select pg_temp.afirma(cardinality(public.cancelar_reunion((select otra from t), 'Agenda', true)) = 2, 'cancela esta y la siguiente');
select pg_temp.afirma((select count(*) from public.reuniones where repeticion_id is not null and estado = 'programada') = 1, 'la primera sigue');

-- CA-3: el ajeno ve la programación, no el detalle
select pg_temp.soy(8);
select pg_temp.afirma((select count(*) from public.reuniones where id = (select id from t)) = 1, 'agenda visible');
select pg_temp.afirma((select count(*) from public.reunion_actas) + (select count(*) from public.reunion_participantes) = 0, 'detalle oculto');
select pg_temp.falla($$select public.responder_reunion((select id from t), true, '')$$, 'participantes');
select pg_temp.falla($$select public.cancelar_reunion((select id from t), 'x', false)$$, 'Solo quien convoca');

-- CA-5: respuestas y privacidad de la excusa
select pg_temp.soy(5);
select pg_temp.falla($$select public.responder_reunion((select id from t), false, ' ')$$, 'motivo');
select public.responder_reunion((select id from t), false, 'Cita médica');
select pg_temp.soy(4);
select public.responder_reunion((select id from t), true, '');
select pg_temp.afirma((select count(*) from public.reunion_excusas) = 0, 'otro convocado no ve el motivo');
select pg_temp.falla($$select public.registrar_asistencia((select id from t), '{}')$$, 'Solo quien convoca');
select pg_temp.soy(7);
select public.responder_reunion((select id from t), false, '');
select pg_temp.soy(3);
select pg_temp.afirma((select motivo from public.reunion_excusas) = 'Cita médica', 'el encargado sí lo ve');

-- CA-4: resultado de Calendar
select public.anotar_calendar_reunion((select id from t), null, 'https://malo.com/x', '{}');
select pg_temp.afirma((select enlace_virtual is null from public.reunion_actas where reunion_id = (select id from t)), 'solo enlaces de Meet');
select public.anotar_calendar_reunion((select id from t), null, 'https://meet.google.com/abc-defg-hij', array['prueba6@cotecnova.edu.co', 'prueba5@cotecnova.edu.co']);
select pg_temp.afirma((select string_agg(respuesta::text, ',' order by email) from public.reunion_participantes
  where reunion_id = (select id from t) and email in ('prueba5@cotecnova.edu.co', 'prueba6@cotecnova.edu.co')) = 'excusa,confirmada', 'aceptó en Calendar sin pisar la excusa');

-- CA-6: aviso automático una sola vez
select public.avisar_reuniones();
select public.avisar_reuniones();
reset role;
select pg_temp.afirma((select count(*) from public.notificaciones where tipo = 'reunion_recordatorio' and entidad_id = (select id from t)) = 4, 'recordatorio a 2, 3, 4 y 6');
set local role authenticated;
select pg_temp.soy(3);
select pg_temp.afirma(public.recordar_reunion((select id from t)) = 3, 'recordatorio a mano');

-- Cambiar la fecha reinicia las respuestas
select pg_temp.soy(2);
select public.guardar_reunion((select id from t), pg_temp.datos(jsonb_build_array(
  jsonb_build_object('inicio', now() - interval '1 hour', 'fin', now()))) || '{"enlace":"https://meet.google.com/abc-defg-hij"}');
select pg_temp.afirma((select count(*) from public.reunion_participantes where reunion_id = (select id from t) and respuesta <> 'pendiente') = 0, 'respuestas reiniciadas');
select pg_temp.afirma((select enlace_de_meet from public.reunion_actas where reunion_id = (select id from t)), 'conserva el Meet');
select pg_temp.soy(5);
select public.responder_reunion((select id from t), false, 'Cita médica');

-- CA-7: asistencia y acta. Asisten 2, 3, 4 y el externo
select pg_temp.soy(3);
select pg_temp.falla($$select public.guardar_acta((select id from t), 0, '{}')$$, 'estado');
select pg_temp.falla($$select public.registrar_asistencia((select id from t), '{}')$$, 'al menos un convocado');
select public.registrar_asistencia((select id from t), array(select id from public.reunion_participantes
  where reunion_id = (select id from t) and (usuario_id in (pg_temp.u(2), pg_temp.u(3), pg_temp.u(4)) or usuario_id is null)));
select pg_temp.falla($$select public.enviar_acta((select id from t))$$, 'Guarda el acta');
select pg_temp.falla($$select public.guardar_acta((select id from t), 0, '{"puntos":[],"anexos":[{"titulo":"A","url":"https://www.dropbox.com/x"}]}')$$, 'Google Drive');
update t set v = public.guardar_acta(id, 0, '{"puntos":[],"anexos":[{"titulo":"A","url":"https://drive.google.com/file/d/1/view"}]}');
select pg_temp.afirma((select count(*) from public.buscar_actas('no existe')) = 0, 'sin coincidencias');
select pg_temp.falla($$select public.guardar_acta((select id from t), 0, '{"puntos":[],"anexos":[]}')$$, 'Otra persona');

-- CA-9 / CA-10 / CA-11
update t set h = public.enviar_acta(id);
select pg_temp.afirma((select consecutivo from public.reuniones where id = (select id from t)) = 1, 'consecutivo 1');
select pg_temp.falla($$select public.guardar_acta((select id from t), 1, '{"puntos":[],"anexos":[]}')$$, 'estado');
select pg_temp.soy(6);
select pg_temp.falla($$select public.aprobar_acta((select id from t), (select h from t))$$, 'Solo aprueban');
select pg_temp.soy(7);
select pg_temp.falla($$select public.aprobar_acta((select id from t), (select h from t))$$, 'Solo aprueban');
select public.observar_acta((select id from t), 'Falta un dato');
select pg_temp.soy(4);
select pg_temp.falla($$select public.aprobar_acta((select id from t), 'otra')$$, 'cambió');
select pg_temp.afirma(not public.aprobar_acta((select id from t), (select h from t)), 'faltan otros');
select pg_temp.falla($$select public.aprobar_acta((select id from t), (select h from t))$$, 'Ya aprobaste');
select pg_temp.falla($$select public.retomar_acta((select id from t))$$, 'Solo quien convoca');

select pg_temp.soy(3);
select pg_temp.falla($$select public.resolver_observacion((select id from public.reunion_observaciones), false, '')$$, 'Explica');
select public.resolver_observacion((select id from public.reunion_observaciones), true, '');
select public.retomar_acta((select id from t));
select public.guardar_acta((select id from t), 1, '{"puntos":[{"titulo":"Informe","contenido":{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Revisión del año"}]}]}}],"anexos":[]}');
select pg_temp.afirma(public.enviar_acta((select id from t)) <> (select h from t), 'la huella cambia');
select pg_temp.afirma((select consecutivo from public.reuniones where id = (select id from t)) = 1, 'conserva el consecutivo');
select pg_temp.afirma(public.recordar_reunion((select id from t)) = 3, 'faltan 2, 4 y 5');
update t set h = (select sha256 from public.reunion_actas where reunion_id = id);
select pg_temp.falla($$select public.aprobar_acta((select id from t), null)$$, 'cambió');
select public.aprobar_acta(id, h) from t;
select pg_temp.soy(2); select public.aprobar_acta(id, h) from t;
select pg_temp.soy(4); select public.aprobar_acta(id, h) from t;
select pg_temp.soy(5);
select pg_temp.afirma(public.aprobar_acta((select id from t), (select h from t)), 'la última la deja en firme');
select pg_temp.soy(1);
select pg_temp.falla($$select public.retomar_acta((select id from t))$$, 'estado');
select pg_temp.afirma((select count(*) from public.reunion_aprobaciones) = 5, 'las anteriores quedan');

-- CA-13
select pg_temp.soy(5);
select pg_temp.afirma((select count(*) from public.buscar_actas('PRUEBA')) >= 1, 'busca por asunto');
select pg_temp.afirma((select count(*) from public.buscar_actas('revision del')) = 1, 'busca en el contenido sin tildes');
select pg_temp.afirma((select count(*) from public.buscar_actas('paragraph')) = 0, 'no busca en el marcado');
select pg_temp.soy(8);
select pg_temp.afirma((select count(*) from public.buscar_actas('prueba')) = 0, 'el ajeno no encuentra nada');

-- CA-12
reset role;
select pg_temp.falla($$delete from public.reunion_aprobaciones$$, 'append-only');
select pg_temp.falla($$update public.reunion_bitacora set accion = 'x'$$, 'append-only');

-- Imágenes: solo quien redacta sube, y solo con el acta abierta
set local role authenticated;
select pg_temp.soy(3);
select pg_temp.falla($$insert into storage.objects (bucket_id, name) select 'reuniones', id || '/' || gen_random_uuid() || '.png' from t$$, 'row-level security');
select pg_temp.falla($$insert into storage.objects (bucket_id, name) values ('reuniones', 'x.png')$$, 'row-level security');

reset role;
rollback;
\echo 'Reuniones: todas las comprobaciones pasaron.'

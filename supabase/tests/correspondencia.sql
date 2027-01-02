-- =============================================================================
-- DocuNOVA — Prueba del flujo de correspondencia (specs 008, 010, 011 y 012)
-- Recorre radicación → reparto → respuesta → aprobación → salida y los permisos.
-- Usa usuarios ficticios y termina en ROLLBACK: no deja datos. Ejecutar en una
-- base de PRUEBAS con todas las migraciones aplicadas:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/correspondencia.sql
-- =============================================================================
begin;

create function pg_temp.soy(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true),
         set_config('request.jwt.claim.sub', p::text, true)
$$;
-- Exige que p_sql falle con un mensaje que contenga p_msg.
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

-- Entrada sin etiqueta recibida por la oficina PRUEBA-2, para la oficina PRUEBA-O.
create function pg_temp.entrada(p jsonb) returns jsonb language sql as $$
  select public.radicar_correspondencia('{"sentido":"entrada","tipo":"carta","medio":"ventanilla","remitente":"A","asunto":"C",
    "recibe_oficina_id":"00000000-0000-4000-9000-000000000003","destino_oficina_id":"00000000-0000-4000-9000-000000000002"}'::jsonb || p)
$$;

-- 1: administrador · 2: ventanilla · 3: responsable · 4 y 5: aprobadores
-- 6: ajeno · 7: consulta de la oficina
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-00000000000' || n)::uuid, 'prueba' || n || '@cotecnova.edu.co'
from generate_series(1, 7) n;
alter table public.perfiles disable trigger perfiles_proteger_before_update;
update public.perfiles set activo = true, rol = case right(usuario_id::text, 1)
    when '1' then 'administrador' when '7' then 'consulta' when '4' then 'gestor' when '5' then 'gestor'
    else 'colaborador' end::public.rol_usuario
  where usuario_id::text like '00000000-0000-4000-8000-%';
alter table public.perfiles enable trigger perfiles_proteger_before_update;
insert into public.unidades (id, tipo, codigo, nombre)
  values ('00000000-0000-4000-9000-000000000001', 'eje', 'PRUEBA-E', 'Eje prueba');
insert into public.oficinas (id, unidad_id, codigo, nombre)
  values ('00000000-0000-4000-9000-000000000002', '00000000-0000-4000-9000-000000000001', 'PRUEBA-O', 'Oficina prueba');
insert into public.responsables_oficina (oficina_id, usuario_id)
  values ('00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000007');
insert into public.oficinas (id, unidad_id, codigo, nombre)
  values ('00000000-0000-4000-9000-000000000003', '00000000-0000-4000-9000-000000000001', 'PRUEBA-2', 'Oficina que envía');
insert into public.responsables_oficina (oficina_id, usuario_id)
  values ('00000000-0000-4000-9000-000000000003', '00000000-0000-4000-8000-000000000006');
insert into public.correspondencia_ventanilla values ('00000000-0000-4000-8000-000000000002');

-- Festivos y días hábiles
select pg_temp.afirma((select array_agg(fecha order by fecha) from public.festivos_colombia(2026)) =
  array['2026-01-01','2026-01-12','2026-03-23','2026-04-02','2026-04-03','2026-05-01','2026-05-18',
        '2026-06-08','2026-06-15','2026-06-29','2026-07-20','2026-08-07','2026-08-17','2026-10-12',
        '2026-11-02','2026-11-16','2026-12-08','2026-12-25']::date[], 'festivos 2026');
select pg_temp.afirma(public.sumar_dias_habiles('2026-04-01', 1) = '2026-04-06', 'salta Semana Santa');
select pg_temp.afirma(public.sumar_dias_habiles('2026-12-24', 15) = '2027-01-19', '15 hábiles desde el 24-dic');

set local role authenticated;

-- Radicación (CA-1, CA-2)
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select pg_temp.entrada('{}')$$, 'número de la etiqueta');
select pg_temp.falla($$select pg_temp.entrada('{"sentido":"interna"}')$$, 'correo electrónico');
select pg_temp.falla($$select pg_temp.entrada('{"destino_oficina_id":""}')$$, 'dependencia destinataria');
select pg_temp.falla($$select pg_temp.entrada('{"recepcion_fecha":"2100-01-01"}')$$, 'futura');
select pg_temp.falla($$insert into public.correspondencia (sentido) values ('entrada')$$, 'permission denied');
select pg_temp.falla($$select public.correspondencia_siguiente_radicado('entrada', null)$$, 'permission denied');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.falla($$select pg_temp.entrada('{"tipo":"pqrsf"}')$$, 'plazo');
create temp table t as
select (pg_temp.entrada(jsonb_build_object('tipo', 'pqrsf',
  'medio', 'ventanilla', 'remitente', 'Ana', 'destinatario', 'Rectoría', 'asunto', 'Petición', 'folios', '2',
  'plazo_id', (select id from public.correspondencia_plazos where dias_habiles = 15)))) as e,
  null::uuid as s;
select pg_temp.afirma((select e ->> 'radicado' from t) ~ '^E-PRUEBA2D-\d{4}-0001-[2-9A-HJ-NP-Z]{4}$', 'formato del radicado');
select pg_temp.afirma(
  split_part(pg_temp.entrada('{}') ->> 'radicado', '-', 4) = '0002', 'consecutivo');
select pg_temp.afirma((select vence_en from public.correspondencia, t where id = (e ->> 'id')::uuid)
  = public.sumar_dias_habiles(public.hoy_colombia(), 15), 'vencimiento');

-- Participantes y corrección con traza (spec 010)
create temp table k as select (pg_temp.entrada(jsonb_build_object(
  'medio', 'ventanilla', 'remitente', 'Anna', 'remitente_tipo', 'estudiante', 'remitente_documento', ' 123 ',
  'destinatario', 'Rectoría', 'asunto', 'Reingreso', 'formato', 'fisico', 'referencia', '1100-1',
  'destino_oficina_id', '00000000-0000-4000-9000-000000000002')) ->> 'id')::uuid as id;
select pg_temp.afirma((select remitente_tipo = 'estudiante' and remitente_documento = '123' and formato = 'fisico'
  and referencia = '1100-1' from public.correspondencia join k using (id)), 'guarda los campos nuevos');
select pg_temp.soy('00000000-0000-4000-8000-000000000007');
select pg_temp.afirma((select count(*) from public.correspondencia) = 0, 'la dependencia destinataria no da acceso');
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.corregir_correspondencia(id, '{}', 'x') from k$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.repartir_correspondencia(id, null, null, null) from k$$, 'permiso');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
create temp table d as select '{"remitente":"Ana","remitente_tipo":"estudiante","remitente_documento":"123","destinatario":"Rectoría","asunto":"Reingreso","medio":"ventanilla","formato":"fisico","referencia":"1100-1","folios":"1"}'::jsonb
  || '{"destino_oficina_id":"00000000-0000-4000-9000-000000000002"}' as p;
select pg_temp.falla($$select public.corregir_correspondencia(id, p, ' ') from k, d$$, 'motivo');
select pg_temp.falla($$select public.corregir_correspondencia(id, p || '{"remitente":""}', 'x') from k, d$$, 'check');
create temp table antes as select radicado, radicado_en from public.correspondencia join k using (id);
select public.corregir_correspondencia(id, p, 'Mal digitado') from k, d;
select pg_temp.falla($$select public.corregir_correspondencia(id, p, 'x') from k, d$$, 'No hay cambios');
select pg_temp.afirma((select detalle from public.correspondencia_bitacora b join k on b.correspondencia_id = k.id
  where accion = 'corregida') = 'Remitente: «Anna» → «Ana». Motivo: Mal digitado', 'traza de la corrección');
select pg_temp.afirma((select (c.radicado, c.radicado_en) = (a.radicado, a.radicado_en)
  from public.correspondencia c join k using (id), antes a), 'el radicado no cambia');
select public.anular_correspondencia(id, 'Fin de la prueba') from k;
select pg_temp.falla($$select public.corregir_correspondencia(id, p, 'x') from k, d$$, 'ya no se puede corregir');

-- Soporte: una sola vez
select public.adjuntar_soporte_correspondencia((e ->> 'id')::uuid, 'prueba-f1', null, 'E.pdf', repeat('a', 64)) from t;
select pg_temp.falla($$select public.adjuntar_soporte_correspondencia((e ->> 'id')::uuid, 'prueba-f2', null, 'E.pdf', repeat('b', 64)) from t$$, 'no se puede reemplazar');

-- Reparto (CA-4) y visibilidad (CA-9)
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.afirma((select count(*) from public.correspondencia) = 0, 'sin reparto no se ve');
select pg_temp.falla($$select public.guardar_proyecto_correspondencia(null, jsonb_build_object('respuesta_a', e ->> 'id')) from t$$, 'permiso');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select public.repartir_correspondencia((e ->> 'id')::uuid, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000006', null) from t;
select pg_temp.falla($$select public.repartir_correspondencia((e ->> 'id')::uuid, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', ' ') from t$$, 'motivo');
select public.repartir_correspondencia((e ->> 'id')::uuid, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', 'Competencia') from t;
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
select pg_temp.afirma((select count(*) from public.correspondencia) = 0, 'el ajeno no ve');
select pg_temp.falla($$select public.cerrar_correspondencia((e ->> 'id')::uuid, 'x') from t$$, 'permiso');
select pg_temp.soy('00000000-0000-4000-8000-000000000007');
select pg_temp.afirma((select count(*) from public.correspondencia) = 1, 'consulta ve lo de su oficina');
select pg_temp.falla($$select public.cerrar_correspondencia((e ->> 'id')::uuid, 'x') from t$$, 'permiso');

-- Respuesta (CA-6)
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
update t set s = public.guardar_proyecto_correspondencia(null, jsonb_build_object('respuesta_a', e ->> 'id', 'tipo', 'carta', 'destinatario', 'Ana', 'asunto', 'Respuesta',
  'destinatario_tipo', 'particular', 'formato', 'digital', 'referencia', 'R-1'));
select pg_temp.afirma((select remitente_tipo = 'administrativo' and destinatario_tipo = 'particular' and formato = 'digital'
  and referencia = 'R-1' from public.correspondencia, t where id = s), 'campos nuevos en el proyecto');
select pg_temp.falla($$select public.guardar_proyecto_correspondencia(null, jsonb_build_object('respuesta_a', e ->> 'id', 'tipo', 'carta', 'destinatario', 'Ana', 'asunto', 'Otra')) from t$$, 'ya tiene una respuesta');
-- El número se obtiene al registrar (etapa 5) y ya no cambia.
create temp table num as select radicado as r from public.correspondencia, t where id = s;
select pg_temp.afirma((select r from num) ~ '^S-PRUEBAO-\d{4}-0001$', 'la salida nace radicada');
select pg_temp.falla($$select public.cerrar_correspondencia((e ->> 'id')::uuid, 'x') from t$$, 'respuesta en curso');
select pg_temp.falla($$select public.enviar_correspondencia_aprobacion(s, array['00000000-0000-4000-8000-000000000006']::uuid[]) from t$$, 'rol de gestor');
select pg_temp.falla($$select public.enviar_correspondencia_aprobacion(s, array['00000000-0000-4000-8000-000000000003']::uuid[]) from t$$, 'no puede aprobarla');
select public.enviar_correspondencia_aprobacion(s, array['00000000-0000-4000-8000-000000000004', '00000000-0000-4000-8000-000000000005']::uuid[]) from t;
select pg_temp.falla($$select public.adjuntar_soporte_correspondencia(s, 'prueba-f4', null, 'P.pdf', repeat('d', 64)) from t$$, 'no puede cambiar');
select pg_temp.soy('00000000-0000-4000-8000-000000000005');
select pg_temp.falla($$select public.decidir_correspondencia(s, true, null, null) from t$$, 'turno');
select pg_temp.soy('00000000-0000-4000-8000-000000000004');
select pg_temp.afirma((select count(*) from public.correspondencia) = 2, 'el aprobador ve respuesta y origen');
select pg_temp.falla($$select public.cerrar_correspondencia((e ->> 'id')::uuid, 'x') from t$$, 'permiso');
select pg_temp.falla($$select public.decidir_correspondencia(s, false, '', null) from t$$, 'motivo');
select public.decidir_correspondencia(s, false, 'Corregir', null) from t;
select pg_temp.falla($$select public.radicar_salida_correspondencia(s, 'mensajeria') from t$$, 'permiso');
-- Segunda ronda, completa
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.radicar_salida_correspondencia(s, 'mensajeria') from t$$, 'estado actual');
select public.enviar_correspondencia_aprobacion(s, array['00000000-0000-4000-8000-000000000004', '00000000-0000-4000-8000-000000000005']::uuid[]) from t;
select pg_temp.soy('00000000-0000-4000-8000-000000000004');
select pg_temp.afirma((select public.decidir_correspondencia(s, true, null, '10.0.0.1') ->> 'siguiente' from t) = '00000000-0000-4000-8000-000000000005', 'pasa al siguiente');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.falla($$select public.radicar_salida_correspondencia(s, 'mensajeria') from t$$, 'estado actual');
select pg_temp.soy('00000000-0000-4000-8000-000000000005');
select pg_temp.afirma((select public.decidir_correspondencia(s, true, null, null) ->> 'estado' from t) = 'aprobada', 'aprobada');
select pg_temp.falla($$select public.radicar_salida_correspondencia(s, 'mensajeria') from t$$, 'permiso');

-- Envío y cierre (CA-7): lo registra la oficina
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.afirma((select estado from public.correspondencia, t where id = (e ->> 'id')::uuid) = 'en_tramite', 'la entrada sigue abierta hasta el envío');
select pg_temp.falla($$select public.radicar_salida_correspondencia(s, null) from t$$, 'medio');
select pg_temp.afirma((select public.radicar_salida_correspondencia(s, 'mensajeria') = r from t, num), 'el radicado no cambia al enviar');
select pg_temp.afirma((select estado = 'enviada' and cerrado_en is not null from public.correspondencia, t where id = s), 'enviada con fecha');
select pg_temp.afirma((select estado from public.correspondencia, t where id = (e ->> 'id')::uuid) = 'cerrada', 'la entrada se cierra');
select pg_temp.afirma((select count(*) from public.correspondencia_bitacora, t where correspondencia_id = s and accion = 'visto_bueno') = 2
  and (select count(*) from public.correspondencia_firmas) = 0, 'dos aprobaciones registradas, sin firma electrónica');
select pg_temp.falla($$select public.anular_correspondencia(s, 'x') from t$$, 'ya no se puede anular');
select pg_temp.falla($$delete from public.correspondencia_bitacora$$, 'permission denied');

-- Salida sin aprobación (spec 010, etapa 5)
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.guardar_proyecto_correspondencia(null, '{"oficina_id":"00000000-0000-4000-9000-000000000003","tipo":"carta","destinatario":"X","asunto":"Y"}')$$, 'eres responsable');
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
create temp table v as select public.guardar_proyecto_correspondencia(null, '{"oficina_id":"00000000-0000-4000-9000-000000000003","tipo":"carta","destinatario":"X","asunto":"Y","requiere_recibido":"on"}') as a,
  public.guardar_proyecto_correspondencia(null, '{"oficina_id":"00000000-0000-4000-9000-000000000003","tipo":"carta","destinatario":"X","asunto":"Z"}') as b;
select pg_temp.afirma((select count(distinct radicado) = 2 from public.correspondencia, v where id in (a, b)), 'números distintos');
select public.guardar_proyecto_correspondencia(a, '{"tipo":"carta","destinatario":"X","asunto":"Y2","requiere_recibido":"on"}') from v;
select pg_temp.afirma((select detalle from public.correspondencia_bitacora, v where correspondencia_id = a and accion = 'modificada')
  = 'Asunto: «Y» → «Y2»', 'traza al corregir una salida');
select pg_temp.falla($$select public.guardar_proyecto_correspondencia(a, '{"tipo":"carta","destinatario":"X","asunto":"Y2","requiere_recibido":"on"}') from v$$, 'No hay cambios');
create temp table antes2 as select radicado from public.correspondencia, v where id = a;
select public.anular_correspondencia(b, 'No se envió') from v;
select pg_temp.afirma((select radicado is not null from public.correspondencia, v where id = b), 'la anulada conserva su número');
select public.adjuntar_soporte_correspondencia(a, 'sal-f1', null, 'S.pdf', repeat('5', 64)) from v;
select public.adjuntar_soporte_correspondencia(a, 'sal-f2', null, 'S.pdf', repeat('6', 64)) from v;
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.falla($$select public.crear_planilla_correspondencia(array[a]) from v$$, 'ya no está pendiente');
select pg_temp.falla($$select public.marcar_recibido_correspondencia(a, false) from v$$, 'no se ha enviado');
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.radicar_salida_correspondencia(a, 'mensajeria') from v$$, 'permiso');
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
select public.radicar_salida_correspondencia(a, 'mensajeria') from v;
select pg_temp.falla($$select public.radicar_salida_correspondencia(a, 'mensajeria') from v$$, 'estado actual');
select pg_temp.falla($$select public.adjuntar_soporte_correspondencia(a, 'sal-f3', null, 'S.pdf', repeat('7', 64)) from v$$, 'no puede cambiar');
-- Recibida no antes de enviarse, aunque se haya radicado días atrás (CA-30).
reset role;
update public.correspondencia set radicado_en = radicado_en - interval '5 days' where id = (select a from v);
set local role authenticated;
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
create temp table vp as select public.crear_planilla_correspondencia(array[a]) as pl from v;
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', a, 'resultado', 'entregada', 'fecha', public.hoy_colombia() - 1, 'recibido_por', 'Eva'))) from v, vp$$, 'entre su envío y hoy');
select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', a, 'resultado', 'entregada', 'fecha', public.hoy_colombia(), 'recibido_por', 'Eva'))) from v, vp;
select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', a, 'resultado', 'no_entregada'))) from v, vp;
select public.marcar_recibido_correspondencia(a, false) from v;

-- Reasignar con una respuesta en curso (CA-28)
create temp table rr as select (pg_temp.entrada('{"asunto":"Reasignar"}') ->> 'id')::uuid as e, null::uuid as s;
select public.repartir_correspondencia(e, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', null) from rr;
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
update rr set s = public.guardar_proyecto_correspondencia(null, jsonb_build_object('respuesta_a', e, 'tipo', 'carta', 'destinatario', 'A', 'asunto', 'R'));
select pg_temp.falla($$select public.repartir_correspondencia(e, '00000000-0000-4000-9000-000000000003', '00000000-0000-4000-8000-000000000006', 'x') from rr$$, 'respuesta en curso');
select public.repartir_correspondencia(e, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000005', 'Vacaciones') from rr;
select pg_temp.soy('00000000-0000-4000-8000-000000000005');
select pg_temp.afirma((select public.puede_gestionar_correspondencia(s) from rr), 'el nuevo responsable continúa la respuesta');
select public.anular_correspondencia(s, 'Fin de la prueba') from rr;
select public.repartir_correspondencia(e, '00000000-0000-4000-9000-000000000003', '00000000-0000-4000-8000-000000000006', 'Competencia') from rr;
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select public.repartir_correspondencia(e, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', 'Devuelta') from rr;
select public.cerrar_correspondencia(e, 'Fin de la prueba') from rr;
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
-- Un proyecto anterior a la 0024 recibe su número al enviarse.
reset role;
insert into public.correspondencia (sentido, es_proyecto, estado, tipo, remitente, destinatario, asunto, oficina_id, creado_por, creado_por_nombre, drive_file_id, archivo_sha256)
  values ('salida', true, 'aprobada', 'carta', 'O', 'X', 'Anterior', '00000000-0000-4000-9000-000000000003', '00000000-0000-4000-8000-000000000001', 'P', 'sal-ant', repeat('8', 64));
set local role authenticated;
select pg_temp.afirma((select public.radicar_salida_correspondencia(id, 'mensajeria') from public.correspondencia where asunto = 'Anterior') ~ '^S-', 'número al enviar un proyecto anterior');

-- Planilla de entrega y recibido (spec 010, etapa 3)
create temp table q as select
  (pg_temp.entrada('{"requiere_recibido":"on"}') ->> 'id')::uuid as a,
  (pg_temp.entrada('{"requiere_recibido":""}') ->> 'id')::uuid as b,
  null::uuid as pl;
select pg_temp.afirma((select requiere_recibido from public.correspondencia, q where id = a)
  and not (select requiere_recibido from public.correspondencia, q where id = b), 'marca de recibido al radicar');
select pg_temp.falla($$select public.crear_planilla_correspondencia(array[a, b]) from q$$, 'ya no está pendiente');
select pg_temp.falla($$select public.crear_planilla_correspondencia('{}')$$, 'al menos una');
select public.marcar_recibido_correspondencia(b, true) from q;
update q set pl = public.crear_planilla_correspondencia(array[a, b, a]);
select pg_temp.afirma((select numero from public.correspondencia_planillas, q where id = pl) ~ '^P-\d{4}-0002$', 'número de planilla');
select pg_temp.falla($$select public.crear_planilla_correspondencia(array[a]) from q$$, 'ya no está pendiente');
select pg_temp.falla($$select public.marcar_recibido_correspondencia(a, false) from q$$, 'ya está en una planilla');
select pg_temp.falla($$select public.adjuntar_planilla_correspondencia(pl, 'pl-f1', null, 'P.pdf', repeat('e', 64)) from q$$, 'todas las entregas');
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, '[]') from q$$, 'al menos una');
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', a, 'resultado', 'entregada', 'fecha', public.hoy_colombia() + 1, 'recibido_por', 'Eva'))) from q$$, 'entre su radicación y hoy');
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', a, 'resultado', 'entregada', 'fecha', public.hoy_colombia(), 'recibido_por', ' '))) from q$$, 'quién recibió');
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', (select id from k), 'resultado', 'no_entregada'))) from q$$, 'no está en esta planilla');
select public.registrar_entregas_correspondencia(pl, jsonb_build_array(
  jsonb_build_object('id', a, 'resultado', 'entregada', 'fecha', public.hoy_colombia(), 'recibido_por', ' Eva '),
  jsonb_build_object('id', b, 'resultado', 'no_entregada'))) from q;
select pg_temp.afirma((select recibido_por = 'Eva' and entregado_en = public.hoy_colombia() from public.correspondencia, q where id = a), 'entrega registrada');
select pg_temp.afirma((select planilla_id is null and requiere_recibido from public.correspondencia, q where id = b), 'lo no entregado vuelve a pendientes');
-- Solo la ventanilla actúa; quien no ve la comunicación no ve la planilla.
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.afirma((select count(*) from public.correspondencia_planillas) = 0, 'el ajeno no ve la planilla');
select pg_temp.falla($$select public.crear_planilla_correspondencia(array[b]) from q$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, '[]') from q$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.marcar_recibido_correspondencia(b, false) from q$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.adjuntar_planilla_correspondencia(pl, 'x', null, 'x', repeat('e', 64)) from q$$, 'Solo la ventanilla');
select pg_temp.falla($$update public.correspondencia_planillas set numero = 'x'$$, 'permission denied');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select public.repartir_correspondencia(a, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', null) from q;
select public.adjuntar_planilla_correspondencia(pl, 'pl-f1', null, 'P.pdf', repeat('e', 64)) from q;
select pg_temp.falla($$select public.adjuntar_planilla_correspondencia(pl, 'pl-f2', null, 'P.pdf', repeat('f', 64)) from q$$, 'no se puede reemplazar');
select pg_temp.falla($$select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', a, 'resultado', 'no_entregada'))) from q$$, 'cerrada');
select pg_temp.afirma((select count(*) from public.correspondencia_bitacora, q where correspondencia_id = a
  and accion in ('en_planilla', 'entregada', 'planilla_adjuntada')) = 3, 'traza de la entrega');
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.afirma((select count(*) from public.correspondencia_planillas) = 1, 'el responsable ve la planilla de lo suyo');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select public.anular_correspondencia(b, 'Fin de la prueba') from q;

-- Etiquetas preimpresas (spec 011): las genera un administrador y las activa
-- cualquier usuario de trabajo que tenga una.
select pg_temp.falla($$select public.generar_etiquetas_correspondencia('00000000-0000-4000-9000-000000000002', 1)$$, 'administrador');
select pg_temp.soy('00000000-0000-4000-8000-000000000001');
select pg_temp.falla($$select public.generar_etiquetas_correspondencia('00000000-0000-4000-9000-000000000002', 21)$$, 'entre 1 y 20');
create temp table lote as select public.generar_etiquetas_correspondencia('00000000-0000-4000-9000-000000000002', 1) as id;
create function pg_temp.sql_etiqueta(p_orden int, p jsonb) returns jsonb language plpgsql as $$
begin
  return pg_temp.entrada(jsonb_build_object('recibe_oficina_id', '', 'etiqueta', (select r from et where orden = p_orden)) || p);
end $$;
create temp table et as select orden, radicado as r from public.correspondencia_etiquetas join lote on lote = lote.id;
select pg_temp.afirma((select count(*) = 16 and min(split_part(r, '-', 4)) = '0001' and max(split_part(r, '-', 4)) = '0016'
  and count(distinct split_part(r, '-', 5)) > 1 from et), '16 números por hoja, con verificación aleatoria');
select public.anular_etiqueta_correspondencia(r, 'Se dañó') from et where orden = 2;
select pg_temp.falla($$select public.anular_etiqueta_correspondencia(r, 'x') from et where orden = 2$$, 'sin registrar');
-- Sin sesión: solo lo que dice la función, y solo con el número completo.
reset role; set local role anon;
select pg_temp.falla($$select count(*) from public.correspondencia_etiquetas$$, 'permission denied');
select pg_temp.falla($$select count(*) from public.correspondencia$$, 'permission denied');
reset role; grant select on et to anon, authenticated; set local role anon;
select pg_temp.afirma((select public.consultar_radicado(lower(r)) ->> 'estado' from et where orden = 1) = 'sin_registrar', 'etiqueta entregada y sin registrar');
select pg_temp.afirma((select public.consultar_radicado(r) from et where orden = 2) is null, 'la anulada no se consulta');
select pg_temp.afirma((select public.consultar_radicado(left(r, -5)) from et where orden = 1) is null, 'sin el código final no responde');
reset role; set local role authenticated;
-- 5 no es de la oficina de la etiqueta: la recibe, la ve y la reparte.
select pg_temp.soy('00000000-0000-4000-8000-000000000005');
select pg_temp.afirma((select count(*) from public.correspondencia_etiquetas) = 0, 'solo los administradores listan etiquetas');
select pg_temp.falla($$select pg_temp.sql_etiqueta(2, '{}')$$, 'anulada');
select pg_temp.falla($$select pg_temp.sql_etiqueta(1, '{"etiqueta":"E-PRUEBAO-2026-0001"}')$$, 'No existe la etiqueta');
select pg_temp.falla($$select pg_temp.sql_etiqueta(1, jsonb_build_object('recepcion_fecha', public.hoy_colombia() - 1))$$, 'anterior a la impresión');
select pg_temp.falla($$select pg_temp.sql_etiqueta(1, '{"cita_radicado":"S-NOEXISTE-2026-0001"}')$$, 'No existe una salida');
-- Se activan en orden; una anulada no lo detiene.
select pg_temp.falla($$select pg_temp.sql_etiqueta(3, '{}')$$, 'falta la E-PRUEBAO-' || extract(year from public.hoy_colombia()) || '-0001.');
create temp table ee as select (pg_temp.sql_etiqueta(1, jsonb_build_object('asunto', 'Con etiqueta', 'recepcion_nombre', 'Luz',
  'contacto_correo', 'a@b.co', 'cita_radicado', (select r from num))) ->> 'id')::uuid as id;
select pg_temp.falla($$select pg_temp.sql_etiqueta(1, '{}')$$, 'ya fue registrada');
select pg_temp.afirma((select radicado = (select r from et where orden = 1) and destinatario = 'Oficina prueba'
  and recepcion_nombre = 'Luz' and contacto_correo = 'a@b.co' and cita_radicado = (select r from num)
  from public.correspondencia join ee using (id)), 'activa la etiqueta con sus datos');
select public.corregir_correspondencia(id, (select p || '{"asunto":"Con etiqueta","contacto_correo":"c@d.co"}' from d), 'Mal digitado') from ee;
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
select pg_temp.falla($$select public.repartir_correspondencia(id, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', null) from ee$$, 'permiso');
-- Citar una salida no deja verla; quien la envió sí ve la entrada que la cita.
select pg_temp.soy('00000000-0000-4000-8000-000000000005');
create temp table ea as select (pg_temp.sql_etiqueta(3, jsonb_build_object('cita_radicado', (select radicado from antes2))) ->> 'id')::uuid as id;
select pg_temp.afirma((select count(*) from public.correspondencia join antes2 using (radicado)) = 0, 'citar no da acceso a la salida');
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
select pg_temp.afirma((select count(*) from public.correspondencia join ea using (id)) = 1, 'quien envió la salida ve lo que la cita');
select pg_temp.soy('00000000-0000-4000-8000-000000000005');
select public.repartir_correspondencia(id, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', null) from ee;
select pg_temp.falla($$select public.repartir_correspondencia(id, '00000000-0000-4000-9000-000000000003', '00000000-0000-4000-8000-000000000006', 'x') from ee$$, 'permiso');
select pg_temp.afirma((select count(*) from public.correspondencia join ee using (id)) = 1, 'quien la radicó la sigue viendo');
reset role; grant select on ee to anon; set local role anon;
select pg_temp.afirma((select public.consultar_radicado(r) from et where orden = 1) @> '{"estado":"en_tramite","dependencia":"Oficina prueba"}', 'consulta pública de una en trámite');
select pg_temp.afirma((select array_agg(k order by k) from et, jsonb_object_keys(public.consultar_radicado(r)) k where orden = 1)
  = array['asignada','dependencia','estado','finalizada','radicado','recibida','registrada'], 'no expone nombres ni asunto');
reset role; set local role authenticated;
-- El plazo cuenta desde que se recibió, no desde que se registró.
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
create temp table pz as select (pg_temp.entrada(jsonb_build_object('recepcion_fecha', public.hoy_colombia() - 10,
  'plazo_id', (select id from public.correspondencia_plazos where dias_habiles = 15))) ->> 'id')::uuid as id;
select pg_temp.afirma((select vence_en = public.sumar_dias_habiles(public.hoy_colombia() - 10, 15) from public.correspondencia join pz using (id)), 'vence según la fecha de recibido');
select public.corregir_correspondencia(id, (select p || jsonb_build_object('recepcion_fecha', public.hoy_colombia() - 5) from d), 'x') from pz;
select pg_temp.afirma((select vence_en = public.sumar_dias_habiles(public.hoy_colombia() - 5, 15) from public.correspondencia join pz using (id)), 'corregir la fecha recalcula el plazo');
select public.anular_correspondencia(id, 'Fin de la prueba') from pz;

reset role;
-- CA-8: ni el dueño de la base puede alterar la bitácora.
select pg_temp.falla($$delete from public.correspondencia_bitacora$$, 'append-only');

-- Alertas (CA-5): un solo aviso al vencer
update public.correspondencia set vence_en = public.hoy_colombia() - 1
  where estado = 'radicada' and creado_por = '00000000-0000-4000-8000-000000000002';
do $$ begin
  perform public.avisar_vencimientos_correspondencia();
  perform public.avisar_vencimientos_correspondencia();
end $$;
select pg_temp.afirma((select count(*) from public.notificaciones
  where destinatario = '00000000-0000-4000-8000-000000000002' and entidad_tipo = 'correspondencia') = 1, 'aviso único');

-- Ventanilla virtual (spec 012): solo la usa el servidor.
create temp table vd as select '{"remitente":"Eva","remitente_documento":"99","contacto_correo":"Eva@x.co","asunto":"Queja","tipo":"pqrsf","autoriza":"si"}'::jsonb as p;
reset role;
create temp table va as select jsonb_build_array(jsonb_build_object('nombre', 'a.pdf', 'tipo', 'application/pdf',
  'tamano', 10, 'drive_file_id', 'virtual-1', 'sha256', repeat('c', 64))) as a;
grant select on vd, va to anon, authenticated, service_role;
set local role authenticated;
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p, a, 'o') from vd, va$$, 'permission denied');
select pg_temp.falla($$select count(*) from public.ventanilla_solicitudes$$, 'permission denied');
reset role; set local role anon;
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p, a, 'o') from vd, va$$, 'permission denied');
select pg_temp.falla($$select public.radicar_ventanilla_virtual(gen_random_uuid(), '[]')$$, 'permission denied');
select pg_temp.falla($$select count(*) from public.correspondencia_adjuntos$$, 'permission denied');
reset role; set local role service_role;
select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{"role":"service_role"}', true);
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p || '{"autoriza":""}', a, 'o') from vd, va$$, 'autorizar');
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p || '{"remitente_documento":" "}', a, 'o') from vd, va$$, 'documento');
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p || '{"contacto_correo":"x"}', a, 'o') from vd, va$$, 'correo');
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p, '[]', 'o') from vd$$, 'entre 1 y 5');
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p || '{"cita_radicado":"S-NO-2026-0001"}', a, 'o') from vd, va$$, 'No existe una salida');
create temp table vs as select public.iniciar_ventanilla_virtual(p, a, 'o') as id from vd, va;
select pg_temp.falla($$select public.radicar_ventanilla_virtual(id, '[]') from vs$$, 'Faltan archivos');
create temp table vr as select public.radicar_ventanilla_virtual(id, a) as r from vs, va;
select pg_temp.afirma((select r ->> 'radicado' ~ '^E-WEB-\d{4}-0001-[2-9A-HJ-NP-Z]{4}$' and (r ->> 'nueva')::boolean from vr), 'serie propia');
select pg_temp.afirma((select public.radicar_ventanilla_virtual(id, a) = r || '{"nueva":false}' from vs, va, vr), 'repetirla no radica dos veces');
select pg_temp.falla($$select public.radicar_ventanilla_virtual(gen_random_uuid(), a) from va$$, 'venció');
do $$ begin for i in 1 .. 9 loop perform public.iniciar_ventanilla_virtual(p || jsonb_build_object('contacto_correo', i || '@x.co'), a, 'o') from vd, va; end loop; end $$;
select pg_temp.falla($$select public.iniciar_ventanilla_virtual(p || '{"contacto_correo":"z@x.co"}', a, 'o') from vd, va$$, 'demasiadas');
select public.iniciar_ventanilla_virtual(p || '{"contacto_correo":"z@x.co"}', a, 'otro') from vd, va;
update public.ventanilla_solicitudes set creado_en = now() - interval '2 days', carpeta_id = 'c-' || origen;
select pg_temp.afirma((select count(*) from public.limpiar_ventanilla_virtual()) = 10, 'solo las carpetas sin terminar');
select pg_temp.afirma((select count(*) from public.ventanilla_solicitudes) = 0, 'no quedan datos temporales');
reset role; grant select on vr to anon, authenticated; set local role anon;
select pg_temp.afirma((select public.consultar_radicado(r ->> 'radicado') ->> 'estado' from vr) = 'radicada', 'se consulta sin sesión');
reset role; set local role authenticated;
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.afirma((select count(*) from public.correspondencia_adjuntos) = 0, 'sin reparto no ve los adjuntos');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.afirma((select c.estado = 'radicada' and c.creado_por is null and c.contacto_correo = 'eva@x.co'
  and c.vence_en = public.sumar_dias_habiles(public.hoy_colombia(), 15)
  from public.correspondencia c, vr where c.id = (r ->> 'id')::uuid), 'llega a la ventanilla con su plazo');
select public.repartir_correspondencia((r ->> 'id')::uuid, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', null) from vr;
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.afirma((select count(*) from public.correspondencia_adjuntos) = 1, 'el responsable ve los adjuntos');
select pg_temp.falla($$delete from public.correspondencia_adjuntos$$, 'permission denied');

rollback;

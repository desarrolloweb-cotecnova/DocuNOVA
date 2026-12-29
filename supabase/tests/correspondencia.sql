-- =============================================================================
-- DocuNOVA — Prueba del flujo de correspondencia (specs 008 y 010)
-- Recorre radicación → reparto → respuesta → firma → salida y los permisos.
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

-- 1: administrador · 2: ventanilla · 3: responsable · 4 y 5: aprobadores
-- 6: ajeno · 7: consulta de la oficina
insert into auth.users (id, email)
select ('00000000-0000-4000-8000-00000000000' || n)::uuid, 'prueba' || n || '@cotecnova.edu.co'
from generate_series(1, 7) n;
alter table public.perfiles disable trigger perfiles_proteger_before_update;
update public.perfiles set activo = true, rol = case right(usuario_id::text, 1)
    when '1' then 'administrador' when '7' then 'consulta' when '4' then 'gestor'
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
select pg_temp.falla($$select public.radicar_correspondencia('{"sentido":"entrada"}')$$, 'Solo la ventanilla');
select pg_temp.falla($$insert into public.correspondencia (sentido) values ('entrada')$$, 'permission denied');
select pg_temp.falla($$select public.correspondencia_siguiente_radicado('entrada')$$, 'permission denied');
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select pg_temp.falla($$select public.radicar_correspondencia('{"sentido":"entrada","tipo":"pqrsf","medio":"ventanilla","remitente":"A","destinatario":"B","asunto":"C"}')$$, 'plazo');
create temp table t as
select (public.radicar_correspondencia(jsonb_build_object('sentido', 'entrada', 'tipo', 'pqrsf',
  'medio', 'ventanilla', 'remitente', 'Ana', 'destinatario', 'Rectoría', 'asunto', 'Petición', 'folios', '2',
  'plazo_id', (select id from public.correspondencia_plazos where dias_habiles = 15)))) as e,
  null::uuid as s;
select pg_temp.afirma((select e ->> 'radicado' from t) ~ '^E-\d{4}-\d{6}$', 'formato del radicado');
select pg_temp.afirma(
  (select substr(public.radicar_correspondencia('{"sentido":"entrada","tipo":"carta","medio":"mensajeria","remitente":"A","destinatario":"B","asunto":"C"}') ->> 'radicado', 8)::int)
  = (select substr(e ->> 'radicado', 8)::int + 1 from t), 'consecutivo');
select pg_temp.afirma((select vence_en from public.correspondencia, t where id = (e ->> 'id')::uuid)
  = public.sumar_dias_habiles(public.hoy_colombia(), 15), 'vencimiento');

-- Participantes y corrección con traza (spec 010)
create temp table k as select (public.radicar_correspondencia(jsonb_build_object('sentido', 'entrada', 'tipo', 'carta',
  'medio', 'ventanilla', 'remitente', 'Anna', 'remitente_tipo', 'estudiante', 'remitente_documento', ' 123 ',
  'destinatario', 'Rectoría', 'asunto', 'Reingreso', 'formato', 'fisico', 'referencia', '1100-1',
  'destino_oficina_id', '00000000-0000-4000-9000-000000000002')) ->> 'id')::uuid as id;
select pg_temp.afirma((select remitente_tipo = 'estudiante' and remitente_documento = '123' and formato = 'fisico'
  and referencia = '1100-1' from public.correspondencia join k using (id)), 'guarda los campos nuevos');
select pg_temp.soy('00000000-0000-4000-8000-000000000007');
select pg_temp.afirma((select count(*) from public.correspondencia) = 0, 'la dependencia destinataria no da acceso');
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.corregir_correspondencia(id, '{}', 'x') from k$$, 'Solo la ventanilla');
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
select pg_temp.afirma((select r from num) ~ '^S-\d{4}-\d{6}$', 'la salida nace radicada');
select pg_temp.falla($$select public.radicar_salida_correspondencia(s, 'mensajeria') from t$$, 'Adjunta el PDF');
select pg_temp.falla($$select public.cerrar_correspondencia((e ->> 'id')::uuid, 'x') from t$$, 'respuesta en curso');
select pg_temp.falla($$select public.enviar_correspondencia_aprobacion(s, array['00000000-0000-4000-8000-000000000004']::uuid[]) from t$$, 'Adjunta el PDF');
select public.adjuntar_soporte_correspondencia(s, 'prueba-f3', null, 'P.pdf', repeat('c', 64)) from t;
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
select pg_temp.falla($$select public.enviar_correspondencia_aprobacion(s, array['00000000-0000-4000-8000-000000000004']::uuid[]) from t$$, 'para corregir');
select public.adjuntar_soporte_correspondencia(s, 'prueba-f4', null, 'P.pdf', repeat('d', 64)) from t;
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
select pg_temp.afirma((select count(*) from public.correspondencia_firmas, t where correspondencia_id = s and hash_sha256 = repeat('d', 64)) = 2, 'dos firmas con el hash del PDF');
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
create temp table rr as select (public.radicar_correspondencia('{"sentido":"entrada","tipo":"carta","medio":"ventanilla","remitente":"A","destinatario":"B","asunto":"Reasignar"}') ->> 'id')::uuid as e, null::uuid as s;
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
  (public.radicar_correspondencia('{"sentido":"interna","tipo":"memorando","medio":"ventanilla","remitente":"A","destinatario":"B","asunto":"C","requiere_recibido":"on"}') ->> 'id')::uuid as a,
  (public.radicar_correspondencia('{"sentido":"entrada","tipo":"carta","medio":"ventanilla","remitente":"A","destinatario":"B","asunto":"C","requiere_recibido":""}') ->> 'id')::uuid as b,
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

-- Internas radicadas por la oficina que envía (spec 010, etapa 4)
create temp table w as select '{"sentido":"interna","tipo":"memorando","medio":"ventanilla","remitente":"Oficina 2","destinatario":"B","asunto":"Interna propia","requiere_recibido":"on","origen_oficina_id":"00000000-0000-4000-9000-000000000003"}'::jsonb as p, null::uuid as i, null::uuid as pl;
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.radicar_correspondencia(p) from w$$, 'responsable de la oficina');
select pg_temp.soy('00000000-0000-4000-8000-000000000007');
select pg_temp.falla($$select public.radicar_correspondencia(p || '{"origen_oficina_id":"00000000-0000-4000-9000-000000000002"}') from w$$, 'responsable de la oficina');
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
select pg_temp.falla($$select public.radicar_correspondencia(p || '{"sentido":"entrada"}') from w$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.radicar_correspondencia(p || '{"sentido":"salida"}') from w$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.radicar_correspondencia(p || '{"origen_oficina_id":""}') from w$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.radicar_correspondencia(p || '{"origen_oficina_id":"00000000-0000-4000-9000-000000000002"}') from w$$, 'Solo la ventanilla');
update w set i = (public.radicar_correspondencia(p) ->> 'id')::uuid;
select pg_temp.afirma((select count(*) from public.correspondencia where sentido <> 'salida') = 1, 'la oficina ve solo la interna que envió');
select public.adjuntar_soporte_correspondencia(i, 'int-f1', null, 'I.pdf', repeat('1', 64)) from w;
select pg_temp.falla($$select public.adjuntar_soporte_correspondencia(i, 'int-f2', null, 'I.pdf', repeat('2', 64)) from w$$, 'no se puede reemplazar');
select pg_temp.falla($$select public.repartir_correspondencia(i, '00000000-0000-4000-9000-000000000002', '00000000-0000-4000-8000-000000000003', null) from w$$, 'permiso');
select pg_temp.falla($$select public.corregir_correspondencia(i, p, 'x') from w$$, 'Solo la ventanilla');
select pg_temp.falla($$select public.anular_correspondencia(i, 'x') from w$$, '');
select pg_temp.falla($$select public.cerrar_correspondencia(i, 'x') from w$$, 'permiso');
select pg_temp.soy('00000000-0000-4000-8000-000000000003');
select pg_temp.falla($$select public.adjuntar_soporte_correspondencia(i, 'int-f3', null, 'I.pdf', repeat('3', 64)) from w$$, 'oficina que envía');
-- La ventanilla corrige la oficina con traza; si no se envía el dato, se conserva.
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
select public.corregir_correspondencia(i, (p - 'origen_oficina_id') || '{"asunto":"Interna corregida"}', 'x') from w;
select pg_temp.afirma((select origen_oficina_id is not null from public.correspondencia, w where id = i), 'conserva la oficina que envía');
select public.corregir_correspondencia(i, p || '{"asunto":"Interna corregida","origen_oficina_id":"00000000-0000-4000-9000-000000000002"}', 'y') from w;
select pg_temp.afirma((select detalle from public.correspondencia_bitacora, w where correspondencia_id = i and accion = 'corregida' order by id desc limit 1)
  = 'Oficina que envía: «Oficina que envía» → «Oficina prueba». Motivo: y', 'traza de la oficina que envía');
select public.corregir_correspondencia(i, p || '{"asunto":"Interna corregida"}', 'z') from w;
-- Anexo C del manual: la oficina que envía consulta la entrega y su planilla.
update w set pl = public.crear_planilla_correspondencia(array[i]);
select public.registrar_entregas_correspondencia(pl, jsonb_build_array(jsonb_build_object('id', i, 'resultado', 'entregada', 'fecha', public.hoy_colombia(), 'recibido_por', 'Eva'))) from w;
select public.adjuntar_planilla_correspondencia(pl, 'pl-int', null, 'P.pdf', repeat('4', 64)) from w;
select pg_temp.soy('00000000-0000-4000-8000-000000000006');
select pg_temp.afirma((select recibido_por = 'Eva' from public.correspondencia, w where id = i), 'la oficina que envía ve quién recibió');
select pg_temp.afirma((select count(*) from public.correspondencia_planillas) = 1, 'y solo la planilla de su interna');
-- Una entrada no guarda oficina que envía.
select pg_temp.soy('00000000-0000-4000-8000-000000000002');
create temp table z as select (public.radicar_correspondencia(p || '{"sentido":"entrada"}') ->> 'id')::uuid as id from w;
select pg_temp.afirma((select origen_oficina_id is null from public.correspondencia join z using (id)), 'entrada sin oficina que envía');
select public.anular_correspondencia(id, 'Fin de la prueba') from z;
select public.cerrar_correspondencia(i, 'Fin de la prueba') from w;

reset role;
-- CA-8: ni el dueño de la base puede alterar la bitácora ni las firmas.
select pg_temp.falla($$delete from public.correspondencia_bitacora$$, 'append-only');
select pg_temp.falla($$update public.correspondencia_firmas set ip = 'x'$$, 'append-only');

-- Alertas (CA-5): un solo aviso al vencer
update public.correspondencia set vence_en = public.hoy_colombia() - 1
  where estado = 'radicada' and creado_por = '00000000-0000-4000-8000-000000000002';
do $$ begin
  perform public.avisar_vencimientos_correspondencia();
  perform public.avisar_vencimientos_correspondencia();
end $$;
select pg_temp.afirma((select count(*) from public.notificaciones
  where destinatario = '00000000-0000-4000-8000-000000000002' and entidad_tipo = 'correspondencia') = 1, 'aviso único');

rollback;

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

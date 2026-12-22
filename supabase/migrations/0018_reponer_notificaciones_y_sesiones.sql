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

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

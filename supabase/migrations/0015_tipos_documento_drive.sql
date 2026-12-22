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

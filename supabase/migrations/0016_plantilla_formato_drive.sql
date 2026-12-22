-- =============================================================================
-- DocuNOVA — 0016 Plantilla del tipo formato en Drive (spec 007)
-- La plantilla que el usuario descarga ya no es un enlace pegado a mano: quien
-- elabora sube el archivo y queda en la carpeta del documento en Drive. La app
-- la sirve con la cuenta de servicio, así el usuario no necesita permisos en
-- Drive. Solo agrega columnas; no modifica datos existentes. Depende de 0015.
-- =============================================================================

alter table public.documentos
  add column if not exists plantilla_drive_file_id text,
  add column if not exists plantilla_nombre        text;

comment on column public.documentos.plantilla_drive_file_id is
  'Archivo de la plantilla del tipo formato en Drive (carpeta del documento).';

NOTIFY pgrst, 'reload schema';

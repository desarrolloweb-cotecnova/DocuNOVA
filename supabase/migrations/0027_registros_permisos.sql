-- =============================================================================
-- DocuNOVA — 0027 Registros: permisos mínimos (spec 007, CA-10)
-- Los datos del archivo de Drive los escribe solo el servidor, tras comprobar que
-- está en la carpeta del documento. Un usuario crea registros de formulario y
-- cambia el estado; nada más. No toca datos. Depende de 0026.
-- APLICAR DESPUÉS de publicar la aplicación: con la versión anterior no se
-- podrían adjuntar archivos.
-- =============================================================================

revoke insert, update on public.registros from anon, authenticated;
grant insert (documento_id, usuario_id, oficina_id, datos_formulario, cargado_por_nombre)
  on public.registros to authenticated;
grant update (estado) on public.registros to authenticated;

NOTIFY pgrst, 'reload schema';

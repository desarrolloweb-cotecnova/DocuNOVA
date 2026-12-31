# Spec 007 — Tipos de documento (consulta, formato, formulario electrónico) con almacenamiento en Drive

- **Estado:** Implementada, pendiente de prueba con BD y Drive reales; la
  plantilla del tipo formato sigue siendo un enlace (`url_plantilla`) (rama `pruebas/tipos-documento-correspondencia`)
- **Fecha:** 2026-12
- **Depende de:** 003-expedientes-documentos, 004-aprobacion-firma, 0014 (Drive)

## 1. Qué problema resuelve

Hoy `documentos.tipo` solo distingue `ruta_cargue` y `diligenciable`. El negocio
maneja **tres** formas de gestionar un documento, cada una con su propio flujo,
y todo archivo debe quedar en el Drive institucional
(`docunova@cotecnova.edu.co`), organizado por carpetas y con el nombre de quien
lo cargó.

## 2. Tipos de documento

| Tipo | Flujo del usuario | Dónde queda |
|---|---|---|
| **Consulta** | Solo **adjunta un PDF**. | Drive (archivo PDF). |
| **Formato** | **Descarga** la plantilla → la **diligencia** fuera del sistema → la **adjunta** de vuelta. | Plantilla y archivo diligenciado en Drive. |
| **Formulario electrónico** | El administrador **crea el formulario** eligiendo campos personalizados; el usuario lo diligencia en línea. | Respuestas en una **tabla interna** (Postgres). |

Los tres tipos pueden pasar por el **flujo de aprobación** y la **firma
electrónica simple** de la spec 004.

## 3. Criterios de aceptación

- **CA-1.** Al crear un documento se elige uno de los tres tipos; el tipo
  determina qué ve el usuario al diligenciarlo.
- **CA-2.** *Consulta:* solo acepta archivos PDF (validación por tipo MIME y
  extensión); se rechaza cualquier otro formato.
- **CA-3.** *Formato:* el documento tiene una plantilla descargable; el registro
  no se completa hasta que se adjunta el archivo diligenciado.
- **CA-4.** *Formulario electrónico:* el administrador define campos (texto,
  número, fecha, selección, casilla, área de texto) con etiqueta y
  obligatoriedad; las respuestas se validan contra esa definición y se guardan
  en tabla interna, no en Drive.
- **CA-5.** Los archivos se guardan en Drive con la jerarquía
  `Proceso / Oficina / Documento / <Nombre de quien sube>` (las carpetas se crean si no existen), y el
  nombre del archivo incluye **el nombre de la persona que lo cargó** (tomado
  del perfil del usuario autenticado) y la fecha.
- **CA-6.** Cada carga registra en base de datos `drive_file_id`, enlace,
  usuario que cargó y fecha (trazabilidad).
- **CA-7.** RLS: las reglas de lectura/escritura de `documentos` y `registros`
  (0003) se mantienen; el rol `consulta` no puede cargar.
- **CA-8.** Un documento **con registros no se elimina**: se archiva. Borrarlo
  destruiría lo diligenciado.
- **CA-9.** Cada registro conserva las **preguntas que respondió**. Cambiar los
  campos de un formulario solo afecta a lo que se diligencie después.
- **CA-10.** Los datos del archivo de Drive de un registro los escribe solo el
  servidor, tras comprobar que está en la carpeta del documento.
- **CA-11.** Si la carpeta de un documento está en la papelera de Drive, la
  siguiente carga crea otra: nada nuevo queda en la papelera.
- **CA-12.** En la web los documentos se crean **solo en un tipo documental** de
  la TRD (no en series ni subseries) y **sin pedir código**. En la carga masiva
  el código es opcional; sin él, se omite el documento si ya hay otro con el
  mismo nombre en la misma serie.
- **CA-13.** Crear y editar se hacen en una **ventana emergente** con el nombre,
  los tres tipos y, en el formulario electrónico, sus campos. Con registros
  diligenciados el **tipo no cambia**; el nombre y los campos sí.
  Al guardar, la página lleva hasta el documento en la tabla y lo resalta.

CA-8 y CA-9: migración `0026_documentos_correcciones.sql`. CA-10: migración
`0027_registros_permisos.sql`, que se aplica **después** de publicar.

## 4. Modelo de datos (propuesta)

- Migrar `tipo_documento` a `consulta | formato | formulario_electronico`
  (mapeo: `ruta_cargue → consulta`, `diligenciable → formulario_electronico`).
- `documentos.campos_formulario jsonb` — definición de campos del formulario.
- `documentos.drive_carpeta_id text` — carpeta de Drive del documento.
- `registros`: agregar `drive_file_id`, `drive_enlace`, `cargado_por_nombre`.
  `datos_formulario` (ya existe) guarda las respuestas del formulario.

## 5. Decisiones

1. ~~Carpetas en Drive~~ — **Decidido:** jerarquía `Proceso / Oficina / Documento`, con una subcarpeta por persona que sube (la plantilla del formato queda en la carpeta del documento).
2. ~~Nombre de la persona~~ — **Decidido:** se toma automáticamente del perfil
   del usuario autenticado (no editable).
3. ~~Formulario electrónico~~ — **Decidido:** una sola tabla genérica; las
   respuestas van en `registros.datos_formulario` (`jsonb`), validadas contra
   `documentos.campos_formulario`.

## 6. Fuera de alcance

- **Módulo de correspondencia** (ventanilla única: recepción, radicación,
  clasificación, reparto, seguimiento, salida y plazos legales de PQRSF). Se
  especificará en una spec propia (008) tras validar esta.
- Firma digital certificada.

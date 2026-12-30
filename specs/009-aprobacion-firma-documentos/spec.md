# Spec 009 — Flujo de aprobación y firma electrónica simple de lo diligenciado

- **Estado:** Implementada en rama `pruebas/tipos-documento-correspondencia`
- **Fecha:** 2026-12
- **Depende de:** 007-tipos-documento-drive
- **Reemplaza:** la spec 004, cuyo código se eliminó en el rediseño `a0e5642`.
  Ahora el flujo se aplica a lo **diligenciado** (registros) del módulo
  Documentos, como indica el cuaderno ("DOCUMENTO → flujo de aprobación | firma
  electrónica simple").

## 1. Qué problema resuelve

Lo que un usuario adjunta (consulta, formato) o diligencia (formulario
electrónico) necesita una revisión trazable: uno o varios aprobadores en orden y
una firma electrónica simple con validez probatoria básica (Ley 527 de 1999),
con bitácora inalterable (constitución, principio 6).

## 2. Criterios de aceptación

- **CA-1.** El autor de un registro (o un administrador) lo **envía a
  aprobación** eligiendo uno o más aprobadores en orden. El autor no puede ser
  aprobador de su propio registro.
- **CA-2.** Un registro no puede tener dos flujos en curso ni volver a enviarse
  si ya fue aprobado. Si se rechaza, puede enviarse de nuevo.
- **CA-3.** Solo el **aprobador en turno** decide su paso; cualquier otro
  intento falla en la base de datos (función `SECURITY DEFINER`). En modo «Ver
  como» no se puede decidir: la firma es de su titular.
- **CA-4.** Al **aprobar** se crea una **firma electrónica simple**: firmante,
  rol, fecha/hora, IP y hash SHA-256 del contenido. El flujo avanza; al aprobar
  el último paso la solicitud queda `aprobada` y el registro `completado`.
- **CA-5.** Al **rechazar** (comentario obligatorio) la solicitud queda
  `rechazada` y el flujo termina.
- **CA-6.** El hash lo calcula la base de datos: SHA-256 del archivo (tomado de
  Drive al cargarlo) o de las respuestas del formulario. Con un flujo en curso o
  aprobado, el contenido del registro no puede modificarse, ni su documento ni
  su estado: el flujo lo completa al aprobarse (migración 0026).
- **CA-7.** Firmas y bitácora son **append-only**: sin UPDATE ni DELETE.
- **CA-8.** Cada aprobador recibe una notificación cuando es su turno; el autor,
  cuando se aprueba o rechaza.
- **CA-9.** RLS: ven el flujo el autor, los aprobadores y los administradores.

## 3. Interfaz

- En la lista **Diligenciados** de cada documento: estado del flujo, firmas y
  botón **Enviar a aprobación**.
- En **Documentos**, la tarjeta **Pendientes de mi firma** con **Aprobar** y
  **Rechazar**.

## 4. Fuera de alcance

- Firma digital certificada (proveedor externo); `tipo_firma` queda preparado.
- Plantillas de flujo por documento (los aprobadores se eligen al enviar).

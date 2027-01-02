# Spec 011 — Reuniones y actas

- **Estado:** Implementada en rama `claude/wizardly-goodall-fpe3hh`; migración
  0028 pendiente de aplicar
- **Fecha:** 2027-01
- **Depende de:** 001-fundacion, 005-notificaciones-tablero, 009 (append-only)
- **Referencia:** formato institucional «Acta de reuniones», versión 3 del
  29-12-2026 (_Modelo_Acta.doc_).

## 1. Qué problema resuelve

Centraliza en un solo sitio la programación de las reuniones de Cotecnova, la
asistencia, las excusas y el acta, que se revisa y aprueba en línea y se archiva
sin imprimir.

## 2. Decisiones del usuario (2027-01-02)

| Tema | Decisión |
| --- | --- |
| Cuenta de Calendar | `docunova@cotecnova.edu.co` organiza todos los eventos |
| Anexos | Solo enlaces de Google Drive; no se suben archivos |
| Quién agenda | Responsables de proceso u oficina, gestores y administradores |
| Quién ve las actas | Participantes y administradores |
| Consecutivo | Por proceso y tipo de reunión, cada año |
| Quién aprueba | Convocados que asistieron o dejaron excusa |
| Sin respuesta | El acta espera; se puede recordar |
| Correcciones | Invalidan las aprobaciones: todos aprueban de nuevo |
| Motivo de la excusa | Solo quien convoca, quien redacta y administradores |
| Recordatorios | DocuNOVA y los propios de Google Calendar |
| Repetición | Se programa en serie |

## 3. Criterios de aceptación

- **CA-1.** Quien puede convocar programa una reunión con tipo, proceso, asunto,
  fecha, horas, modalidad (presencial, virtual o mixta), lugar, encargado del
  acta, convocados, invitados y orden del día. Convocante y encargado quedan
  siempre como convocados.
- **CA-2.** Una reunión puede repetirse cada semana, cada dos semanas o cada mes
  (mismo día de la semana del mes). Se muestran las fechas antes de guardar, con
  los festivos sin marcar; máximo 24. Cada una queda independiente, y al cancelar
  se puede cancelar también las siguientes de la serie.
- **CA-3.** Todo usuario activo ve la programación (calendario mensual y
  próximas). Participantes, orden del día, enlace virtual y acta solo los ven los
  participantes y los administradores.
- **CA-4.** Cada reunión crea su evento en Google Calendar con los participantes
  invitados; si no es presencial y no se escribió un enlace, se crea uno de Meet.
  Los cambios y cancelaciones se reflejan en el evento. Si Google falla, la
  reunión queda guardada, se muestra el error y se puede reintentar.
- **CA-5.** El participante confirma o deja su excusa (el convocado, con motivo).
  Cambiar la fecha u hora reinicia las respuestas. El invitado puede faltar sin
  excusa.
- **CA-6.** Un día antes se avisa en DocuNOVA a quien no se ha excusado; quien
  gestiona la reunión puede recordar cuando quiera.
- **CA-7.** Desde el día de la reunión se registra la asistencia, lo que abre el
  acta. El acta sigue el formato institucional: llamado a lista, desarrollo por
  punto, proposiciones y varios, compromisos, anexos y próxima reunión. El texto
  admite formato, tablas e imágenes.
- **CA-8.** Los anexos se registran con título y enlace de Google Drive, y se
  citan en el texto como «(Anexo n)».
- **CA-9.** Al enviar el acta a revisión se asigna el consecutivo (la primera
  vez), se calcula su huella SHA-256 y se congela. Cualquier participante puede
  proponer cambios; quien la redacta los responde.
- **CA-10.** Aprueban los convocados que asistieron o dejaron excusa. Se registra
  nombre, fecha, hora y huella; no hay firma. Nadie aprueba una versión distinta
  de la que vio, ni en modo «Ver como».
- **CA-11.** Al aprobar el último, el acta queda en firme y no puede cambiar.
  Retomarla antes para corregir exige enviarla de nuevo y que todos aprueben.
- **CA-12.** Aprobaciones y bitácora son append-only. El cliente solo lee: los
  cambios pasan por funciones `SECURITY DEFINER`.
- **CA-13.** Las actas se consultan por texto, tipo, proceso y año, y se abren en
  una vista para imprimir o guardar como PDF con el formato institucional.

## 4. Fuera de alcance

- Firma electrónica simple o digital del acta.
- Correo propio de DocuNOVA (diferido en la constitución): las invitaciones por
  correo las envía Google Calendar.
- Seguimiento del cumplimiento de los compromisos.
- Guardar una copia PDF del acta en Drive: el acta vive en la base de datos.

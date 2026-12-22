# Spec 008 — Módulo de Correspondencia (ventanilla única)

- **Estado:** Borrador (rama `pruebas/tipos-documento-correspondencia`)
- **Fecha:** 2026-12
- **Depende de:** 001-fundacion, 007-tipos-documento-drive (Drive)
- **Reemplaza:** el flujo de aprobación y firma de la spec 004 (eliminado en el
  rediseño `a0e5642`) se reimplementa aquí, para las comunicaciones de salida.

## 1. Qué problema resuelve

Cotecnova necesita centralizar las **comunicaciones oficiales** (cartas,
memorandos, PQRSF y correos oficiales), físicas y digitales, bajo el esquema de
**ventanilla única**: recibirlas, radicarlas, clasificarlas, repartirlas,
hacerles seguimiento hasta su respuesta y controlar su salida, cumpliendo el
Acuerdo 060 de 2001 del AGN (comunicaciones oficiales) y los plazos legales de
respuesta (Ley 1755 de 2015).

## 2. Ciclo de una comunicación

| Etapa | Qué pasa |
|---|---|
| **Recepción** | Llega por ventanilla (física), correo o formulario web. |
| **Radicación** | Se le asigna un **número de radicado** único, consecutivo y con fecha/hora; se digitaliza o adjunta el soporte. |
| **Clasificación** | Tipo (carta, memorando, PQRSF, correo oficial) y, si aplica, serie/subserie de la TRD. |
| **Reparto** | Se asigna a una oficina y a un responsable. Puede reasignarse con traza. |
| **Seguimiento** | Estado y **vencimiento** según el plazo legal; alertas antes y al vencer. |
| **Respuesta / salida** | Se proyecta la respuesta, pasa por **aprobación en secuencia** y **firma electrónica simple**, y se radica como salida enlazada a la entrada. |

## 3. Criterios de aceptación

- **CA-1.** Cada comunicación recibe un radicado consecutivo por año y sentido
  (entrada / salida / interna), irrepetible y generado por la base de datos.
- **CA-2.** El radicado registra fecha y hora exactas, remitente, destinatario,
  asunto, medio de recepción, número de folios y anexos.
- **CA-3.** El soporte digital (PDF del escaneo o del correo) se guarda en Drive
  bajo `Correspondencia / Año / Sentido`, nombrado con el radicado.
- **CA-4.** Al repartir se elige oficina y responsable; toda reasignación queda
  en la bitácora con quién, cuándo y por qué.
- **CA-5.** La fecha de vencimiento se calcula en **días hábiles** según el tipo
  (ver §5); el tablero muestra lo por vencer y lo vencido.
- **CA-6.** La respuesta de salida pasa por uno o varios aprobadores en orden;
  solo el aprobador en turno decide. Al aprobar se registra la **firma
  electrónica simple** (usuario, rol, fecha/hora, IP, hash SHA-256 del PDF).
- **CA-7.** Una entrada se cierra solo cuando su respuesta de salida queda
  radicada (o se marca "no requiere respuesta" con justificación).
- **CA-8.** La bitácora de cada comunicación es append-only (sin UPDATE ni
  DELETE).
- **CA-9.** RLS: la ventanilla ve todo; cada oficina ve lo que le fue repartido;
  el rol `consulta` solo lee.

## 4. Plazos legales (Ley 1755 de 2015)

| Tipo de petición | Plazo |
|---|---|
| Petición general | 15 días hábiles |
| Solicitud de documentos / información | 10 días hábiles |
| Consulta | 30 días hábiles |
| Entre autoridades | 10 días hábiles |

Los plazos se guardan en una tabla configurable, no en el código.

## 5. Preguntas abiertas

1. **Quién radica:** ¿un rol nuevo `ventanilla`, o lo hacen los roles
   existentes (administrador / gestor)?
2. **Formato del radicado:** propuesta `E-2026-000001` (entrada),
   `S-2026-000001` (salida), `I-2026-000001` (interna). ¿Sirve?
3. **Días hábiles:** ¿se descuentan también los festivos de Colombia (tabla de
   festivos que se carga cada año), o solo fines de semana?
4. **PQRSF externa:** ¿los ciudadanos radican por un formulario web público sin
   iniciar sesión, o todo entra por la ventanilla interna?

## 6. Fuera de alcance

- Firma digital certificada (proveedor externo).
- Lectura automática de un buzón de correo (los correos se radican a mano
  adjuntando el PDF).
- Envío por correo certificado / empresas de mensajería.

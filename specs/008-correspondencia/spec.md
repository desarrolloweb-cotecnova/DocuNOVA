# Spec 008 — Módulo de Correspondencia (ventanilla única)

- **Estado:** Implementada, pendiente de aplicar la migración 0020 y probar con
  Drive reales (rama `pruebas/tipos-documento-correspondencia`)
- **Fecha:** 2026-12
- **Depende de:** 001-fundacion, 007-tipos-documento-drive (Drive)
- **Cambios:** la spec 010 (etapa 5) modifica CA-6 y CA-7: la salida se radica al
  registrarla, la aprobación es opcional y el envío se registra aparte.
- **Cambios (2027-01):** la spec 011 reemplaza CA-3, CA-6, el formato del radicado
  y la radicación de internas.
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
| **Recepción** | Llega por ventanilla (física), mensajería, correo o formulario web; siempre la registra la ventanilla. |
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
  (ver §4); el tablero muestra lo por vencer y lo vencido.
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

## 5. Decisiones

1. **Quién radica:** no se crea un rol nuevo. La **ventanilla** es una lista de
   usuarios que designa el administrador (tabla `correspondencia_ventanilla`);
   superadmin, rector y administrador siempre pueden actuar como ventanilla.
2. **Formato del radicado:** `E-2026-000001` (entrada), `S-2026-000001`
   (salida), `I-2026-000001` (interna). El año es el de Colombia y el número
   nunca se reutiliza, ni siquiera si la comunicación se anula.
3. **Días hábiles:** se descuentan fines de semana y **festivos de Colombia**
   (tabla `festivos`, precargada 2026–2040 y editable). El conteo empieza el día
   hábil siguiente a la radicación.
4. **PQRSF externa:** todo entra por la ventanilla interna. El formulario web
   público sin sesión queda fuera de alcance: exige decisiones propias de
   seguridad (abuso, tratamiento de datos personales).
5. **"Cada oficina":** son los responsables asignados a la oficina
   (`responsables_oficina`), además del responsable de la comunicación. Quien
   aprueba una respuesta ve también la entrada que se responde. El rol
   `consulta` ve lo de sus oficinas, sin poder actuar.

## 6. Estados

- **Entrada / interna radicada por ventanilla:** `radicada` → `en_tramite` (al
  repartir) → `cerrada` (respuesta radicada o "no requiere respuesta").
- **Salida, y respuesta a una interna (proyecto):** `proyectada` →
  `en_aprobacion` → `aprobada` → `enviada` (al radicarla la ventanilla). Un
  rechazo la deja `devuelta`: se corrige y se envía de nuevo.
- `anulada` (con motivo): cualquier comunicación que no esté cerrada ni enviada
  y no tenga una respuesta en curso.

## 7. Diseño

- **Base de datos:** `0020_correspondencia.sql`. No hay políticas de escritura
  sobre las comunicaciones: todo cambio pasa por funciones `SECURITY DEFINER`
  que validan al actor y escriben la bitácora en la misma transacción.
- **Soporte:** se radica primero y se adjunta después, porque el archivo lleva el
  radicado en el nombre. El soporte de una entrada no se reemplaza. Los
  proyectos viven en `Correspondencia / Año / Proyectos` y pasan a la carpeta
  del sentido, ya con radicado, al enviarse. Las versiones anteriores se
  conservan en Drive.
- **Integridad:** al abrir un soporte se compara su SHA-256 con el registrado; si
  no coincide, no se muestra.
- **Alertas:** aviso 3 días hábiles antes y otro al vencer, una vez cada uno
  (`pg_cron` diario y, de respaldo, al abrir el módulo).
- **Interfaz:** `/correspondencia` (bandeja, filtros, pendientes de firma),
  `/correspondencia/nueva`, `/correspondencia/[id]` (detalle y acciones) y
  `/correspondencia/parametros` (ventanilla, plazos y festivos).

## 8. Fuera de alcance

- Formulario web público para PQRSF.
- Firma digital certificada (proveedor externo).
- Lectura automática de un buzón de correo (los correos se radican a mano
  adjuntando el PDF).
- Envío por correo certificado / empresas de mensajería.

# Spec 010 — Evolución de Correspondencia a partir de Mensajería (SICO)

- **Estado:** Etapas 1 a 4 implementadas en la rama
  `mejoras/correspondencia-mensajeria`; migración 0021 aplicada el 2026-12-28;
  migración 0022 aplicada el 2026-12-28; migración 0023
  aplicada
- **Fecha:** 2026-12
- **Depende de:** 008-correspondencia (se amplía, no se reemplaza)
- **Referencia:** «Software de Ventanilla Única. Guía para la gestión de
  radicados», septiembre de 2023 (_Manual de mensajería V2_). El módulo que
  describe es **Mensajería de SICO**, no DocuNOVA.

> **Alcance de la revisión.** SICO solo responde en la red administrativa de
> Cotecnova y no se pudo abrir. Todo lo que aquí se dice de SICO sale del manual
> y de sus capturas; hay que contrastarlo en el sistema antes de la etapa 2.

## 1. Diagnóstico de nuestro módulo

| Área | Situación |
|---|---|
| Radicar entradas e internas, consecutivo único por año | Terminado |
| Soporte PDF en Drive con huella SHA-256 | Terminado |
| Clasificación TRD, reparto y reasignación con traza | Terminado |
| Plazos en días hábiles, festivos y alertas | Terminado |
| Bitácora inalterable, RLS y permisos por función | Terminado |
| Respuesta, aprobación en secuencia, firma y radicación de salida | Construido; falta probar la firma y la salida con un segundo usuario |
| Internas | Parcial: solo las radica la ventanilla |
| Búsqueda | Parcial: texto y vista; sin fechas, oficina ni exportación |
| Corregir los datos de una entrada mal digitada | Falta: solo se puede anular |
| Constancia de entrega y firma de recibido | Falta |
| Etiqueta para el documento físico y copia del radicado | Faltaba: etapa 1 |

## 2. Comparación con SICO

**Coincide:** número de radicado automático con fecha y hora, remitente,
destinatario, dependencia, tipo, observaciones, listado con búsqueda y consulta
del soporte digital.

**Es distinto:**

| Tema | SICO | Nosotros |
|---|---|---|
| Quién radica | Cada proceso radica lo suyo (auto radicado) | Solo la ventanilla |
| Momento del radicado de salida | **Antes** del PDF: se escribe en el oficio, se firma y se convierte | **Después** de aprobar el PDF; se estampa en una copia (CA-6) |
| Tipo | Mezcla soporte, origen y si lleva recibido | Carta, memorando, PQRSF, correo oficial |
| Participantes | Tipo + documento + nombre con autocompletar | Texto libre |
| Entrega | Planilla impresa con firma, escaneada y enlazada | No existe |
| Número | `20230925CII18` | `E-2026-000001` |

**Campos que nos faltan:** tipo de participante (administrativo, docente,
estudiante, graduado, grupo, particular) y documento de remitente y
destinatario; dependencia destinataria al radicar; formato físico o digital; si
requiere firma de recibido; estado, fecha y soporte de la entrega; referencia
propia del oficio (p. ej. `1100-1101-013`).

**Tenemos y SICO no describe:** plazos legales y alertas, reparto con traza,
clasificación TRD, respuesta enlazada, aprobación con firma electrónica,
bitácora e integridad del PDF. Se conserva todo.

**No se implementa:** el formato de número de SICO, el tipo de correspondencia
que mezcla tres datos (serán campos separados), la guía de Word a PDF y el
acceso limitado a la red interna.

## 3. Etapas

### Etapa 1 — Etiqueta, copia y estampado del radicado (sin cambios de BD)

- **CA-1.** Toda **entrada** radicada y no anulada ofrece a la ventanilla
  «Imprimir etiqueta». Las salidas e internas no tienen etiqueta.
- **CA-2.** La etiqueta lleva entidad, número de radicado, fecha y hora, folios,
  anexos, destinatario y quién recibió, más un **código QR con el número de
  radicado**. Si la etiqueta es pequeña se omiten las últimas líneas, nunca el
  radicado ni la fecha.
- **CA-3.** No depende de un modelo: imprime por el diálogo del navegador con el
  controlador de la impresora. La **medida en milímetros** se elige en pantalla
  y se recuerda en cada equipo, así cada impresora puede usar un rollo distinto.
- **CA-4.** El radicado se copia con un clic desde el detalle y la bandeja.
- **CA-5.** Buscar un radicado exacto (escrito o leído con un lector de códigos)
  abre la comunicación, esté abierta o cerrada.

- **CA-6.** Toda salida o respuesta radicada ofrece «PDF con radicado»: una copia
  con entidad, número, fecha y hora en la esquina superior derecha de la primera
  página. Es la que se envía. Se genera al abrirla a partir del original, tras
  comprobar su SHA-256; el **original firmado no cambia** y sigue disponible. Un
  PDF protegido o dañado no se puede estampar y se avisa.

### Etapa 2 — Datos de participantes y formato (migración)

Migración `0021_correspondencia_participantes.sql`. Todas las columnas nuevas son
opcionales en la base de datos (lo ya radicado no cambia); el formulario exige el
tipo de participante y el formato.

- **CA-7.** Remitente y destinatario llevan tipo de participante y documento o
  NIT. Una entrada o interna registra además la **dependencia destinataria**.
- **CA-8.** La dependencia destinataria propone oficina y responsable al
  repartir, pero **no da acceso**: solo lo da el reparto.
- **CA-9.** Toda comunicación indica formato (físico o digital) y, si la tiene,
  la referencia propia del oficio. Se busca también por referencia y documento.
- **CA-10.** Al escribir un nombre se proponen usuarios de DocuNOVA y
  participantes de comunicaciones que el usuario ya puede ver (RLS).
- **CA-11.** La ventanilla corrige lo digitado mientras la comunicación esté
  abierta, con motivo. La bitácora guarda cada valor anterior y nuevo. El
  radicado, la fecha y el sentido no cambian.

### Etapa 3 — Entrega y recibido (migración)

Migración `0022_correspondencia_entregas.sql`. Solo la ventanilla gestiona las
entregas.

- **CA-12.** Al radicar o proyectar se indica si **requiere firma de recibido**.
  La ventanilla puede cambiarlo después mientras no esté en una planilla.
- **CA-13.** La ventanilla elige lo pendiente y genera la planilla
  «Correspondencia entregada» (`P-2026-0001`), que se imprime con espacio para
  firma y fecha. Una comunicación está en una sola planilla a la vez.
- **CA-14.** Por cada comunicación se registra quién recibió y cuándo, o que no
  se entregó; en ese caso sale de la planilla y vuelve a quedar pendiente.
- **CA-15.** Con todas las entregas registradas se adjunta la planilla firmada
  (PDF en Drive con SHA-256), que la **cierra**: ya no cambia ni se reemplaza.
- **CA-16.** Quien puede ver una comunicación ve su estado de entrega y abre la
  planilla firmada, como en SICO (anexo C). Como ahí figuran otras
  comunicaciones, la planilla **no imprime el asunto**.
- **CA-17.** La bandeja se filtra por fecha de radicación y oficina (asignada o
  destinataria), y tiene la vista «Por entregar».
- **CA-18.** «Exportar a Excel» descarga todo lo que coincide con los filtros,
  limitado a lo que el usuario puede ver (RLS).

### Etapa 4 — Radicación por las dependencias (migración)

Migración `0023_correspondencia_internas.sql`.

- **CA-19.** El responsable de una oficina (con rol que pueda crear registros)
  radica las **internas que esa oficina envía** y adjunta su PDF. No puede
  radicar entradas ni internas de otras oficinas. La ventanilla sigue radicando
  cualquiera.
- **CA-20.** Toda interna registra la **oficina que envía** (la «Unidad» de
  SICO). La ventanilla la puede corregir con traza.
- **CA-21.** La oficina que envía **consulta** su interna, la respuesta, quién
  la recibió y la planilla firmada (anexo C del manual), pero no la reparte, ni
  la corrige, ni la anula, ni la cierra.
- **CA-22.** Cuando una oficina radica, se avisa a la ventanilla para que
  reparta.

No se registra «requiere copia»: en el manual es una recomendación para imprimir
(anexo D), no un campo del formulario ni de la consulta.

## 4. Decisiones pendientes

1. ~~Radicado de salida dentro del documento~~ — **Decidido:** el sistema
   estampa el número en una copia del PDF aprobado (CA-6). No se radica antes de
   aprobar, para no gastar números en lo que se rechaza.
2. ~~Quién radica las internas~~ — **Decidido:** cada oficina las suyas y la
   ventanilla cualquiera (CA-19).
3. **Impresoras:** medida del rollo. Conviene resolución de 203 ppp o más y
   controlador de Windows; con eso no hace falta integración adicional.

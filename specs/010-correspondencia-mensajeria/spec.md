# Spec 010 — Evolución de Correspondencia a partir de Mensajería (SICO)

- **Estado:** Etapas 1 y 2 implementadas en la rama
  `mejoras/correspondencia-mensajeria`; migración 0021 aplicada el 2026-12-28;
  etapas 3 y 4 propuestas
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

Marcar «requiere firma de recibido», generar la planilla «Correspondencia
entregada», adjuntar la planilla firmada, estado de entrega, filtros por fecha y
oficina, y exportación a Excel.

### Etapa 4 — Radicación por las dependencias (requiere decisión)

Que cada oficina radique sus internas.

## 4. Decisiones pendientes

1. ~~Radicado de salida dentro del documento~~ — **Decidido:** el sistema
   estampa el número en una copia del PDF aprobado (CA-6). No se radica antes de
   aprobar, para no gastar números en lo que se rechaza.
2. **Quién radica las internas:** solo la ventanilla o cada oficina.
3. **Impresoras:** medida del rollo. Conviene resolución de 203 ppp o más y
   controlador de Windows; con eso no hace falta integración adicional.

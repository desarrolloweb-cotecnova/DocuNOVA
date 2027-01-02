# Spec 011 — Correspondencia: etiquetas preimpresas y flujo simplificado

- **Estado:** Implementada; falta aplicar la migración 0028 y calibrar la hoja en
  la impresora real
- **Fecha:** 2027-01
- **Depende de:** 008-correspondencia, 010-correspondencia-mensajeria
- **Reemplaza:** de la 008, CA-3 y CA-6 (PDF y firma electrónica) y el formato del
  radicado; de la 010, las etapas 1 (etiqueta térmica y estampado) y 4 (internas),
  y CA-25 en cuanto a la firma.

> La [spec 012](../012-ventanilla-virtual/spec.md) exige activar las etiquetas en
> orden y da serie propia a las entradas sin etiqueta (CA-5, CA-7 y CA-8).

## 1. Por qué

Una impresora térmica por dependencia resultó muy costosa. Los administradores
imprimen hojas de etiquetas ya numeradas y las reparten: cualquier dependencia
recibe en el momento y registra después. Lo físico se gestiona en físico.

## 2. Criterios de aceptación

### Etiquetas

- **CA-1.** Un administrador genera de 1 a 20 hojas para una dependencia. Cada hoja
  trae 32 etiquetas de 3,8 × 2,5 cm: 16 números, dos etiquetas por número
  («Original» y «Recibido»).
- **CA-2.** La etiqueta lleva la institución (escudo), el radicado, un QR de
  consulta y espacio para escribir la fecha y quién recibe.
- **CA-3.** Los márgenes se ajustan en pantalla, con una hoja de prueba, y se
  recuerdan en cada equipo.
- **CA-4.** Al reimprimir un lote, lo ya registrado o anulado sale en blanco. Una
  etiqueta dañada se anula con motivo y su número no se reutiliza.

### Radicado

- **CA-5.** Entrada: `E-1011-2026-0001-K7QP` (dependencia, año, consecutivo y
  verificación). Salida: `S-1011-2026-0001`. El consecutivo es por dependencia y
  año. Lo radicado antes conserva su número.
- **CA-6.** La verificación son cuatro caracteres aleatorios (32⁴ ≈ 1 millón de
  combinaciones por número), no un dígito calculado: un solo dígito se adivina en
  diez intentos. No se usan 0, 1, I ni O, que se confunden.

### Entradas

- **CA-7.** Cualquier usuario que pueda crear registros radica una entrada con el
  número de una etiqueta, aunque sea de otra dependencia. Una etiqueta se usa una
  sola vez.
- **CA-8.** Lo que llega por medio digital se radica sin etiqueta, con un número
  nuevo de una dependencia de la que el usuario es responsable.
- **CA-9.** Se registran la fecha de recibido y quién recibió. El **plazo cuenta
  desde la fecha de recibido**, no desde que se registra.
- **CA-10.** Un campo destacado cita la salida nuestra a la que responde; las dos
  quedan vinculadas. Citar una salida no da acceso a ella.
- **CA-11.** Reparte la ventanilla o quien radicó la entrada, que también puede
  corregirla hasta entonces y la sigue viendo después.
- **CA-12.** El destinatario es la dependencia. Correo, teléfono y dirección del
  remitente van por separado y son opcionales.

### Salidas

- **CA-13.** No llevan etiqueta: el número se copia en el documento o correo junto
  con «Para dar respuesta a este comunicado, cite este número de radicado».
- **CA-14.** No se adjunta PDF. La aprobación es opcional, la da un gestor o rol
  superior y queda en la bitácora, **sin firma electrónica**. Las firmas anteriores
  se conservan en la base de datos.

### Consulta pública

- **CA-15.** En `/r`, sin sesión, el número completo muestra estado, fechas y
  dependencia. No muestra nombres, asunto ni motivos. Una etiqueta sin registrar
  responde «registro pendiente».
- **CA-16.** Con sesión iniciada, el QR de una etiqueta sin registrar lleva al
  formulario con el número puesto.

### Internas

- **CA-17.** No se radican: se envían por correo electrónico. Las existentes se
  consultan y se cierran.

## 3. Notas

- **Norma:** el Acuerdo 060 de 2001 del AGN (art. 5) no permite reservar números de
  radicación y pide asignarlos en orden de recepción. Las etiquetas preimpresas se
  apartan de esa regla; se compensa con la fecha de recibido, la de registro y la
  anulación con motivo. Debe validarlo Gestión Documental.
- El año del número es el de impresión. Conviene imprimir pocas hojas al cierre
  del año.
- La planilla de «Entregas» no cambia: aún se cierra adjuntando su copia firmada.
- Las medidas entre etiquetas se estimaron de la foto del producto.

# Spec 012 — Ventanilla virtual y orden de los radicados

- **Estado:** Implementada; falta aplicar la migración 0029 y configurar el correo
- **Fecha:** 2027-01
- **Depende de:** 011-correspondencia-etiquetas, 007-tipos-documento-drive
- **Modifica:** de la 011, CA-5, CA-7 y CA-8 (orden y serie de los números).

## 1. Por qué

Las personas externas deben poder radicar en línea lo mismo que traerían a la
ventanilla física, sin usuario, desde la página institucional. Además, los
números deben activarse de forma consecutiva.

## 2. Criterios de aceptación

### Orden de los números

- **CA-1.** Una etiqueta no se registra si falta registrar o anular otra anterior
  de la misma dependencia, también de años anteriores. El mensaje dice cuál falta,
  sin sus cuatro caracteres finales.
- **CA-2.** Las entradas sin etiqueta llevan su propia serie, `E-1011D-2027-0001-…`:
  así no saltan los números ya impresos. Las virtuales usan `E-WEB-2027-0001-…`.

### Radicación en línea

- **CA-3.** En `/ventanilla`, sin sesión, se piden nombre, documento, correo y
  asunto (obligatorios), y teléfono, dirección, a quién va dirigida, mensaje y
  radicado al que responde (opcionales). No se aceptan comunicaciones anónimas.
- **CA-4.** De 1 a 5 archivos, solo PDF, JPG o PNG, de máximo 25 MB. El servidor
  comprueba el contenido, no solo la extensión, y guarda su huella SHA-256.
- **CA-5.** El radicado se asigna cuando todos los archivos están guardados y
  comprobados. Repetir el último paso devuelve el mismo número.
- **CA-6.** El comprobante se muestra para imprimir o guardar y se envía por
  correo. El correo no repite lo que escribió la persona: su dirección no está
  verificada y serviría para enviar mensajes a terceros.
- **CA-7.** Se exige autorizar el tratamiento de datos personales; queda en la
  bitácora.
- **CA-8.** Llega a «Por repartir» con aviso a la ventanilla. Una PQRSF toma el
  plazo «Petición general» hasta que la ventanilla la clasifique.
- **CA-9.** Quien puede ver la comunicación abre sus archivos.
- **CA-10.** Límites contra abusos: 10 radicaciones por hora desde una misma red,
  10 por día con un mismo correo y 200 por hora en total. La dirección IP no se
  guarda, solo una huella, y lo temporal se borra al día siguiente.

### Consulta

- **CA-11.** Desde la misma página se consulta un radicado físico o virtual.
  Muestra solo el estado, las fechas y la dependencia.

## 3. Notas

- Los correos de contacto y de notificaciones judiciales no asignan radicado.
  Recibir un correo puede iniciar términos legales aunque no tenga número: debe
  validarlo la oficina jurídica.

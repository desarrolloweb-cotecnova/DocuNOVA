# Ventanilla virtual: puesta en marcha

## 1. Requisitos

1. Aplica las migraciones `0028` y `0029` en Supabase, en ese orden, y publica la
   aplicación enseguida.
2. En Vercel → Settings → Environment Variables deben estar:
   - `SUPABASE_SERVICE_ROLE_KEY` y las variables de Google Drive
     ([DRIVE.md](DRIVE.md)). Sin ellas la página avisa que la radicación en línea
     no está disponible.
   - `NEXT_PUBLIC_SITE_URL`: dirección pública de DocuNOVA. Se usa en el QR de las
     etiquetas y en el enlace del comprobante.

## 2. Correo del comprobante

Se envía con **Resend**, la misma plataforma de CrediNOVA.

1. En <https://resend.com/domains> comprueba que `cotecnova.edu.co` aparezca como
   *Verified*.
2. En <https://resend.com/api-keys> crea una clave **nueva** para DocuNOVA, con
   permiso *Sending access* y limitada a ese dominio. No reutilices la de
   CrediNOVA: así puedes revocar una sin afectar la otra.
3. En Vercel define `RESEND_API_KEY` (la clave) y `RESEND_FROM_EMAIL` (por ejemplo,
   `ventanilla@cotecnova.edu.co`). Vuelve a publicar.

El cupo de envíos es de la cuenta de Resend: si es la misma, lo comparten las dos
aplicaciones. Si se agota, la radicación se completa igual y el comprobante queda
solo en pantalla. Sin este paso ocurre lo mismo.

## 3. Enlaces en la página institucional

Reemplaza `https://TU-DOMINIO` por la dirección de DocuNOVA.

- Ícono de correo de la barra verde y correo del pie de página:
  `https://TU-DOMINIO/ventanilla`
- Botón junto a «Financiación»:

```html
<a href="https://TU-DOMINIO/ventanilla"
   style="display:inline-block;background:#00602F;color:#fff;font-weight:600;
          padding:12px 22px;border-radius:999px;text-decoration:none">
  Ventanilla
</a>
```

## 4. Respuesta automática de los buzones

Texto sugerido para la cuenta de contacto:

> Gracias por escribir a Cotecnova. Recibimos tu mensaje y lo enviaremos a la
> dependencia encargada. Este correo no asigna número de radicado. Si necesitas
> radicar un documento y seguir su trámite, usa nuestra Ventanilla virtual:
> https://TU-DOMINIO/ventanilla

Para el buzón de notificaciones judiciales:

> Recibimos su mensaje en el buzón de notificaciones judiciales de Cotecnova. Será
> remitido a la dependencia competente. Este buzón no asigna número de radicado.

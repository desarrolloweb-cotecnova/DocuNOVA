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

1. Crea o elige la cuenta que enviará, por ejemplo `ventanilla@cotecnova.edu.co`.
2. En esa cuenta activa la verificación en dos pasos y crea una **contraseña de
   aplicación** en <https://myaccount.google.com/apppasswords>.
3. En Vercel define `CORREO_USUARIO` (la cuenta) y `CORREO_CLAVE` (la contraseña de
   aplicación, no la de la cuenta). Vuelve a publicar.

Sin este paso todo funciona, pero el comprobante solo se muestra en pantalla.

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

# Conectar Reuniones con Google Calendar y Meet

DocuNOVA crea un evento en el calendario de `docunova@cotecnova.edu.co` por cada
reunión e invita a los participantes. Google les envía la invitación por correo,
la muestra en su calendario y, si la reunión no es presencial, crea el enlace de
Meet. Mientras no completes esta guía, el módulo funciona igual, pero solo dentro
de DocuNOVA.

Usa las mismas credenciales de Drive (ver [DRIVE.md](DRIVE.md)).

## Paso 1 — Habilitar la API

En <https://console.cloud.google.com/>, en el proyecto de DocuNOVA: **APIs y
servicios → Biblioteca → Google Calendar API → Habilitar**.

## Paso 2 — Dar permiso sobre el calendario

Según cómo conectaste Drive:

### Con la autorización OAuth de docunova

La autorización actual solo cubre Drive. Vuelve a ejecutar el script, que ahora
pide también Calendar:

```
node scripts/drive-autorizar.mjs "C:\ruta\al\cliente-oauth.json"
```

Inicia sesión con `docunova@cotecnova.edu.co`, **deja marcados los dos
permisos** y pulsa **Permitir**. Copia el nuevo `GOOGLE_DRIVE_REFRESH_TOKEN` de
`.env.local` a Vercel.

### Con cuenta de servicio

Calendar exige la **delegación de todo el dominio** (Opción B de DRIVE.md) y
`GOOGLE_DRIVE_SUBJECT=docunova@cotecnova.edu.co`: una cuenta de servicio sola no
puede invitar personas. En la consola de administración, añade a la delegación
este ámbito, además del de Drive:

```
https://www.googleapis.com/auth/calendar.events
```

## Paso 3 — Activar la integración

En Vercel (y en `.env.local` para desarrollo) agrega la variable y vuelve a
desplegar:

```
GOOGLE_CALENDAR_ID=primary
```

`primary` es el calendario principal de docunova. Si prefieres uno aparte, créalo
con esa cuenta y usa su **ID de calendario**.

## Paso 4 — Comprobar

Programa una reunión virtual de prueba. En su detalle debe decir «Sincronizada
con Google Calendar» y aparecer el botón **Entrar a Meet**. Si falla, ahí mismo
se ve el error:

| Mensaje | Qué revisar |
| --- | --- |
| «insufficient authentication scopes» | Falta el Paso 2 |
| «Calendar API has not been used…» | Falta el Paso 1 |
| «Google rechazó las credenciales» | El token venció o se revocó: repite el Paso 2 |

Corrige y pulsa **Sincronizar con Calendar**.

## Qué se sincroniza

- **De DocuNOVA a Calendar:** fecha, lugar, orden del día, participantes, cambios
  y cancelaciones. No cambies el evento en Calendar: la próxima sincronización lo
  reemplaza.
- **De Calendar a DocuNOVA:** quién aceptó, cada vez que se sincroniza. Las
  excusas se dejan en DocuNOVA, porque llevan motivo.
- Google avisa a cada persona según la configuración de su propio calendario.

# HANDOFF — DocuNOVA

Documento de traspaso. Estado al **12 de diciembre de 2026**, preparado para
continuar el desarrollo desde la nueva cuenta de Claude
(`desarrolloweb@cotecnova.edu.co`), separada de las actividades de Rectoría.

Arquitectura, comandos, esquema, roles y RLS: ver **[CLAUDE.md](CLAUDE.md)**.
Todo lo de este documento sale del código, las migraciones, `docs/` y el
historial de git; lo que no se pudo confirmar desde el repositorio está marcado
como **por verificar**.

---

## 1. Estado de la aplicación

DocuNOVA está desplegada en **Vercel + Supabase (Plan Free)**. Último merge en la
rama principal: PR #29 (29-sep-2026). La CI está en verde en la rama principal
y el workflow **Keepalive Supabase** termina en verde a diario (última ejecución
revisada: 12-dic-2026).

| Módulo                                                          | Ruta                                       | Estado                                                                                                          |
| --------------------------------------------------------------- | ------------------------------------------ | --------------------------------------------------------------------------------------------------------------- |
| Login Google (@cotecnova.edu.co) + 2FA TOTP obligatorio         | `/login`, `/mfa/enroll`, `/mfa/verify`     | ✅ Operativo                                                                                                    |
| Cuentas nuevas `pendiente` / pantalla de cuenta pendiente       | `/pendiente`                               | ✅ Operativo                                                                                                    |
| Caducidad de sesión a 8 h                                       | (global)                                   | ✅ En el servidor (proxy + `requireAuth`) y en el cliente — ⚠️ falta el time-box en Supabase (§2)               |
| Panel                                                           | `/dashboard`                               | ✅ Operativo (saludo, accesos y registros recientes)                                                            |
| Dependencias (oficinas productoras, responsables, carga Excel)  | `/dependencias`                            | ✅ Operativo                                                                                                    |
| TRD: Gestión TRD (árbol serie/subserie/tipo, flujo de revisión) | `/trd`                                     | ✅ Operativo; impresión en `/trd/imprimir`                                                                      |
| TRD: Fondo Documental                                           | `/trd` (pestaña)                           | ✅ Operativo; impresión en `/trd/fondo/imprimir`                                                                |
| Documentos (definición por serie/oficina, estados, carga Excel) | `/documentos`                              | ✅ Operativo                                                                                                    |
| Registros                                                       | `/registros`                               | ✅ Operativo                                                                                                    |
| Consulta (filtro proceso › dependencia › documento)             | `/consulta`                                | ✅ Operativo                                                                                                    |
| Memoria Corporativa (4 memorias, componentes, proceso, aprobación, detalle/edición) | `/memoria`             | ✅ Operativo (Storage); Drive institucional implementado, **activación por verificar** (§2)                     |
| Notificaciones internas (campanita + página)                    | `/notificaciones`                          | ✅ Operativo (solo internas; sin correo)                                                                        |
| Mi perfil                                                       | `/perfil`                                  | ✅ Editable por el usuario en la rama principal; versión de solo lectura en rama sin fusionar (§2)              |
| Configuración → Usuarios (activar, rol, pre-registro, Excel, "Ver como", restablecer 2FA) | `/configuracion`  | ✅ Operativo (superadmin/rector)                                                                                |
| Configuración → Estructura organizacional                       | `/configuracion`                           | ✅ Operativo (superadmin/rector)                                                                                |
| Configuración → Componentes Memoria Corporativa + prueba de Drive | `/configuracion`                         | ✅ Operativo (administrador+)                                                                                   |
| Configuración → Monitoreo Supabase + keepalive                  | `/configuracion`, `/api/keepalive`         | ✅ Operativo (superadmin/rector)                                                                                |
| Correspondencia, Reuniones                                      | —                                          | ⏳ Solo ítems deshabilitados en el menú ("próximamente"); sin spec ni código                                    |
| Expedientes, flujos de aprobación por pasos y firma electrónica | —                                          | ❌ Existieron en el esquema anterior y se **eliminaron** en el rediseño (`a0e5642`); no hay reemplazo           |

Últimos trabajos (más reciente primero): keepalive directo a Supabase (#29),
corrección de carga de Memoria y Prettier en todo el repo (#27–#28), detalle,
edición y carga a Drive en Memoria (0014), monitoreo de Supabase y keepalive
(0013, #25–#26), caducidad de sesión a 8 h (#23), restablecer 2FA (0012, #22),
Memoria Corporativa (0009–0011, #18–#20).

---

## 2. Pendientes

### Configuración (fuera del código)

- [ ] **Time-box de sesiones en Supabase**: Authentication → Sessions →
      _Time-box user sessions_ = `8 hours`, inactividad vacío. No lo aplica el
      repositorio (ver `docs/SEGURIDAD_SESIONES.md`).
- [ ] **Confirmar qué migraciones están aplicadas en producción** (se aplican a
      mano en el SQL Editor; no hay tabla de control). Comprobar al menos que
      existan `memoria_documentos.drive_file_id` (0014), las 8 funciones
      `monitor_*` (0013) y `admin_revoke_user_sessions` (0012).
- [ ] **Rama de producción en Vercel — por verificar.** `docs/DESPLIEGUE.md`
      (Paso 4) indica `claude/docunova-insforge-setup-8kju0g`, pero esa rama
      quedó en julio, antes del rediseño; los PR se fusionan en
      `claude/docunova-web-app-planning-r0mo4v`. Confirmar en Vercel → Settings
      → Git y corregir la guía.
- [ ] **Google Drive para Memoria — por verificar** si están cargadas en Vercel
      `GOOGLE_DRIVE_CLIENT_EMAIL`, `GOOGLE_DRIVE_PRIVATE_KEY`,
      `GOOGLE_DRIVE_FOLDER_ID` (y `GOOGLE_DRIVE_SUBJECT` si se usa delegación).
      Comprobar en Configuración → Componentes → _Probar conexión con Drive_.
- [ ] Confirmar que el cron interno `docunova-keepalive` (pg_cron) quedó
      programado; el latido principal es el de GitHub Actions.
- [ ] Revisar en Supabase → Auth que MFA TOTP siga habilitado y que Site URL /
      Redirect URLs apunten al dominio vigente de Vercel (dominio **por verificar**).
- [ ] Opcional: `KEEPALIVE_SECRET` en Vercel y GitHub para cerrar la ruta
      pública `/api/keepalive`.

### Código / deuda técnica

- [ ] **Ramas con trabajo sin fusionar** (decidir si se abre PR o se descartan):
  - `claude/gracious-planck-7x2iyp` — "Mi perfil" de solo lectura +
    migración `0015_perfil_solo_lectura.sql` (escritura de `perfiles` y
    `datos_personales` solo para admin de usuarios). CI en verde.
  - `claude/supabase-vercel-integration-g8j3x7` — `.mcp.json` con el servidor
    MCP de Supabase (`--project-ref=rwafpqfmhucpmgqauwyd`; ref **por verificar**).
  - `claude/docunova-project-skills-11hequ` — hook PostToolUse de lint+typecheck.
  - `claude/busy-pascal-oxr0cb` — arreglo de keepalive ya superado por #29
    (probablemente descartable).
- [ ] **Constitución vs. código**: `memory/constitution.md` y `AGENTS.md` dicen
      que el rol por defecto es `consulta`; el código usa `pendiente` (sin
      acceso). Actualizar los documentos.
- [ ] **Specs desactualizadas**: 003 (expedientes) y 004 (aprobación y firma)
      figuran como "Implementada" pero ese modelo se eliminó en el rediseño.
      Faltan specs para Memoria Corporativa (0009–0014), impersonación y
      restablecer 2FA. Las `tasks.md` 001–005 tienen casillas sin marcar.
- [ ] **`README.md` desactualizado**: cita `0001_init.sql`, el rol
      `super_admin` y la tabla `profiles` (hoy `perfiles.rol = 'superadmin'`).
- [ ] **Instalador no re-ejecutable del todo**: el bloque de limpieza de
      `scripts/build-installer.mjs` no borra `impersonacion_log`,
      `monitoreo_keepalive`, las funciones `monitor_*` ni
      `admin_revoke_user_sessions`; volver a correr `INSTALACION_COMPLETA.sql`
      sobre una base que ya tenga 0007 falla en `create table impersonacion_log`.
- [ ] `es_lector()` acepta un perfil activo con rol `pendiente` (la UI no le
      muestra módulos, pero la RLS le daría lectura). Evaluar excluirlo en SQL.
- [ ] `notificaciones_insert_lector` permite a cualquier lector crear
      notificaciones para cualquier destinatario. Evaluar moverlo a una función
      SECURITY DEFINER o a la service_role.
- [ ] El aislamiento por proceso (gestor ve solo su proceso) es filtro de la
      aplicación, no RLS.
- [ ] `supabase/tests/rls.sql` no corre en CI y menciona solo 0001–0005.
- [ ] `npm audit` reporta 24 vulnerabilidades (4 críticas) — revisar
      (`xlsx` 0.18.5 es una candidata conocida; por verificar).

### Migración a la nueva cuenta de Claude

- [ ] Conectar GitHub de la nueva cuenta y dar acceso a la app de Claude al
      repo `desarrolloweb-cotecnova/docunova`.
- [ ] Crear en la nueva cuenta un **entorno de Claude Code** (ver §4, "Entorno
      de Claude Code"): si se fusiona `.mcp.json`, variable
      `SUPABASE_ACCESS_TOKEN` (token nuevo, a nombre de la nueva cuenta) y red
      permitida a `api.supabase.com`; opcional `VERCEL_TOKEN` y
      `api.vercel.com`.
- [ ] Revocar los tokens antiguos asociados a la sesión de Rectoría una vez la
      nueva cuenta funcione.
- [ ] El hook `.claude/hooks/session-start.sh` ya instala dependencias con
      `npm ci` al abrir sesión; no requiere configuración.
- [ ] Nota: la cuenta `desarrolloweb@cotecnova.edu.co` es también el
      **superadmin de bootstrap** de la app (fijada en `handle_new_user` y
      `BOOTSTRAP_SUPERADMIN.sql`). Si cambia, hay que hacer una migración nueva.

---

## 3. Decisiones tomadas

| Decisión                                                                                                       | Motivo                                                                                                                                  |
| -------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| Next.js 16 (App Router) + Supabase + Vercel                                                                    | Server Actions permiten operaciones privilegiadas sin Edge Functions; RLS mantiene la regla junto a los datos.                           |
| SDD (`specs/`, `memory/constitution.md`) y arnés lint/typecheck/test/build en CI                               | Especificar antes de programar y bloquear regresiones automáticamente.                                                                 |
| Rediseño completo del esquema (`a0e5642`): árbol `unidades`, `series` autorreferente, documentos + registros   | El modelo de expedientes/firmas no encajaba con el enfoque pedido; se conservó intacto el login Google + MFA.                           |
| Rol por defecto `pendiente` e inactivo; solo `desarrolloweb@` nace superadmin activo                           | Nadie del dominio obtiene acceso solo por iniciar sesión con Google.                                                                    |
| Pre-registro (`usuarios_semilla`) y carga masiva por Excel                                                     | El perfil queda completo y con rol desde el primer ingreso.                                                                             |
| Cédula en `datos_personales`, tabla aparte                                                                     | Habeas data (Ley 1581/2012): se oculta de los listados generales con RLS.                                                               |
| Trigger anti-escalada en `perfiles`                                                                            | Un usuario puede editar su nombre, pero no su rol, estado ni unidad.                                                                    |
| Aprobar/rechazar TRD solo aprobador (trigger), enviar a revisión también gestor (0008)                         | El gestor elabora, el administrador+ aprueba; antes el envío fallaba por RLS.                                                           |
| Upsert de documentos por `(oficina_id, codigo)` (0005)                                                         | Re-importar el Excel actualiza en vez de duplicar.                                                                                      |
| Notificaciones solo internas                                                                                   | La notificación por correo es una decisión diferida en la constitución.                                                                 |
| Impersonación "Ver como" con marcador HMAC y auditoría                                                         | Verificar lo que ve cada rol sin pedir credenciales; la omisión de MFA solo vale con marcador firmado con la service_role.                |
| Restablecer 2FA borra factores **y** revoca sesiones (0012)                                                    | Las sesiones abiertas seguían en aal2; `auth.admin.signOut()` no acepta un `userId`.                                                    |
| Sesión con tope absoluto de 8 h desde `last_sign_in_at`                                                        | Obliga a re-autenticarse cada día sin expulsar por inactividad. Mismo valor en CampusNOVA, CrediNOVA y ParkiNOVA.                       |
| Memoria Corporativa: carga `pendiente` por gestor, publicación por aprobador; público/privado                  | Control de calidad antes de publicar; documentos internos solo para gestor+.                                                            |
| Solo aprobadores borran documentos de Memoria (0010)                                                           | Evitar que el autor elimine evidencia.                                                                                                  |
| Subida directa del navegador a Storage/Drive (URL firmada / sesión reanudable)                                 | Next limita el cuerpo de una Server Action a 1 MB y Vercel a 4,5 MB; el límite del módulo es 25 MB.                                     |
| Drive institucional opcional con cuenta de servicio; columnas excluyentes `archivo_ruta` / `drive_file_id`     | Conservar lo ya cargado en Storage y activar Drive sin migrar datos; sin contraseñas de personas.                                       |
| Keepalive diario por GitHub Actions directo a la API de Supabase (+ pg_cron cada 3 días de respaldo)           | Plan Free pausa a los 7 días; el latido por Vercel falló 16 veces por URL inexistente y el proyecto llegó a pausarse.                   |
| Métricas y latido por funciones `monitor_*` solo para service_role                                             | No exponer estadísticas internas al navegador.                                                                                          |
| Rama principal `claude/docunova-web-app-planning-r0mo4v` (sin `main`)                                          | Así quedó desde el inicio del proyecto con Claude Code (por verificar si se desea renombrar).                                           |

---

## 4. Variables de entorno (solo nombres)

### Frontend (Vercel → Environment Variables y `.env.local`)

| Variable                           | Uso                                                                 |
| ---------------------------------- | ------------------------------------------------------------------- |
| `NEXT_PUBLIC_SUPABASE_URL`         | URL del proyecto Supabase (también la usa el servidor)              |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY`    | Clave pública anon                                                  |
| `NEXT_PUBLIC_ALLOWED_EMAIL_DOMAIN` | (Opcional) dominio permitido; por defecto `cotecnova.edu.co`        |

### Servidor (Vercel; no hay Edge Functions)

| Variable                    | Uso                                                                                         |
| --------------------------- | ------------------------------------------------------------------------------------------- |
| `SUPABASE_SERVICE_ROLE_KEY` | Impersonación (y firma HMAC del marcador), restablecer 2FA, monitoreo, `/api/keepalive`     |
| `KEEPALIVE_SECRET`          | (Opcional) protege `/api/keepalive`                                                         |
| `GOOGLE_DRIVE_CLIENT_EMAIL` | (Opcional) cuenta de servicio de Drive                                                      |
| `GOOGLE_DRIVE_PRIVATE_KEY`  | (Opcional) clave privada de la cuenta de servicio                                           |
| `GOOGLE_DRIVE_FOLDER_ID`    | (Opcional) carpeta destino de Memoria Corporativa                                           |
| `GOOGLE_DRIVE_SUBJECT`      | (Opcional) usuario a suplantar con delegación de dominio                                    |

### GitHub Actions (Settings → Secrets → Actions, workflow `keepalive.yml`)

| Variable                    | Uso                                                       |
| --------------------------- | --------------------------------------------------------- |
| `SUPABASE_URL`              | URL del proyecto para llamar a `rpc/monitor_keepalive`    |
| `SUPABASE_SERVICE_ROLE_KEY` | Autoriza el latido                                        |
| `KEEPALIVE_URL`             | (Opcional) URL de `/api/keepalive` en Vercel              |
| `KEEPALIVE_SECRET`          | (Opcional) mismo valor que en Vercel                      |

La CI (`ci.yml`) usa valores de marcador de posición; no necesita secretos.

### Auth (Supabase → Authentication → Providers → Google)

| Variable                                                       | Uso                                                       |
| -------------------------------------------------------------- | --------------------------------------------------------- |
| Client ID y Client Secret de Google                            | OAuth (Google Cloud Console); se pegan en el panel        |
| `SUPABASE_AUTH_GOOGLE_CLIENT_ID`, `SUPABASE_AUTH_GOOGLE_SECRET` | Solo para la CLI local (`supabase/config.toml`)           |

### Entorno de Claude Code

| Variable                | Uso                                                                                         |
| ----------------------- | ------------------------------------------------------------------------------------------- |
| `SUPABASE_ACCESS_TOKEN` | Servidor MCP de Supabase, solo si se fusiona `.mcp.json` (rama sin fusionar, §2)            |
| `VERCEL_TOKEN`          | (Opcional, por verificar) revisar despliegues desde Claude; no lo usa ningún archivo del repo |
| `PW_CHROMIUM_PATH`      | Ruta del Chromium preinstalado para `npm run test:e2e` (`/opt/pw-browsers/chromium`)        |

---

## 5. Ecosistema NOVA

DocuNOVA comparte políticas (2FA, sesión de 8 h, cuentas pendientes) con
CampusNOVA, CrediNOVA, ParkiNOVA y GestiNOVA. Cada uno vive en su propio
repositorio y tiene su propio `HANDOFF.md`; el estado de la **migración de
GestiNOVA** se documenta en el repositorio de GestiNOVA, no aquí.

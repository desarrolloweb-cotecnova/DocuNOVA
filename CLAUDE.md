@AGENTS.md

# CLAUDE.md — DocuNOVA

Guía para Claude Code (y para cualquier desarrollador) que trabaje en este
repositorio. Léela antes de tocar código o base de datos. El estado del
proyecto (qué está hecho, qué falta, decisiones) está en **[HANDOFF.md](HANDOFF.md)**.
Las reglas de `AGENTS.md` (importado arriba: Next.js 16 y ahorro de tokens)
siguen vigentes.

DocuNOVA es el **Sistema de Gestión de Documentos Electrónicos de Archivo
(SGDEA)** de **COTECNOVA**: estructura organizacional, dependencias, Tablas de
Retención Documental (TRD), documentos y registros, Memoria Corporativa y
notificaciones, conforme a la normativa archivística colombiana (Ley 594 de
2000, TRD y lineamientos del AGN).

Idioma: **todo en español** — interfaz, comentarios, mensajes de commit,
migraciones y documentación.

---

## 1. Arquitectura

```
Navegador
   │  cookies de sesión de Supabase (@supabase/ssr)
   ▼
Next.js 16 en Vercel (App Router, src/)
   ├─ src/proxy.ts          ← "middleware" de Next 16: sesión, dominio, caducidad 8 h
   ├─ Server Components     ← leen con el cliente de servidor (JWT del usuario → RLS)
   ├─ Server Actions        ← escriben con el JWT del usuario (RLS) y, solo para
   │                          operaciones privilegiadas, con la service_role
   └─ Route handlers        ← plantillas Excel, descarga de Memoria, /api/keepalive
   ▼
Supabase (Plan Free; project-ref por verificar, ver HANDOFF.md)
   ├─ Postgres + RLS  ← toda la autorización real vive aquí
   ├─ Auth (Google OAuth @cotecnova.edu.co + MFA TOTP nativo, aal2)
   └─ Storage (bucket privado `memoria`)
Google Drive institucional (opcional) — archivos de Memoria Corporativa (docs/DRIVE.md)
GitHub Actions — CI (lint/typecheck/test/build/e2e) y keepalive diario de Supabase
```

- **Sí hay backend propio**, pero es el servidor de Next.js (Server Actions y
  route handlers), no Edge Functions. Las comprobaciones de rol de la UI y de
  las acciones (`requireCapacidad`) son una primera barrera; **la barrera real
  es RLS**.
- La `service_role` solo se usa en el servidor (`src/lib/supabase/admin.ts`)
  para: impersonación ("Ver como"), restablecer 2FA (borrar factores + revocar
  sesiones), métricas de monitoreo y el latido keepalive.
- **No hay Edge Functions** (no existe `supabase/functions/`).
- Origen: hubo un esquema anterior (expedientes, firmas, aprobaciones por pasos)
  que se reemplazó por completo en el commit `a0e5642` ("rediseño completo").
  Las specs 003 y 004 aún describen ese modelo antiguo (ver HANDOFF.md).

### Stack

| Capa                  | Tecnología                                                                      |
| --------------------- | ------------------------------------------------------------------------------- |
| Framework             | Next.js **16.2.10** (App Router, `src/`), React 19.2, TypeScript 5              |
| Estilos / UI          | Tailwind CSS v4, shadcn/ui (Radix), `lucide-react`                              |
| Supabase              | `@supabase/ssr` 0.7 + `@supabase/supabase-js` 2                                 |
| Excel                 | `xlsx` (plantillas y carga masiva)                                              |
| Pruebas               | Vitest + Testing Library (unitarias), Playwright (e2e de humo)                  |
| Calidad               | ESLint 9 (`eslint-config-next`), Prettier (+ plugin Tailwind), `tsc --noEmit`   |
| Hosting               | Vercel (deploy automático desde GitHub)                                         |
| Paquetes              | **npm** (`package-lock.json`), Node.js ≥ 20 (CI usa 20)                         |

### Servicios externos

| Servicio                    | Para qué                                                                   |
| --------------------------- | -------------------------------------------------------------------------- |
| Supabase                    | Postgres + RLS, Auth (Google + TOTP), Storage (`memoria`)                  |
| Google Cloud (OAuth)        | Proveedor Google de Supabase Auth                                          |
| Google Drive API (opcional) | Cuenta de servicio que guarda archivos de Memoria en el Drive institucional |
| Vercel                      | Hosting del frontend/servidor Next.js                                      |
| GitHub Actions              | CI y cron `Keepalive Supabase` (evita la pausa del Plan Free)              |

### Estructura de carpetas

```
src/
├── proxy.ts                    # Sesión, dominio permitido, caducidad 8 h, redirecciones
├── app/
│   ├── login/, mfa/enroll, mfa/verify, pendiente/   # Acceso, 2FA y "cuenta pendiente"
│   ├── auth/callback, auth/signout                  # OAuth y cierre de sesión (?reason=…)
│   ├── api/keepalive/route.ts                       # Latido público (opcional KEEPALIVE_SECRET)
│   ├── trd/imprimir, trd/fondo/imprimir             # Vistas imprimibles (PDF del navegador)
│   └── (app)/                  # Área privada: requireAuth() + perfil activo
│       ├── dashboard/          # Panel
│       ├── dependencias/       # Oficinas productoras + responsables + carga Excel
│       ├── trd/                # Gestión TRD (árbol serie/subserie/tipo) y Fondo Documental
│       ├── documentos/         # Definición de documentos por serie/oficina + carga Excel
│       ├── registros/          # Registros creados a partir de documentos
│       ├── consulta/           # Búsqueda de registros (proceso › dependencia › documento)
│       ├── memoria/            # Memoria Corporativa (carga, aprobación, descarga)
│       ├── configuracion/      # Usuarios, Estructura, Componentes Memoria, Monitoreo Supabase
│       ├── notificaciones/, perfil/
│       └── layout.tsx          # Shell (sidebar, topbar, vigilante de sesión)
├── components/                 # Componentes de pantalla; ui/ = shadcn/ui
├── lib/
│   ├── auth/                   # guard (requireAuth), roles-server (requireCapacidad),
│   │                           # session-policy (8 h), impersonacion, domain, activation
│   ├── supabase/               # client, server, proxy, admin (service_role), env
│   ├── roles.ts, navigation.ts # Roles, capacidades y módulos visibles por rol
│   ├── drive.ts, monitoreo.ts, excel.ts, plantillas.ts, importacion.ts, tipos.ts …
├── services/                   # Acceso a datos por módulo (consultas Supabase)
supabase/
├── migrations/                 # 0001…0014 — fuente de verdad del esquema
├── INSTALACION_COMPLETA.sql    # Instalador consolidado (generado, BORRA y recrea)
├── BOOTSTRAP_SUPERADMIN.sql    # Activa desarrolloweb@ como superadmin si ya existía
├── tests/rls.sql               # Verificación manual de RLS (no corre en CI)
└── config.toml                 # Config de la CLI local
specs/                          # SDD: 001…006 (spec/plan/tasks)
memory/constitution.md          # Principios del proyecto (SDD)
docs/                           # DESPLIEGUE.md, DRIVE.md, SEGURIDAD_SESIONES.md
scripts/build-installer.mjs     # Genera INSTALACION_COMPLETA.sql
tests/e2e/                      # Playwright (humo)
.github/workflows/              # ci.yml, keepalive.yml
.claude/                        # Hook SessionStart (npm ci + aviso de .env.local)
```

---

## 2. Comandos (desarrollo local)

Requisitos: **Node.js ≥ 20** y **npm**.

```bash
npm install
```

```bash
cp .env.example .env.local
```

Rellena `.env.local` con los valores reales (nombres en HANDOFF.md §4).

```bash
npm run dev
```

Abre <http://localhost:3000>.

Arnés de calidad (todo cambio debe pasar los cuatro primeros; la CI además
ejecuta `format:check` y e2e):

```bash
npm run format:check
```

```bash
npm run lint
```

```bash
npm run typecheck
```

```bash
npm run test
```

```bash
npm run build
```

```bash
npm run test:e2e
```

En un entorno de Claude Code en la nube, con el Chromium preinstalado:

```bash
PW_CHROMIUM_PATH=/opt/pw-browsers/chromium npm run test:e2e
```

Formatear todo con Prettier:

```bash
npm run format
```

Regenerar el instalador consolidado tras añadir una migración:

```bash
npm run db:installer
```

### Migraciones

Se aplican **pegándolas en Supabase → SQL Editor** (no hay `supabase db push`
configurado ni tabla de control de versiones). En una base nueva puede usarse
`supabase/INSTALACION_COMPLETA.sql`, que **borra** todas las tablas de DocuNOVA
y las recrea con la semilla: **nunca ejecutarlo sobre producción con datos**.

Verificación de RLS (manual, tras aplicar migraciones):

```bash
psql "$DATABASE_URL" -f supabase/tests/rls.sql
```

---

## 3. Convenciones

### Código

- TypeScript estricto, componentes funcionales. Alias `@/` → `src/`.
- Next.js 16: `proxy.ts` (no `middleware.ts`), `cookies()`/`headers()` son
  async, `params`/`searchParams` son Promises. Consultar
  `node_modules/next/dist/docs/` antes de usar una API.
- Lecturas en `src/services/<modulo>.ts`; escrituras en Server Actions
  `src/app/(app)/<modulo>/actions.ts`, protegidas con
  `requireCapacidad(<helper de roles.ts>)` y `revalidatePath`.
- Roles y capacidades **solo** en `src/lib/roles.ts` (`gestionaUsuarios`,
  `apruebaTRD`, `elabora`, `creaRegistros`, `esLector`, `puedeVerModulo`);
  deben reflejar las funciones SQL equivalentes.
- Nuevo módulo: carpeta en `src/app/(app)/`, ítem en `NAV_ITEMS` y título en
  `PAGE_TITLES` (`src/lib/navigation.ts`), y ruta en `MODULOS_POR_ROL`
  (`src/lib/roles.ts`).
- `createAdminClient()` (service_role) solo en código de servidor y solo para
  lo que RLS no permite; nunca importarlo desde componentes de cliente.
- Archivos que superan 1 MB no pasan por Server Actions (límite de Next; 4,5 MB
  en Vercel): el navegador sube directo a Storage/Drive (ver `memoria/actions.ts`).
- Prettier es obligatorio (la CI falla con `format:check`), incluido Markdown.
- Pruebas unitarias junto al código (`*.test.ts`) para la lógica pura
  (roles, sesión, dominio, drive, monitoreo, memoria-campos).

### Base de datos

- Cada cambio de esquema = **nuevo archivo**
  `supabase/migrations/00NN_descripcion.sql` (cuatro dígitos; la última en la
  rama principal es `0014`; existe una `0015` en una rama sin fusionar, ver
  HANDOFF.md). Nunca editar una migración ya aplicada.
- Encabezado de comentario: problema, decisión y dependencias.
- Preferir idempotencia (`if not exists`, `drop policy if exists` + `create policy`);
  las migraciones 0001–0011 **no** son idempotentes.
- Toda tabla nueva: `enable row level security` + políticas explícitas usando
  los helpers (`es_lector()`, `puede_elaborar()`, …) + `grant` a `authenticated`.
- Funciones `security definer`: `set search_path = public` y `revoke`/`grant`
  explícitos cuando sean solo para `service_role`.
- Tras añadir una migración: `npm run db:installer` y, si crea tablas, funciones
  o tipos nuevos, añadirlos al bloque de limpieza de `scripts/build-installer.mjs`.
- Nombres de tablas y columnas en español, `snake_case`; marcas de tiempo
  `creado_en` / `actualizado_en` (trigger `tocar_actualizado`).

### Git

- Conventional Commits en español: `feat(modulo): …`, `fix(modulo): …`,
  `docs: …`, `chore: …`.
- Trabajo en ramas `claude/<tema>` → Pull Request → merge a la rama principal.
  **No existe `main`:** la rama por defecto es
  `claude/docunova-web-app-planning-r0mo4v` (base de todos los PR).
- **Nunca** subir `.env.local` ni secretos (`.env*` está en `.gitignore`,
  salvo `.env.example`).

---

## 4. Estructura de la base de datos

Esquema `public` de Postgres (Supabase). Fuente de verdad: `supabase/migrations/`.

### Organización y usuarios (0001)

| Tabla                  | Columnas clave / propósito                                                                                                                                                                 |
| ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `unidades`             | Árbol eje › macroproceso › proceso: `id`, `tipo tipo_unidad`, `codigo` (único), `nombre`, `padre_id`, `activo`. Check: un eje no tiene padre; los demás sí.                                |
| `oficinas`             | Dependencias productoras: `unidad_id` (proceso), `codigo` (único), `nombre`, `ubicacion_fisica`, `ubicacion_digital`, `activo`.                                                           |
| `perfiles`             | 1:1 con `auth.users` (PK `usuario_id`, CASCADE): `email`, `nombre_completo`, `titulo_cargo`, `supervisor_id`, `es_responsable`, `activo` (def. `false`), `rol` (def. `pendiente`), `unidad_id`, `foto_url`. |
| `datos_personales`     | Cédula aparte (Ley 1581/2012): `usuario_id`, `numero_documento`.                                                                                                                           |
| `responsables_oficina` | N:M perfiles↔oficinas: `oficina_id`, `usuario_id`, `es_principal` (máx. uno por oficina).                                                                                                  |
| `usuarios_semilla`     | Pre-registro por `email` (PK): `nombre`, `numero_documento`, `rol`, `unidad_id`, `oficina_id`, `notas`.                                                                                     |

### TRD (0002, 0008)

| Tabla              | Columnas clave / propósito                                                                                                                                                                                                                    |
| ------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `series`           | Árbol serie › subserie › tipo por oficina: `oficina_id`, `padre_id` (CASCADE), `codigo`, `nombre`, `nivel`, `soporte_fisico`, `soporte_digital`, `anios_gestion`, `anios_central`, `disp_conservacion`, `disp_seleccion`, `disp_eliminacion`, `disp_digital`, `procedimiento`, `estado_aprobacion`, `version`. Único `(oficina_id, codigo, nivel)`. |
| `aprobaciones_trd` | Bitácora append-only por oficina: `oficina_id`, `estado`, `usuario_id`, `comentario`.                                                                                                                                                         |

### Documentos y registros (0003, 0005)

| Tabla        | Columnas clave / propósito                                                                                                                                                                  |
| ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `documentos` | Definición/plantilla: `serie_id`, `oficina_id`, `codigo`, `nombre`, `tipo`, `es_publico`, `estado`, `url_plantilla`, `requiere_descarga`, `creado_por`. Único `(oficina_id, codigo)` (0005, para el upsert de la carga masiva). |
| `registros`  | Instancias creadas por usuarios: `documento_id` (CASCADE), `usuario_id`, `oficina_id`, `url_archivo`, `datos_formulario jsonb`, `estado`.                                                   |

### Notificaciones y auditoría (0006, 0007)

| Tabla               | Columnas clave / propósito                                                                                                       |
| ------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| `notificaciones`    | `destinatario`, `tipo`, `asunto`, `mensaje`, `entidad_tipo`, `entidad_id`, `leida`. Las emiten las Server Actions (`notificaciones-server.ts`). |
| `impersonacion_log` | Auditoría de "Ver como": `actor_id`, `actor_email`, `objetivo_id`, `objetivo_email`, `accion` (`inicio`/`fin`). Inserta la service_role. |

### Memoria Corporativa (0009, 0010, 0011, 0014)

| Tabla                 | Columnas clave / propósito                                                                                                                                                                                                                                                       |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `memoria_documentos`  | `categoria`, `titulo`, `descripcion`, `archivo_ruta` (bucket, único), `archivo_nombre`, `archivo_tipo`, `archivo_tamano`, `visibilidad`, `estado`, `comentario_revision`, `cargado_por`, `aprobado_por`, `componente_id` (0010), `unidad_id` = proceso (0011), `drive_file_id`, `drive_enlace` (0014). Check `num_nonnulls(archivo_ruta, drive_file_id) = 1`. Límite de archivo: 25 MB (app). |
| `memoria_componentes` | Subcategorías por memoria: `categoria`, `nombre`, `orden`, `activo`. Único `(categoria, nombre)`; semilla de 23 componentes.                                                                                                                                                      |
| `storage.buckets`     | Bucket privado `memoria`.                                                                                                                                                                                                                                                        |

### Monitoreo (0013)

| Tabla                 | Columnas clave / propósito                                                                       |
| --------------------- | ------------------------------------------------------------------------------------------------ |
| `monitoreo_keepalive` | Fila única (`id = 1`): `ultimo_latido`, `origen`, `total_latidos`. RLS sin políticas (solo service_role). |

### Enums

| Enum                  | Valores                                                                                                                                     |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `rol_usuario`         | `superadmin`, `rector`, `administrador`, `gestor`, `colaborador`, `consulta`, `pendiente`                                                   |
| `tipo_unidad`         | `eje`, `macroproceso`, `proceso`                                                                                                            |
| `nivel_serie`         | `serie`, `subserie`, `tipo`                                                                                                                 |
| `estado_trd`          | `borrador`, `en_revision`, `aprobado`, `rechazado`                                                                                          |
| `tipo_documento`      | `ruta_cargue`, `diligenciable`                                                                                                              |
| `estado_documento`    | `borrador`, `activo`, `archivado`                                                                                                           |
| `estado_registro`     | `borrador`, `completado`, `anulado`                                                                                                         |
| `tipo_notificacion`   | `trd_enviada_revision`, `trd_aprobada`, `trd_rechazada`, `documento_activado`, `documento_archivado`, `registro_completado`, `registro_anulado` |
| `categoria_memoria`   | `historica`, `gobierno`, `activa`, `banco_proyectos`                                                                                        |
| `visibilidad_memoria` | `publico`, `privado`                                                                                                                        |
| `estado_memoria`      | `pendiente`, `publicado`, `rechazado`                                                                                                       |

### Funciones

| Función                                          | Uso                                                                                                    |
| ------------------------------------------------ | ------------------------------------------------------------------------------------------------------ |
| `rol_actual()`                                   | SECURITY DEFINER. Rol del usuario **solo si `activo`**; inactivo o sin perfil → `NULL`.               |
| `es_admin_usuarios()`                            | `superadmin`, `rector`.                                                                                |
| `puede_aprobar_trd()`                            | `superadmin`, `rector`, `administrador`.                                                               |
| `puede_elaborar()`                               | anteriores + `gestor`.                                                                                 |
| `puede_crear_registros()`                        | anteriores + `colaborador`.                                                                            |
| `es_lector()`                                    | cualquier rol activo (`rol_actual() is not null`). Ojo: `pendiente` activo también pasa (ver HANDOFF). |
| `tocar_actualizado()`                            | Trigger genérico de `actualizado_en`.                                                                  |
| `admin_revoke_user_sessions(uuid)`               | Borra `auth.sessions` del usuario. Solo `service_role` (0012).                                         |
| `monitor_get_db_size()`, `monitor_get_table_sizes()`, `monitor_get_active_connections()`, `monitor_get_auth_users_count()`, `monitor_get_storage_stats()`, `monitor_get_buckets()` | Métricas del módulo Monitoreo. Solo `service_role` (0013). |
| `monitor_keepalive(p_origen text)`, `monitor_keepalive_estado()` | Registra/lee el latido. Solo `service_role`.                                           |

### Triggers

| Trigger                                                                                                         | Tabla                                    | Función / efecto                                                                                                                                                 |
| --------------------------------------------------------------------------------------------------------------- | ---------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `on_auth_user_created`                                                                                          | `auth.users`                             | `handle_new_user()`: crea el perfil `pendiente`/inactivo; `desarrolloweb@cotecnova.edu.co` nace `superadmin` activo; si hay `usuarios_semilla`, toma rol/unidad/nombre/cédula y activa si el rol ≠ `pendiente`. |
| `perfiles_proteger_before_update`                                                                               | `perfiles`                               | `proteger_privilegios_perfil()`: si no es admin de usuarios, conserva `rol`, `activo`, `unidad_id`, `es_responsable`.                                           |
| `series_proteger_estado_before_update`                                                                          | `series`                                 | `proteger_estado_trd()`: solo un aprobador pasa a `aprobado`/`rechazado`.                                                                                        |
| `series_tocar_…`, `documentos_tocar_…`, `registros_tocar_…`, `memoria_documentos_tocar_…`, `memoria_componentes_tocar_…` | respectivas                              | `tocar_actualizado()`.                                                                                                                                           |

Cron interno (0013, si `pg_cron` está disponible): job `docunova-keepalive`,
`0 6 */3 * *`, ejecuta `monitor_keepalive('cron-bd')`. Por verificar si quedó
programado en producción.

### Edge Functions

**No hay.** Las operaciones privilegiadas viven en Server Actions de Next.js
con `createAdminClient()`:

| Acción (archivo)                                                     | Qué hace                                               | Quién puede               |
| -------------------------------------------------------------------- | ------------------------------------------------------ | ------------------------- |
| `iniciarImpersonacion` / `detenerImpersonacion` (`configuracion/actions.ts`) | "Ver como" otro usuario; registra en `impersonacion_log` | superadmin, rector        |
| `restablecerMfa` (`configuracion/actions.ts`)                        | Borra factores TOTP y revoca sesiones                  | superadmin, rector        |
| `consultarMetricas` / `latirAhora` (`configuracion/monitoreo-actions.ts`) | Métricas y latido manual                           | superadmin, rector (pestaña Monitoreo) |
| `GET /api/keepalive` (`app/api/keepalive/route.ts`)                  | Latido desde cron externo                              | público o con `KEEPALIVE_SECRET` |

---

## 5. Roles

Enum `rol_usuario`. Constantes y capacidades en `src/lib/roles.ts`.

| Rol             | Alcance                                                                                                                    | Módulos visibles                                                  |
| --------------- | -------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| `superadmin`    | Todo. Único que nace activo (`desarrolloweb@cotecnova.edu.co`).                                                            | Todos                                                             |
| `rector`        | Igual que superadmin en capacidades.                                                                                       | Todos                                                             |
| `administrador` | Aprueba TRD, publica Memoria, gestiona dependencias y componentes. No gestiona usuarios (la RLS le permite editar `unidades`, pero la pestaña Estructura solo se muestra a superadmin/rector).                       | Todos; en Configuración solo la pestaña Componentes               |
| `gestor`        | Elabora TRD y documentos, envía a revisión, carga Memoria. No aprueba. En TRD/Documentos ve solo su proceso (filtro de app). | Panel, TRD, Documentos, Registros, Consulta, Memoria              |
| `colaborador`   | Crea registros.                                                                                                            | Panel, Registros, Consulta, Memoria                               |
| `consulta`      | Solo lectura.                                                                                                              | Panel, Consulta, Memoria                                          |
| `pendiente`     | Rol por defecto de cuentas nuevas; sin acceso.                                                                             | Ninguno (pantalla `/pendiente`)                                   |

Reglas de cuenta:

- Toda cuenta nueva entra **`pendiente` e inactiva** salvo pre-registro en
  `usuarios_semilla` con rol asignado. Un superadmin/rector la activa en
  *Configuración → Usuarios*.
- Login solo con Google y dominio `@cotecnova.edu.co`
  (`NEXT_PUBLIC_ALLOWED_EMAIL_DOMAIN`), validado en `proxy.ts` y `requireAuth()`.
- **2FA TOTP obligatorio** (aal2) en `requireAuth()`; excepción: sesión
  impersonada con marcador HMAC válido.
- **Sesión con tope absoluto de 8 h** desde `last_sign_in_at`
  (`src/lib/auth/session-policy.ts`), ver `docs/SEGURIDAD_SESIONES.md`.

---

## 6. Políticas de seguridad (RLS)

RLS activa en todas las tablas de `public`. Todas las políticas son para el rol
`authenticated`; **`anon` no tiene acceso a ninguna tabla**. "Lector" =
`es_lector()`; "elabora" = `puede_elaborar()`; "aprobador" =
`puede_aprobar_trd()`; "admin usuarios" = `es_admin_usuarios()`.

| Tabla                  | SELECT                                                                                                           | INSERT                                                        | UPDATE                                                              | DELETE                     |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------- | -------------------------- |
| `perfiles`             | propio o aprobador                                                                                               | — (lo crea el trigger)                                        | propio o admin usuarios (el trigger protege rol/activo/unidad)       | — (CASCADE desde auth)     |
| `datos_personales`     | propio o admin usuarios                                                                                          | propio o admin usuarios                                       | propio o admin usuarios                                             | propio o admin usuarios    |
| `usuarios_semilla`     | admin usuarios                                                                                                   | admin usuarios                                                | admin usuarios                                                      | admin usuarios             |
| `unidades`             | lector                                                                                                           | aprobador                                                     | aprobador                                                           | aprobador                  |
| `oficinas`             | lector                                                                                                           | aprobador                                                     | aprobador                                                           | aprobador                  |
| `responsables_oficina` | lector                                                                                                           | aprobador                                                     | aprobador                                                           | aprobador                  |
| `series`               | lector                                                                                                           | elabora                                                       | elabora (aprobar/rechazar: solo aprobador, por trigger)             | aprobador                  |
| `aprobaciones_trd`     | lector                                                                                                           | aprobador, o elabora con `estado = 'en_revision'` (0008)      | —                                                                   | —                          |
| `documentos`           | `es_publico` o lector                                                                                            | elabora                                                       | elabora                                                             | aprobador                  |
| `registros`            | autor o aprobador                                                                                                | `puede_crear_registros()` y autor = `auth.uid()`              | autor o aprobador                                                   | aprobador                  |
| `notificaciones`       | destinatario o admin usuarios                                                                                    | lector (para cualquier destinatario)                          | destinatario                                                        | admin usuarios             |
| `impersonacion_log`    | admin usuarios                                                                                                   | — (service_role)                                              | —                                                                   | —                          |
| `memoria_documentos`   | publicado+público: lector; publicado+privado: elabora; no publicado: autor o aprobador                            | elabora, autor = `auth.uid()`, `estado = 'pendiente'`         | aprobador, o autor mientras no esté publicado                       | aprobador (0010)           |
| `memoria_componentes`  | lector                                                                                                           | aprobador                                                     | aprobador                                                           | aprobador                  |
| `monitoreo_keepalive`  | — (service_role)                                                                                                 | —                                                             | —                                                                   | —                          |
| `storage.objects` (`memoria`) | mismo criterio que `memoria_documentos`, resuelto por `archivo_ruta`                                       | elabora                                                       | elabora                                                             | elabora                    |

Reglas para cambios de seguridad:

1. Toda regla nueva va en RLS; `requireCapacidad` y `puedeVerModulo` son UX y
   defensa en profundidad, no la barrera.
2. Un UPDATE bloqueado por RLS no da error: afecta **0 filas**. Si "no se
   guarda", revisar primero las políticas (caso de la 0008).
3. La `service_role` nunca llega al navegador ni lleva prefijo `NEXT_PUBLIC_`.
4. Funciones SECURITY DEFINER: `set search_path = public` y permisos explícitos.
5. La visibilidad por proceso (gestor solo ve su proceso en TRD/Documentos) es
   un **filtro de la aplicación**, no RLS: a nivel de base, cualquier lector
   puede leer todas las `series`, `oficinas` y `documentos`.
6. Las tablas, funciones y políticas listadas se verificaron contra
   `supabase/migrations/`. Que estén aplicadas en producción está **por
   verificar** (ver HANDOFF.md).

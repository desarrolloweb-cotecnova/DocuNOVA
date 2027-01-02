import { createSign } from "node:crypto";

/**
 * Integración con Google Drive para el módulo de Memoria Corporativa.
 *
 * Los archivos se guardan en una carpeta del Drive institucional
 * (docunova@cotecnova.edu.co). La app nunca ve la contraseña de la cuenta: usa
 * una autorización OAuth de docunova o una cuenta de servicio de Google Cloud.
 *
 * Dos formas de autenticarse (ver docs/DRIVE.md); basta una:
 *
 * A) Autorización OAuth de la cuenta docunova (no requiere administrador):
 *   GOOGLE_DRIVE_OAUTH_CLIENT_ID      ID de cliente OAuth (tipo "App de escritorio")
 *   GOOGLE_DRIVE_OAUTH_CLIENT_SECRET  secreto de ese cliente
 *   GOOGLE_DRIVE_REFRESH_TOKEN        token de actualización obtenido una vez con
 *                                     `node scripts/drive-autorizar.mjs`
 *
 * B) Cuenta de servicio (requiere unidad compartida o delegación de dominio):
 *   GOOGLE_DRIVE_CLIENT_EMAIL  correo de la cuenta de servicio
 *   GOOGLE_DRIVE_PRIVATE_KEY   clave privada PEM de la cuenta de servicio
 *   GOOGLE_DRIVE_SUBJECT       (opcional) usuario a suplantar con delegación
 *
 * En ambos casos:
 *   GOOGLE_DRIVE_FOLDER_ID     ID de la carpeta destino en Drive
 *
 * Si A tiene sus tres variables se usa A. Sin credenciales o sin carpeta,
 * `driveConfigurado()` devuelve false y Memoria sigue en Supabase Storage.
 */

const TOKEN_URL = "https://oauth2.googleapis.com/token";
const SCOPE = "https://www.googleapis.com/auth/drive";
const API = "https://www.googleapis.com/drive/v3";
const UPLOAD_API = "https://www.googleapis.com/upload/drive/v3";

export type DriveArchivo = {
  id: string;
  name: string;
  mimeType: string | null;
  size: number | null;
  webViewLink: string | null;
  parents: string[];
  /** SHA-256 del contenido calculado por Drive (base del hash de la firma). */
  sha256: string | null;
  /** Está en la papelera, o dentro de una carpeta que lo está. */
  enPapelera: boolean;
};

type Credenciales =
  | {
      modo: "oauth";
      clientId: string;
      clientSecret: string;
      refreshToken: string;
    }
  | {
      modo: "cuenta_servicio";
      clientEmail: string;
      privateKey: string;
      subject: string | null;
    };
type Config = { folderId: string } & Credenciales;

function leerConfig(): Config | null {
  const folderId = process.env.GOOGLE_DRIVE_FOLDER_ID?.trim();
  const credenciales = leerCredenciales();
  return folderId && credenciales ? { folderId, ...credenciales } : null;
}

/** Credenciales de Google, compartidas por Drive y Calendar. */
function leerCredenciales(): Credenciales | null {
  const clientId = process.env.GOOGLE_DRIVE_OAUTH_CLIENT_ID?.trim();
  const clientSecret = process.env.GOOGLE_DRIVE_OAUTH_CLIENT_SECRET?.trim();
  const refreshToken = process.env.GOOGLE_DRIVE_REFRESH_TOKEN?.trim();
  if (clientId && clientSecret && refreshToken) {
    return { modo: "oauth", clientId, clientSecret, refreshToken };
  }

  const clientEmail = process.env.GOOGLE_DRIVE_CLIENT_EMAIL?.trim();
  // En Vercel la clave se pega en una sola línea con "\n" literales.
  const privateKey = process.env.GOOGLE_DRIVE_PRIVATE_KEY?.replace(
    /\\n/g,
    "\n",
  ).trim();
  if (!clientEmail || !privateKey) return null;
  return {
    modo: "cuenta_servicio",
    clientEmail,
    privateKey,
    subject: process.env.GOOGLE_DRIVE_SUBJECT?.trim() || null,
  };
}

export function credencialesGoogle(): boolean {
  return leerCredenciales() !== null;
}

/** ¿Está configurado el Drive institucional como destino de los archivos? */
export function driveConfigurado(): boolean {
  return leerConfig() !== null;
}

/** ID de la carpeta destino (lanza si Drive no está configurado). */
export function carpetaDrive(): string {
  return requerirConfig().folderId;
}

function requerirConfig(): Config {
  const cfg = leerConfig();
  if (!cfg) {
    throw new Error(
      "Google Drive no está configurado: falta GOOGLE_DRIVE_FOLDER_ID o las " +
        "credenciales (OAuth o cuenta de servicio; ver docs/DRIVE.md).",
    );
  }
  return cfg;
}

function base64url(valor: string | Buffer): string {
  return Buffer.from(valor)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

/** Cuerpo de la solicitud de token según el modo de autenticación. */
function solicitudToken(
  cfg: Credenciales,
  ahora: number,
  scope: string,
): URLSearchParams {
  if (cfg.modo === "oauth") {
    return new URLSearchParams({
      grant_type: "refresh_token",
      client_id: cfg.clientId,
      client_secret: cfg.clientSecret,
      refresh_token: cfg.refreshToken,
    });
  }
  const encabezado = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const cuerpo = base64url(
    JSON.stringify({
      iss: cfg.clientEmail,
      scope,
      aud: TOKEN_URL,
      iat: ahora,
      exp: ahora + 3600,
      // Con delegación de dominio, actúa como el usuario indicado (así los
      // archivos quedan a nombre de docunova@cotecnova.edu.co).
      ...(cfg.subject ? { sub: cfg.subject } : {}),
    }),
  );
  const firma = base64url(
    createSign("RSA-SHA256")
      .update(`${encabezado}.${cuerpo}`)
      .sign(cfg.privateKey),
  );
  return new URLSearchParams({
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    assertion: `${encabezado}.${cuerpo}.${firma}`,
  });
}

/** Tokens de acceso vigentes por ámbito, hasta poco antes de que expiren. */
const cache = new Map<string, { token: string; expiraEn: number }>();

function accessToken(): Promise<string> {
  requerirConfig();
  return tokenGoogle(SCOPE);
}

/**
 * Cada ámbito se pide aparte: si a la cuenta de servicio solo le delegaron
 * Drive, pedir también Calendar invalidaría el token completo.
 */
export async function tokenGoogle(scope: string): Promise<string> {
  const cfg = leerCredenciales();
  if (!cfg) throw new Error("Faltan las credenciales de Google.");
  const ahora = Math.floor(Date.now() / 1000);
  const vigente = cache.get(scope);
  if (vigente && vigente.expiraEn > ahora + 60) return vigente.token;

  const res = await fetch(TOKEN_URL, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: solicitudToken(cfg, ahora, scope),
  });
  const datos = (await res.json()) as {
    access_token?: string;
    expires_in?: number;
    error_description?: string;
    error?: string;
  };
  if (!res.ok || !datos.access_token) {
    throw new Error(
      `Google rechazó las credenciales: ${
        datos.error_description ?? datos.error ?? res.status
      }`,
    );
  }

  cache.set(scope, {
    token: datos.access_token,
    expiraEn: ahora + (datos.expires_in ?? 3600),
  });
  return datos.access_token;
}

/**
 * Abre una sesión de carga reanudable y devuelve la URL a la que el navegador
 * sube los bytes directamente. Así el archivo no pasa por el servidor y no lo
 * limita el tamaño máximo del cuerpo de una Server Action (1 MB por defecto).
 * `origen` es el origin de la app: Google lo necesita para habilitar CORS en la
 * URL de sesión.
 */
export async function iniciarCargaReanudable({
  nombre,
  mimeType,
  descripcion,
  origen,
  carpetaId,
}: {
  nombre: string;
  mimeType: string;
  descripcion?: string | null;
  origen: string;
  /** Carpeta destino; por defecto, la raíz institucional. */
  carpetaId?: string;
}): Promise<string> {
  const cfg = requerirConfig();
  const res = await fetch(
    `${UPLOAD_API}/files?uploadType=resumable&supportsAllDrives=true&fields=id`,
    {
      method: "POST",
      headers: {
        authorization: `Bearer ${await accessToken()}`,
        "content-type": "application/json; charset=UTF-8",
        "x-upload-content-type": mimeType,
        // Sin este Origin, la URL de sesión rechaza el PUT del navegador.
        origin: origen,
      },
      body: JSON.stringify({
        name: nombre,
        parents: [carpetaId ?? cfg.folderId],
        ...(descripcion ? { description: descripcion } : {}),
      }),
    },
  );
  const url = res.headers.get("location");
  if (!res.ok || !url) {
    throw new Error(
      `No se pudo abrir la carga en Drive (${res.status}): ${await res.text()}`,
    );
  }
  return url;
}

const MIME_CARPETA = "application/vnd.google-apps.folder";

/** Busca una subcarpeta por nombre dentro de `padreId`; la crea si no existe. */
export async function asegurarCarpeta(
  nombre: string,
  padreId: string,
): Promise<string> {
  const token = await accessToken();
  const escapado = nombre.replace(/\\/g, "\\\\").replace(/'/g, "\\'");
  const q =
    `name = '${escapado}' and '${padreId}' in parents and ` +
    `mimeType = '${MIME_CARPETA}' and trashed = false`;
  const busqueda = await fetch(
    `${API}/files?q=${encodeURIComponent(q)}&fields=files(id)` +
      // Si una carga simultánea duplicó la carpeta, siempre se usa la más antigua.
      "&orderBy=createdTime&supportsAllDrives=true&includeItemsFromAllDrives=true",
    { headers: { authorization: `Bearer ${token}` } },
  );
  // Si la búsqueda falla no se crea nada: duplicaría una carpeta que ya existe.
  if (!busqueda.ok) {
    throw new Error(
      `No se pudo buscar la carpeta "${nombre}" en Drive (${busqueda.status}).`,
    );
  }
  const { files } = (await busqueda.json()) as { files?: { id: string }[] };
  if (files?.[0]) return files[0].id;
  const res = await fetch(`${API}/files?supportsAllDrives=true&fields=id`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${token}`,
      "content-type": "application/json; charset=UTF-8",
    },
    body: JSON.stringify({
      name: nombre,
      mimeType: MIME_CARPETA,
      parents: [padreId],
    }),
  });
  if (!res.ok) {
    throw new Error(
      `No se pudo crear la carpeta "${nombre}" en Drive (${res.status}).`,
    );
  }
  return ((await res.json()) as { id: string }).id;
}

/**
 * Garantiza la ruta de carpetas `segmentos[0] / segmentos[1] / …` bajo la
 * carpeta institucional y devuelve el ID de la última.
 */
export async function asegurarRutaCarpetas(
  segmentos: string[],
): Promise<string> {
  let padre = carpetaDrive();
  for (const s of segmentos) padre = await asegurarCarpeta(s, padre);
  return padre;
}

/** Metadatos de un archivo, o null si no existe o no es accesible. */
export async function obtenerArchivo(
  fileId: string,
): Promise<DriveArchivo | null> {
  const res = await fetch(
    `${API}/files/${encodeURIComponent(fileId)}` +
      "?supportsAllDrives=true&fields=id,name,mimeType,size,webViewLink,parents,sha256Checksum,trashed",
    { headers: { authorization: `Bearer ${await accessToken()}` } },
  );
  if (!res.ok) return null;
  const d = (await res.json()) as {
    id: string;
    name: string;
    mimeType?: string;
    size?: string;
    webViewLink?: string;
    parents?: string[];
    sha256Checksum?: string;
    trashed?: boolean;
  };
  return {
    id: d.id,
    name: d.name,
    mimeType: d.mimeType ?? null,
    size: d.size ? Number(d.size) : null,
    webViewLink: d.webViewLink ?? null,
    parents: d.parents ?? [],
    sha256: d.sha256Checksum ?? null,
    enPapelera: d.trashed ?? false,
  };
}

/** Contenido del archivo, para servirlo desde la ruta de visualización. */
export async function descargarArchivo(fileId: string): Promise<Response> {
  return fetch(
    `${API}/files/${encodeURIComponent(fileId)}?alt=media&supportsAllDrives=true`,
    { headers: { authorization: `Bearer ${await accessToken()}` } },
  );
}

/** Primeros bytes del archivo, para reconocer su tipo real. */
export async function inicioArchivo(fileId: string): Promise<Uint8Array> {
  const res = await fetch(
    `${API}/files/${encodeURIComponent(fileId)}?alt=media&supportsAllDrives=true`,
    {
      headers: {
        authorization: `Bearer ${await accessToken()}`,
        range: "bytes=0-1023",
      },
    },
  );
  const lector = res.ok ? res.body?.getReader() : undefined;
  if (!lector) return new Uint8Array();
  const partes: Uint8Array[] = [];
  let total = 0;
  // Si el servidor ignora el rango, se corta la descarga.
  while (total < 1024) {
    const { done, value } = await lector.read();
    if (done) break;
    partes.push(value);
    total += value.length;
  }
  // Sin esperar: Next duplica la respuesta y la cancelación no termina nunca.
  lector.cancel().catch(() => {});
  return new Uint8Array(Buffer.concat(partes));
}

/** Renombra un archivo y lo deja únicamente en la carpeta indicada. */
export async function moverArchivo(
  fileId: string,
  nombre: string,
  carpetaId: string,
): Promise<void> {
  const actual = await obtenerArchivo(fileId);
  if (!actual) throw new Error("El archivo no existe en Drive.");
  const params = new URLSearchParams({
    supportsAllDrives: "true",
    fields: "id",
  });
  const quitar = actual.parents.filter((p) => p !== carpetaId);
  if (!actual.parents.includes(carpetaId)) params.set("addParents", carpetaId);
  if (quitar.length > 0) params.set("removeParents", quitar.join(","));
  const res = await fetch(
    `${API}/files/${encodeURIComponent(fileId)}?${params}`,
    {
      method: "PATCH",
      headers: {
        authorization: `Bearer ${await accessToken()}`,
        "content-type": "application/json; charset=UTF-8",
      },
      body: JSON.stringify({ name: nombre }),
    },
  );
  if (!res.ok) {
    throw new Error(`No se pudo mover el archivo en Drive (${res.status}).`);
  }
}

/** Envía el archivo a la papelera de Drive (recuperable durante 30 días). */
export async function eliminarArchivo(fileId: string): Promise<void> {
  await fetch(
    `${API}/files/${encodeURIComponent(fileId)}?supportsAllDrives=true&fields=id`,
    {
      method: "PATCH",
      headers: {
        authorization: `Bearer ${await accessToken()}`,
        "content-type": "application/json; charset=UTF-8",
      },
      body: JSON.stringify({ trashed: true }),
    },
  );
}

/**
 * Comprueba que las credenciales sirven y que la carpeta destino existe y es
 * accesible. Se usa en el diagnóstico de Configuración → Monitoreo.
 */
export async function verificarDrive(): Promise<{
  ok: boolean;
  mensaje: string;
  carpeta?: string;
}> {
  if (!driveConfigurado()) {
    return {
      ok: false,
      mensaje:
        "Drive no está configurado. Los archivos se guardan en Supabase Storage.",
    };
  }
  try {
    const carpeta = await obtenerArchivo(carpetaDrive());
    if (!carpeta) {
      return {
        ok: false,
        mensaje:
          "La cuenta de servicio no puede ver la carpeta indicada en " +
          "GOOGLE_DRIVE_FOLDER_ID. Compártela con ella como Editor.",
      };
    }
    return {
      ok: true,
      mensaje: "Conexión con Drive correcta.",
      carpeta: carpeta.name,
    };
  } catch (e) {
    return { ok: false, mensaje: e instanceof Error ? e.message : String(e) };
  }
}

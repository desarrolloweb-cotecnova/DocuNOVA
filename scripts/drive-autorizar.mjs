#!/usr/bin/env node
/**
 * Autoriza una sola vez a DocuNOVA para usar el Drive de
 * docunova@cotecnova.edu.co (modo OAuth, ver docs/DRIVE.md).
 *
 * Uso:
 *   node scripts/drive-autorizar.mjs <ruta-al-json-del-cliente-oauth>
 *
 * El JSON es el que descarga Google Cloud al crear un "ID de cliente de OAuth"
 * de tipo "App de escritorio". El script abre el navegador, tú inicias sesión
 * con docunova y pulsas "Permitir"; luego guarda en .env.local:
 *   GOOGLE_DRIVE_OAUTH_CLIENT_ID, GOOGLE_DRIVE_OAUTH_CLIENT_SECRET y
 *   GOOGLE_DRIVE_REFRESH_TOKEN.
 * No imprime ningún secreto en la consola.
 */
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { createServer } from "node:http";
import { randomBytes } from "node:crypto";
import { exec } from "node:child_process";

const ruta = process.argv[2];
if (!ruta) {
  console.error("Uso: node scripts/drive-autorizar.mjs <cliente-oauth.json>");
  process.exit(1);
}
const json = JSON.parse(readFileSync(ruta, "utf8"));
const cliente = json.installed ?? json.web;
if (!cliente?.client_id || !cliente?.client_secret) {
  console.error(
    'El JSON no parece un cliente OAuth. Crea uno de tipo "App de escritorio".',
  );
  process.exit(1);
}

const estado = randomBytes(16).toString("hex");

const servidor = createServer(async (req, res) => {
  const url = new URL(req.url ?? "/", "http://127.0.0.1");
  if (url.pathname !== "/") return res.writeHead(404).end();
  const codigo = url.searchParams.get("code");
  if (url.searchParams.get("state") !== estado || !codigo) {
    res.writeHead(400, { "content-type": "text/plain; charset=utf-8" });
    res.end(
      `No se autorizó: ${url.searchParams.get("error") ?? "respuesta inválida"}`,
    );
    return terminar(1, "Google no devolvió la autorización.");
  }

  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "authorization_code",
      code: codigo,
      client_id: cliente.client_id,
      client_secret: cliente.client_secret,
      redirect_uri: redireccion,
    }),
  });
  const datos = await r.json();
  if (!r.ok || !datos.refresh_token) {
    res.writeHead(500, { "content-type": "text/plain; charset=utf-8" });
    res.end("No se obtuvo el token. Revisa la consola.");
    return terminar(
      1,
      `Google no entregó el token de actualización: ${datos.error_description ?? datos.error ?? r.status}`,
    );
  }

  guardarEnv({
    GOOGLE_DRIVE_OAUTH_CLIENT_ID: cliente.client_id,
    GOOGLE_DRIVE_OAUTH_CLIENT_SECRET: cliente.client_secret,
    GOOGLE_DRIVE_REFRESH_TOKEN: datos.refresh_token,
  });
  res.writeHead(200, { "content-type": "text/plain; charset=utf-8" });
  res.end(
    "Listo. DocuNOVA quedó autorizado para usar Drive y Calendar. Puedes cerrar esta pestaña.",
  );
  terminar(0, "Autorización guardada en .env.local.");
});

let redireccion = "";
servidor.listen(0, "127.0.0.1", () => {
  redireccion = `http://127.0.0.1:${servidor.address().port}`;
  const enlace =
    "https://accounts.google.com/o/oauth2/v2/auth?" +
    new URLSearchParams({
      client_id: cliente.client_id,
      redirect_uri: redireccion,
      response_type: "code",
      // Drive para los archivos y Calendar para las reuniones (docs/CALENDAR.md).
      scope:
        "https://www.googleapis.com/auth/drive https://www.googleapis.com/auth/calendar.events",
      access_type: "offline",
      prompt: "consent",
      login_hint: "docunova@cotecnova.edu.co",
      state: estado,
    });
  console.log(
    "Abre este enlace, inicia sesión con docunova@cotecnova.edu.co y pulsa Permitir:\n",
  );
  console.log(enlace + "\n");
  const abrir =
    process.platform === "win32"
      ? `start "" "${enlace}"`
      : process.platform === "darwin"
        ? `open "${enlace}"`
        : `xdg-open "${enlace}"`;
  exec(abrir, () => {});
});

function guardarEnv(valores) {
  const archivo = ".env.local";
  let texto = existsSync(archivo) ? readFileSync(archivo, "utf8") : "";
  for (const [clave, valor] of Object.entries(valores)) {
    const linea = `${clave}=${valor}`;
    const patron = new RegExp(`^${clave}=.*$`, "m");
    texto = patron.test(texto)
      ? texto.replace(patron, linea)
      : `${texto.replace(/\n?$/, "\n")}${linea}\n`;
  }
  writeFileSync(archivo, texto);
}

function terminar(codigo, mensaje) {
  console[codigo ? "error" : "log"](mensaje);
  servidor.close();
  setTimeout(() => process.exit(codigo), 200);
}

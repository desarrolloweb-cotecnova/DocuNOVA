"use server";

import { createHmac } from "node:crypto";
import { headers } from "next/headers";
import { after } from "next/server";
import { createAdminClient } from "@/lib/supabase/admin";
import {
  emitirNotificaciones,
  getAprobadoresIds,
} from "@/lib/notificaciones-server";
import { enviarCorreo } from "@/lib/correo";
import {
  TIPO_PARTICIPANTE_LABELS,
  radicadoExacto,
} from "@/lib/correspondencia";
import {
  asegurarRutaCarpetas,
  eliminarArchivo,
  inicioArchivo,
  iniciarCargaReanudable,
  moverArchivo,
  obtenerArchivo,
} from "@/lib/drive";
import { diaISO, fechaHora } from "@/lib/fechas";
import {
  MAX_BYTES_ARCHIVO,
  firmaCoincide,
  nombreAdjunto,
  problemaArchivos,
  tipoAceptado,
  type ArchivoElegido,
  type Comprobante,
} from "@/lib/ventanilla";
import { ventanillaDisponible } from "@/services/ventanilla";

/** `reintentar`: fue un fallo pasajero y se puede repetir el mismo paso. */
type Fallo = { ok: false; mensaje: string; reintentar?: boolean };
type Admin = ReturnType<typeof createAdminClient>;

/** Lo que se pide y su largo máximo. */
const CAMPOS: Record<string, number> = {
  remitente: 200,
  remitente_documento: 30,
  contacto_correo: 200,
  contacto_telefono: 50,
  contacto_direccion: 300,
  destinatario: 200,
  asunto: 500,
  descripcion: 4000,
  cita_radicado: 100,
};

const ERROR_GENERAL =
  "No pudimos completar la radicación. Inténtalo en unos minutos.";

/** Las validaciones de la BD vienen en español; lo demás no se muestra. */
function fallo(e: unknown): Fallo {
  const { code, message } = e as { code?: string; message?: string };
  if (code === "P0001" && message) return { ok: false, mensaje: message };
  console.error("Ventanilla virtual:", message);
  return { ok: false, mensaje: ERROR_GENERAL, reintentar: true };
}

/** Huella de la IP: sirve para contar envíos sin guardar la dirección. */
async function huellaOrigen(): Promise<string> {
  const h = await headers();
  const ip =
    h.get("x-real-ip") ?? h.get("x-forwarded-for")?.split(",")[0]?.trim();
  return createHmac("sha256", process.env.SUPABASE_SERVICE_ROLE_KEY!)
    .update(ip ?? "sin-ip")
    .digest("hex");
}

async function limpiarVencidas(admin: Admin) {
  const { data } = await admin.rpc("limpiar_ventanilla_virtual");
  for (const carpeta of (data as string[] | null) ?? []) {
    await eliminarArchivo(carpeta);
  }
}

/** Valida lo diligenciado y abre la subida de cada archivo a Drive. */
export async function iniciarRadicacion(
  formData: FormData,
  archivos: ArchivoElegido[],
): Promise<{ ok: true; id: string; subidas: string[] } | Fallo> {
  if (!ventanillaDisponible()) return { ok: false, mensaje: ERROR_GENERAL };
  // Campo oculto que una persona no ve: si viene lleno, es un robot.
  if (formData.get("sitio_web")) return { ok: false, mensaje: ERROR_GENERAL };

  const lista = (Array.isArray(archivos) ? archivos : []).map((a) => ({
    nombre: String(a?.nombre ?? ""),
    tamano: Number(a?.tamano),
  }));
  const problema = problemaArchivos(lista);
  if (problema) return { ok: false, mensaje: problema };

  const datos: Record<string, string> = {};
  for (const [campo, maximo] of Object.entries(CAMPOS)) {
    const valor = String(formData.get(campo) ?? "").trim();
    if (valor.length > maximo) {
      return { ok: false, mensaje: "Uno de los campos es demasiado largo." };
    }
    datos[campo] = valor;
  }
  datos.cita_radicado =
    radicadoExacto(datos.cita_radicado) ?? datos.cita_radicado;
  datos.tipo = formData.get("tipo") === "pqrsf" ? "pqrsf" : "carta";
  datos.autoriza = formData.get("autoriza") === "si" ? "si" : "";
  const quien = String(formData.get("remitente_tipo") ?? "");
  datos.remitente_tipo = Object.hasOwn(TIPO_PARTICIPANTE_LABELS, quien)
    ? quien
    : "particular";

  try {
    const admin = createAdminClient();
    const nombres = lista.map((a, i) => ({
      nombre: nombreAdjunto(i + 1, a.nombre),
      tipo: tipoAceptado(a.nombre)!,
    }));
    const { data, error } = await admin.rpc("iniciar_ventanilla_virtual", {
      p: datos,
      p_archivos: nombres,
      p_origen: await huellaOrigen(),
    });
    if (error) return fallo(error);
    const id = data as string;

    const carpetaId = await asegurarRutaCarpetas([
      "Correspondencia",
      diaISO(new Date()).slice(0, 4),
      "Ventanilla virtual",
      `En curso ${id}`,
    ]);
    const { error: sinCarpeta } = await admin
      .from("ventanilla_solicitudes")
      .update({ carpeta_id: carpetaId })
      .eq("id", id);
    if (sinCarpeta) return fallo(sinCarpeta);

    const h = await headers();
    const origen = h.get("origin") ?? `https://${h.get("host")}`;
    const subidas = await Promise.all(
      nombres.map((a) =>
        iniciarCargaReanudable({
          nombre: a.nombre,
          mimeType: a.tipo,
          descripcion: "Recibido por la ventanilla virtual",
          origen,
          carpetaId,
        }),
      ),
    );
    after(() => limpiarVencidas(admin).catch(() => {}));
    return { ok: true, id, subidas };
  } catch (e) {
    return fallo(e);
  }
}

type Solicitud = {
  archivos: { nombre: string; tipo: string }[];
  carpeta_id: string | null;
  correo: string;
  datos: { asunto?: string };
  resultado: { radicado: string; radicado_en: string } | null;
};

/** Comprueba los archivos subidos y asigna el radicado. */
export async function terminarRadicacion(
  id: string,
  driveIds: string[],
): Promise<
  { ok: true; comprobante: Comprobante; correoEnviado: boolean } | Fallo
> {
  if (!ventanillaDisponible() || !/^[0-9a-f-]{36}$/i.test(String(id))) {
    return { ok: false, mensaje: ERROR_GENERAL };
  }
  try {
    const admin = createAdminClient();
    const { data, error: sinLeer } = await admin
      .from("ventanilla_solicitudes")
      .select("archivos, carpeta_id, correo, datos, resultado")
      .eq("id", id)
      .maybeSingle();
    if (sinLeer) return fallo(sinLeer);
    const s = data as Solicitud | null;
    if (!s) {
      return {
        ok: false,
        mensaje: "La radicación venció. Diligencia el formulario de nuevo.",
      };
    }
    // Ya radicada: quien perdió la respuesta la pide otra vez.
    if (s.resultado) {
      return {
        ok: true,
        comprobante: {
          radicado: s.resultado.radicado,
          radicadoEn: s.resultado.radicado_en,
        },
        correoEnviado: false,
      };
    }
    if (!Array.isArray(driveIds) || driveIds.length !== s.archivos.length) {
      return { ok: false, mensaje: "Faltan archivos por subir." };
    }

    const revisados = await Promise.all(
      s.archivos.map(async (esperado, i) => {
        const a = await obtenerArchivo(String(driveIds[i]));
        const valido =
          a !== null &&
          s.carpeta_id !== null &&
          a.parents.includes(s.carpeta_id) &&
          a.name === esperado.nombre &&
          !a.enPapelera &&
          a.sha256 !== null &&
          (a.size ?? 0) > 0 &&
          a.size! <= MAX_BYTES_ARCHIVO &&
          firmaCoincide(esperado.tipo, await inicioArchivo(a.id));
        return valido
          ? {
              ...esperado,
              tamano: a.size,
              drive_file_id: a.id,
              sha256: a.sha256,
            }
          : null;
      }),
    );
    const malo = revisados.indexOf(null);
    if (malo >= 0) {
      return {
        ok: false,
        mensaje: `No pudimos leer «${s.archivos[malo].nombre}». Comprueba que sea un PDF o una imagen JPG o PNG y que no esté dañado.`,
      };
    }

    const { data: hecho, error } = await admin.rpc(
      "radicar_ventanilla_virtual",
      { p_solicitud: id, p_archivos: revisados },
    );
    if (error) return fallo(error);
    const r = hecho as {
      id: string;
      radicado: string;
      radicado_en: string;
      nueva: boolean;
    };
    const comprobante = { radicado: r.radicado, radicadoEn: r.radicado_en };
    if (!r.nueva) return { ok: true, comprobante, correoEnviado: false };

    after(async () => {
      try {
        const { data: v } = await admin
          .from("correspondencia_ventanilla")
          .select("usuario_id");
        const ids = (v ?? []).map((x) => x.usuario_id as string);
        await emitirNotificaciones(admin, {
          destinatarios: ids.length > 0 ? ids : await getAprobadoresIds(admin),
          tipo: "correspondencia_asignada",
          asunto: `Entrada virtual por repartir: ${r.radicado}`,
          mensaje: s.datos.asunto,
          entidadTipo: "correspondencia",
          entidadId: r.id,
        });
        // La carpeta pasa a llamarse como el radicado.
        const carpeta = await obtenerArchivo(s.carpeta_id!);
        if (carpeta?.parents[0]) {
          await moverArchivo(carpeta.id, r.radicado, carpeta.parents[0]);
        }
      } catch (e) {
        // La radicación ya es definitiva.
        console.error("Ventanilla virtual:", (e as Error).message);
      }
    });
    return {
      ok: true,
      comprobante,
      correoEnviado: await enviarComprobante(
        s.correo,
        comprobante,
        revisados.length,
      ),
    };
  } catch (e) {
    return fallo(e);
  }
}

/**
 * Comprobante por correo. No repite lo que escribió la persona: el correo no
 * está verificado y serviría para enviar mensajes a terceros a nombre nuestro.
 */
function enviarComprobante(
  para: string,
  { radicado, radicadoEn }: Comprobante,
  archivos: number,
): Promise<boolean> {
  const fecha = fechaHora(radicadoEn, {
    dateStyle: "long",
    timeStyle: "short",
  });
  // Solo la dirección configurada: la de la petición la puede alterar quien la hace.
  const sitio = process.env.NEXT_PUBLIC_SITE_URL?.replace(/\/+$/, "");
  const enlace = sitio ? `${sitio}/r?n=${radicado}` : null;
  const cantidad = archivos === 1 ? "1 archivo" : `${archivos} archivos`;
  const cierre =
    "Consérvalo: con él puedes consultar el trámite. Si no radicaste nada en Cotecnova, ignora este mensaje.";
  return enviarCorreo({
    para,
    asunto: `Radicado ${radicado} — Cotecnova`,
    texto: `Recibimos tu comunicación en la ventanilla virtual de Cotecnova.

Número de radicado: ${radicado}
Fecha: ${fecha}
Adjuntos: ${cantidad}
${enlace ? `Consulta tu trámite: ${enlace}\n` : ""}
${cierre}`,
    html: `<div style="font-family:Arial,sans-serif;color:#16211a;max-width:520px">
<p>Recibimos tu comunicación en la ventanilla virtual de <strong>Cotecnova</strong>.</p>
<p style="background:#e8f2ec;border-left:4px solid #00602f;padding:14px 16px;margin:16px 0">Número de radicado<br><strong style="font-size:20px;color:#00602f">${radicado}</strong></p>
<p>Fecha: ${fecha}<br>Adjuntos: ${cantidad}</p>
${enlace ? `<p><a href="${enlace}" style="display:inline-block;background:#ee7117;color:#fff;text-decoration:none;font-weight:bold;padding:10px 20px;border-radius:999px">Consultar mi trámite</a></p>` : ""}
<p style="color:#5b6b60;font-size:13px">${cierre}</p></div>`,
  });
}

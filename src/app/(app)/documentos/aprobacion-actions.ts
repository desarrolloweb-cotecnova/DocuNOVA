"use server";

import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { requireAuth } from "@/lib/auth/guard";
import { esSesionImpersonada } from "@/lib/auth/impersonacion";
import { emitirNotificaciones } from "@/lib/notificaciones-server";

export type ResultadoFlujo = { ok: boolean; mensaje: string };

function str(v: FormDataEntryValue | null): string {
  return typeof v === "string" ? v.trim() : "";
}

/** Nombre del documento de un registro, para el asunto de las notificaciones. */
async function nombreDocumento(
  supabase: Awaited<ReturnType<typeof requireAuth>>["supabase"],
  registroId: string,
): Promise<{ nombre: string; autor: string | null }> {
  const { data } = await supabase
    .from("registros")
    .select("usuario_id, documentos(nombre)")
    .eq("id", registroId)
    .maybeSingle();
  return {
    nombre:
      (data?.documentos as unknown as { nombre: string } | null)?.nombre ??
      "Documento",
    autor: (data?.usuario_id as string | undefined) ?? null,
  };
}

/** CA-1: envía un registro a aprobación con los aprobadores en orden. */
export async function enviarAAprobacion(
  _prev: ResultadoFlujo,
  formData: FormData,
): Promise<ResultadoFlujo> {
  const { supabase } = await requireAuth();
  const registroId = str(formData.get("registro_id"));
  let aprobadores: string[];
  try {
    aprobadores = JSON.parse(str(formData.get("aprobadores")) || "[]");
  } catch {
    return { ok: false, mensaje: "Lista de aprobadores inválida." };
  }
  if (!Array.isArray(aprobadores) || aprobadores.length === 0) {
    return { ok: false, mensaje: "Elige al menos un aprobador." };
  }

  const { error } = await supabase.rpc("enviar_a_aprobacion", {
    p_registro: registroId,
    p_aprobadores: aprobadores,
  });
  if (error) return { ok: false, mensaje: error.message };

  const { nombre } = await nombreDocumento(supabase, registroId);
  await emitirNotificaciones(supabase, {
    destinatarios: [aprobadores[0]],
    tipo: "aprobacion_pendiente",
    asunto: `Pendiente de tu firma — ${nombre}`,
    entidadTipo: "registro",
    entidadId: registroId,
  });
  revalidatePath("/documentos", "layout");
  return { ok: true, mensaje: "Enviado a aprobación." };
}

/** CA-3 a CA-5: el aprobador en turno aprueba (firma) o rechaza. */
export async function decidirAprobacion(
  _prev: ResultadoFlujo,
  formData: FormData,
): Promise<ResultadoFlujo> {
  const { supabase, user } = await requireAuth();
  // Una firma debe ser de su titular, no de un administrador en "Ver como".
  if (await esSesionImpersonada(user.id)) {
    return { ok: false, mensaje: 'No se puede firmar en modo "Ver como".' };
  }
  const solicitudId = str(formData.get("solicitud_id"));
  const aprobar = str(formData.get("decision")) === "aprobar";
  const cabeceras = await headers();
  const ip =
    cabeceras.get("x-forwarded-for")?.split(",")[0]?.trim() ||
    cabeceras.get("x-real-ip") ||
    null;

  const { data, error } = await supabase.rpc("decidir_aprobacion", {
    p_solicitud: solicitudId,
    p_aprobar: aprobar,
    p_comentario: str(formData.get("comentario")),
    p_ip: ip,
  });
  if (error) return { ok: false, mensaje: error.message };

  const resultado = data as { estado: string; siguiente?: string } | null;
  const { data: sol } = await supabase
    .from("aprobacion_solicitudes")
    .select("registro_id")
    .eq("id", solicitudId)
    .maybeSingle();
  if (sol?.registro_id) {
    const { nombre, autor } = await nombreDocumento(supabase, sol.registro_id);
    if (resultado?.estado === "en_curso" && resultado.siguiente) {
      await emitirNotificaciones(supabase, {
        destinatarios: [resultado.siguiente],
        tipo: "aprobacion_pendiente",
        asunto: `Pendiente de tu firma — ${nombre}`,
        entidadTipo: "registro",
        entidadId: sol.registro_id,
      });
    } else if (autor) {
      await emitirNotificaciones(supabase, {
        destinatarios: [autor],
        tipo:
          resultado?.estado === "aprobada"
            ? "aprobacion_aprobada"
            : "aprobacion_rechazada",
        asunto: `${resultado?.estado === "aprobada" ? "Aprobado y firmado" : "Rechazado"} — ${nombre}`,
        entidadTipo: "registro",
        entidadId: sol.registro_id,
      });
    }
  }
  revalidatePath("/documentos", "layout");
  revalidatePath("/registros");
  return {
    ok: true,
    mensaje: aprobar ? "Aprobado y firmado." : "Rechazado.",
  };
}

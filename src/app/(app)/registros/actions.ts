"use server";

import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { requireCapacidad } from "@/lib/auth/roles-server";
import { creaRegistros } from "@/lib/roles";
import { createAdminClient } from "@/lib/supabase/admin";
import {
  emitirNotificaciones,
  getResponsablesIds,
} from "@/lib/notificaciones-server";
import {
  carpetaDelDocumento,
  carpetaDePersona,
  documentoParaCarga,
} from "@/lib/documentos-drive";
import {
  driveConfigurado,
  eliminarArchivo,
  iniciarCargaReanudable,
  obtenerArchivo,
} from "@/lib/drive";
import {
  MAX_BYTES_REGISTRO,
  archivoPermitido,
  nombreArchivoDrive,
  validarRespuestas,
} from "@/lib/formularios";
import type { EstadoRegistro } from "@/lib/tipos";

function str(v: FormDataEntryValue | null): string {
  return typeof v === "string" ? v.trim() : "";
}

export type ResultadoRegistro = { ok: boolean; mensaje: string };

type Supabase = Awaited<ReturnType<typeof requireCapacidad>>;

async function documentoActivo(supabase: Supabase, id: string) {
  const doc = await documentoParaCarga(supabase, id);
  return doc?.estado === "activo" ? doc : null;
}

async function nombreDelUsuario(supabase: Supabase, userId: string) {
  const { data } = await supabase
    .from("perfiles")
    .select("nombre_completo, email")
    .eq("usuario_id", userId)
    .maybeSingle();
  return data?.nombre_completo?.trim() || data?.email || "Usuario";
}

/**
 * Autoriza el adjunto de un documento de tipo consulta o formato y abre la
 * carga reanudable en su carpeta de Drive. El nombre final del archivo lleva el
 * nombre de quien lo carga (tomado del perfil) y la fecha.
 */
export async function prepararCargaRegistro(entrada: {
  documentoId: string;
  nombre: string;
  tipo: string;
  tamano: number;
}): Promise<{ ok: true; uploadUrl: string } | { ok: false; mensaje: string }> {
  let supabase: Supabase;
  try {
    supabase = await requireCapacidad(creaRegistros);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para crear registros." };
  }
  if (!driveConfigurado()) {
    return {
      ok: false,
      mensaje:
        "El Drive institucional no está configurado. Avisa al administrador.",
    };
  }
  const doc = await documentoActivo(supabase, entrada.documentoId);
  if (!doc || doc.tipo === "formulario_electronico") {
    return { ok: false, mensaje: "El documento no admite adjuntos." };
  }
  if (!archivoPermitido(doc.tipo, entrada.nombre, entrada.tipo)) {
    return {
      ok: false,
      mensaje:
        doc.tipo === "consulta"
          ? "Este documento solo acepta archivos PDF."
          : "Tipo de archivo no permitido.",
    };
  }
  if (!entrada.tamano || entrada.tamano > MAX_BYTES_REGISTRO) {
    return { ok: false, mensaje: "El archivo está vacío o supera 25 MB." };
  }

  try {
    const {
      data: { user },
    } = await supabase.auth.getUser();
    const persona = await nombreDelUsuario(supabase, user!.id);
    const carpetaId = await carpetaDePersona(supabase, doc, persona);
    const cabeceras = await headers();
    const origen =
      cabeceras.get("origin") ??
      `https://${cabeceras.get("host") ?? "localhost"}`;
    const uploadUrl = await iniciarCargaReanudable({
      nombre: nombreArchivoDrive(doc.nombre, persona, entrada.nombre),
      mimeType: entrada.tipo || "application/octet-stream",
      descripcion: `Cargado por ${persona} desde DocuNOVA`,
      origen,
      carpetaId,
    });
    return { ok: true, uploadUrl };
  } catch (e) {
    return {
      ok: false,
      mensaje: e instanceof Error ? e.message : "Error al conectar con Drive.",
    };
  }
}

/** Crea el registro una vez que el navegador subió el archivo a Drive. */
export async function registrarCargaRegistro(
  _prev: ResultadoRegistro,
  formData: FormData,
): Promise<ResultadoRegistro> {
  let supabase: Supabase;
  try {
    supabase = await requireCapacidad(creaRegistros);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para crear registros." };
  }
  const doc = await documentoActivo(
    supabase,
    str(formData.get("documento_id")),
  );
  if (!doc || doc.tipo === "formulario_electronico") {
    return { ok: false, mensaje: "El documento no admite adjuntos." };
  }
  const driveFileId = str(formData.get("drive_file_id"));
  const archivo = driveFileId ? await obtenerArchivo(driveFileId) : null;
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const persona = await nombreDelUsuario(supabase, user!.id);
  // El archivo debe estar en una subcarpeta (la de la persona) de la carpeta
  // del documento: así no se puede registrar un ID de Drive cualquiera. No se
  // busca la carpeta por nombre: si el perfil cambió entre la preparación y el
  // registro, la carga sigue siendo válida.
  const carpetaDoc = archivo ? await carpetaDelDocumento(supabase, doc) : null;
  const padre = archivo?.parents[0]
    ? await obtenerArchivo(archivo.parents[0])
    : null;
  if (!archivo || !carpetaDoc || !padre?.parents.includes(carpetaDoc)) {
    return { ok: false, mensaje: "El archivo no llegó a la carpeta de Drive." };
  }
  if (
    (archivo.size ?? 0) > MAX_BYTES_REGISTRO ||
    !archivoPermitido(doc.tipo, archivo.name, archivo.mimeType ?? "")
  ) {
    await eliminarArchivo(archivo.id);
    return { ok: false, mensaje: "El archivo no cumple las condiciones." };
  }

  // Con la clave de servicio: el usuario no puede escribir los datos del archivo
  // por su cuenta (0027). El permiso y la carpeta ya se comprobaron arriba.
  const cliente = process.env.SUPABASE_SERVICE_ROLE_KEY
    ? createAdminClient()
    : supabase;
  const { error } = await cliente.from("registros").insert({
    documento_id: doc.id,
    usuario_id: user!.id,
    oficina_id: doc.oficina_id,
    drive_file_id: archivo.id,
    drive_enlace: archivo.webViewLink,
    url_archivo: archivo.webViewLink,
    archivo_nombre: archivo.name,
    archivo_sha256: archivo.sha256,
    cargado_por_nombre: persona,
  });
  if (error) {
    // Duplicado: el archivo pertenece a un registro existente, no se borra.
    if (error.code === "23505") {
      return { ok: false, mensaje: "Ese archivo ya está registrado." };
    }
    await eliminarArchivo(archivo.id); // no deja el archivo huérfano
    return { ok: false, mensaje: error.message };
  }
  revalidatePath("/registros");
  revalidatePath("/documentos");
  return { ok: true, mensaje: "Archivo cargado y registro creado." };
}

/** Guarda las respuestas de un formulario electrónico (tabla interna). */
export async function enviarFormulario(
  _prev: ResultadoRegistro,
  formData: FormData,
): Promise<ResultadoRegistro> {
  let supabase: Supabase;
  try {
    supabase = await requireCapacidad(creaRegistros);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para crear registros." };
  }
  const doc = await documentoActivo(
    supabase,
    str(formData.get("documento_id")),
  );
  if (!doc || doc.tipo !== "formulario_electronico") {
    return {
      ok: false,
      mensaje: "El documento no es un formulario electrónico.",
    };
  }
  if (doc.campos_formulario.length === 0) {
    return { ok: false, mensaje: "El formulario aún no tiene campos." };
  }
  const entrada: Record<string, string> = {};
  for (const c of doc.campos_formulario) {
    entrada[c.id] = str(formData.get(`campo_${c.id}`));
  }
  const validacion = validarRespuestas(doc.campos_formulario, entrada);
  if (!validacion.ok) return validacion;

  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { error } = await supabase.from("registros").insert({
    documento_id: doc.id,
    usuario_id: user!.id,
    oficina_id: doc.oficina_id,
    datos_formulario: validacion.valor,
    cargado_por_nombre: await nombreDelUsuario(supabase, user!.id),
  });
  if (error) return { ok: false, mensaje: error.message };
  revalidatePath("/registros");
  revalidatePath("/documentos");
  return { ok: true, mensaje: "Formulario enviado." };
}

/** Cambia el estado de un registro (completar / anular). */
export async function setEstadoRegistro(formData: FormData) {
  const supabase = await requireCapacidad(creaRegistros);
  const estado = str(formData.get("estado")) as EstadoRegistro;
  const id = str(formData.get("id"));

  // Con firmas en curso el estado lo decide el flujo: completarlo o anularlo
  // aquí se saltaría la aprobación.
  const { data: enCurso, error: e1 } = await supabase
    .from("aprobacion_solicitudes")
    .select("id")
    .eq("registro_id", id)
    .eq("estado", "en_curso")
    .limit(1);
  if (e1) throw new Error(e1.message);
  if (enCurso.length > 0) throw new Error("El registro está en aprobación.");

  const { data: cambiado, error } = await supabase
    .from("registros")
    .update({ estado })
    .eq("id", id)
    .select("id");
  if (error) throw new Error(error.message);
  if (cambiado.length === 0) {
    throw new Error("No puedes cambiar el estado de este registro.");
  }

  // Notificar a los responsables de la oficina cuando el registro se
  // completa o se anula (los estados con impacto operativo).
  if (estado === "completado" || estado === "anulado") {
    const { data: reg } = await supabase
      .from("registros")
      .select("oficina_id, documentos(nombre)")
      .eq("id", id)
      .maybeSingle();
    const oficinaId = reg?.oficina_id as string | null | undefined;
    if (oficinaId) {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      const responsables = await getResponsablesIds(supabase, oficinaId);
      const destinatarios = responsables.filter((uid) => uid !== user?.id);
      const docNombre =
        (reg?.documentos as unknown as { nombre: string } | null)?.nombre ??
        "Registro";
      const etiqueta = estado === "completado" ? "completado" : "anulado";
      await emitirNotificaciones(supabase, {
        destinatarios,
        tipo:
          estado === "completado" ? "registro_completado" : "registro_anulado",
        asunto: `Registro ${etiqueta} — ${docNombre}`,
        entidadTipo: "registro",
        entidadId: id,
      });
    }
  }

  revalidatePath("/registros");
  revalidatePath("/documentos");
  revalidatePath("/notificaciones");
}

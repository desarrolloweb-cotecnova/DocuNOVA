"use server";

import { revalidatePath } from "next/cache";
import { requireCapacidad } from "@/lib/auth/roles-server";
import { createAdminClient } from "@/lib/supabase/admin";
import { apruebaTRD, elabora } from "@/lib/roles";
import { leerFilas, textoONull } from "@/lib/excel";
import { fallo, type ResultadoImport } from "@/lib/importacion";
import {
  emitirNotificaciones,
  getResponsablesIds,
} from "@/lib/notificaciones-server";
import {
  ESTADOS_DOCUMENTO,
  TIPOS_DOCUMENTO,
  type CampoFormulario,
  type EstadoDocumento,
  type TipoDocumento,
} from "@/lib/tipos";
import {
  EXTENSIONES_POR_TIPO,
  MAX_BYTES_REGISTRO,
  extensionDe,
  validarCampos,
} from "@/lib/formularios";
import {
  carpetaDelDocumento,
  documentoParaCarga,
} from "@/lib/documentos-drive";
import {
  driveConfigurado,
  eliminarArchivo,
  iniciarCargaReanudable,
  obtenerArchivo,
} from "@/lib/drive";
import { headers } from "next/headers";

type ResultadoPlantilla = { ok: boolean; mensaje: string };

/**
 * Abre la carga reanudable de la plantilla de un documento tipo formato en la
 * carpeta del documento en Drive. Solo quien elabora documentos.
 */
export async function prepararCargaPlantilla(entrada: {
  documentoId: string;
  nombre: string;
  tipo: string;
  tamano: number;
}): Promise<{ ok: true; uploadUrl: string } | { ok: false; mensaje: string }> {
  let supabase: Awaited<ReturnType<typeof requireCapacidad>>;
  try {
    supabase = await requireCapacidad(elabora);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para cargar plantillas." };
  }
  if (!driveConfigurado()) {
    return {
      ok: false,
      mensaje:
        "El Drive institucional no está configurado. Avisa al administrador.",
    };
  }
  const doc = await documentoParaCarga(supabase, entrada.documentoId);
  if (!doc || doc.tipo !== "formato") {
    return {
      ok: false,
      mensaje: "Solo los documentos tipo formato llevan plantilla.",
    };
  }
  if (!EXTENSIONES_POR_TIPO.formato.includes(extensionDe(entrada.nombre))) {
    return {
      ok: false,
      mensaje: "La plantilla debe ser PDF, Word, Excel u OpenDocument.",
    };
  }
  if (!entrada.tamano || entrada.tamano > MAX_BYTES_REGISTRO) {
    return { ok: false, mensaje: "El archivo está vacío o supera 25 MB." };
  }
  try {
    const carpetaId = await carpetaDelDocumento(supabase, doc);
    const cabeceras = await headers();
    const origen =
      cabeceras.get("origin") ??
      `https://${cabeceras.get("host") ?? "localhost"}`;
    const uploadUrl = await iniciarCargaReanudable({
      nombre: `Plantilla - ${doc.nombre}.${extensionDe(entrada.nombre)}`,
      mimeType: entrada.tipo || "application/octet-stream",
      descripcion: "Plantilla del formato (DocuNOVA)",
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

/** Asocia al documento la plantilla ya subida (y quita la anterior de Drive). */
export async function registrarPlantilla(
  _prev: ResultadoPlantilla,
  formData: FormData,
): Promise<ResultadoPlantilla> {
  let supabase: Awaited<ReturnType<typeof requireCapacidad>>;
  try {
    supabase = await requireCapacidad(elabora);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para cargar plantillas." };
  }
  const doc = await documentoParaCarga(
    supabase,
    str(formData.get("documento_id")),
  );
  if (!doc || doc.tipo !== "formato") {
    return {
      ok: false,
      mensaje: "Solo los documentos tipo formato llevan plantilla.",
    };
  }
  const driveFileId = str(formData.get("drive_file_id"));
  const archivo = driveFileId ? await obtenerArchivo(driveFileId) : null;
  const carpetaId = archivo ? await carpetaDelDocumento(supabase, doc) : null;
  if (!archivo || !carpetaId || !archivo.parents.includes(carpetaId)) {
    return { ok: false, mensaje: "El archivo no llegó a la carpeta de Drive." };
  }
  if ((archivo.size ?? 0) > MAX_BYTES_REGISTRO) {
    await eliminarArchivo(archivo.id);
    return { ok: false, mensaje: "El archivo supera 25 MB." };
  }
  const { error } = await supabase
    .from("documentos")
    .update({
      plantilla_drive_file_id: archivo.id,
      plantilla_nombre: archivo.name,
      url_plantilla: null,
    })
    .eq("id", doc.id);
  if (error) {
    await eliminarArchivo(archivo.id);
    return { ok: false, mensaje: error.message };
  }
  if (
    doc.plantilla_drive_file_id &&
    doc.plantilla_drive_file_id !== archivo.id
  ) {
    await eliminarArchivo(doc.plantilla_drive_file_id); // a la papelera (30 días)
  }
  revalidatePath("/documentos");
  return { ok: true, mensaje: "Plantilla cargada." };
}

function str(v: FormDataEntryValue | null): string {
  return typeof v === "string" ? v.trim() : "";
}

/** Nombre, tipo y campos (solo del formulario electrónico) de un documento. */
function leerDefinicion(formData: FormData):
  | { ok: false; mensaje: string }
  | {
      ok: true;
      nombre: string;
      tipo: TipoDocumento;
      campos: CampoFormulario[];
    } {
  const tipo = str(formData.get("tipo")) as TipoDocumento;
  if (!TIPOS_DOCUMENTO.includes(tipo)) {
    return { ok: false, mensaje: "Tipo de documento inválido." };
  }
  const nombre = str(formData.get("nombre"));
  if (!nombre) return { ok: false, mensaje: "El nombre es obligatorio." };
  if (tipo !== "formulario_electronico") {
    return { ok: true, nombre, tipo, campos: [] };
  }
  let crudo: unknown;
  try {
    crudo = JSON.parse(str(formData.get("campos")) || "[]");
  } catch {
    return { ok: false, mensaje: "La definición del formulario no es válida." };
  }
  const campos = validarCampos(crudo);
  if (!campos.ok) return campos;
  if (campos.valor.length === 0) {
    return { ok: false, mensaje: "Agrega al menos un campo al formulario." };
  }
  return { ok: true, nombre, tipo, campos: campos.valor };
}

/** Crea un documento (definición) en estado borrador. */
export async function crearDocumento(
  _prev: { ok: boolean; mensaje: string },
  formData: FormData,
): Promise<{ ok: boolean; mensaje: string; id?: string }> {
  let supabase: Awaited<ReturnType<typeof requireCapacidad>>;
  try {
    supabase = await requireCapacidad(elabora);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para crear documentos." };
  }
  const definicion = leerDefinicion(formData);
  if (!definicion.ok) return definicion;
  const { nombre, tipo, campos } = definicion;
  const { data: serie } = await supabase
    .from("series")
    .select("nivel")
    .eq("id", str(formData.get("serie_id")))
    .eq("oficina_id", str(formData.get("oficina_id")))
    .maybeSingle();
  if (serie?.nivel !== "tipo") {
    return {
      ok: false,
      mensaje: "El documento debe crearse en un tipo documental de la TRD.",
    };
  }

  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { data: creado, error } = await supabase
    .from("documentos")
    .insert({
      oficina_id: str(formData.get("oficina_id")),
      serie_id: str(formData.get("serie_id")),
      nombre,
      tipo,
      campos_formulario: campos,
      creado_por: user?.id ?? null,
    })
    .select("id")
    .single();
  if (error) return { ok: false, mensaje: error.message };
  revalidatePath("/documentos");
  return {
    ok: true,
    id: creado.id,
    mensaje:
      tipo === "formato"
        ? "Documento creado. Ahora sube la plantilla con «Subir plantilla»."
        : "Documento creado.",
  };
}

/** Edita nombre, tipo y campos. Con registros, el tipo ya no cambia. */
export async function editarDocumento(
  _prev: { ok: boolean; mensaje: string },
  formData: FormData,
): Promise<{ ok: boolean; mensaje: string }> {
  let supabase: Awaited<ReturnType<typeof requireCapacidad>>;
  try {
    supabase = await requireCapacidad(elabora);
  } catch {
    return { ok: false, mensaje: "No tienes permiso para editar documentos." };
  }
  const definicion = leerDefinicion(formData);
  if (!definicion.ok) return definicion;
  const { nombre, tipo, campos } = definicion;

  const id = str(formData.get("id"));
  const { data: doc } = await supabase
    .from("documentos")
    .select("tipo")
    .eq("id", id)
    .maybeSingle();
  if (!doc) return { ok: false, mensaje: "El documento no existe." };

  if (doc.tipo !== tipo) {
    // El gestor no ve por RLS los registros de otros: se cuentan con la clave
    // de servicio.
    const cliente = process.env.SUPABASE_SERVICE_ROLE_KEY
      ? createAdminClient()
      : supabase;
    const { count, error } = await cliente
      .from("registros")
      .select("id", { count: "exact", head: true })
      .eq("documento_id", id);
    if (error) return { ok: false, mensaje: error.message };
    if (count) {
      return {
        ok: false,
        mensaje:
          "El tipo no se puede cambiar: el documento ya tiene registros diligenciados.",
      };
    }
  }

  const { error } = await supabase
    .from("documentos")
    .update({
      nombre,
      tipo,
      ...(tipo === "formulario_electronico"
        ? { campos_formulario: campos }
        : {}),
    })
    .eq("id", id);
  if (error) return { ok: false, mensaje: error.message };
  revalidatePath("/documentos");
  return { ok: true, mensaje: "Documento actualizado." };
}

/** Cambia el estado de un documento (activar/archivar) — solo aprobador. */
export async function setEstadoDocumento(formData: FormData) {
  const supabase = await requireCapacidad(apruebaTRD);
  const estado = str(formData.get("estado")) as EstadoDocumento;
  const id = str(formData.get("id"));

  const { error } = await supabase
    .from("documentos")
    .update({ estado })
    .eq("id", id);
  if (error) throw new Error(error.message);

  // Notificar a los responsables de la oficina cuando el documento se activa
  // o se archiva (los estados con impacto operativo).
  if (estado === "activo" || estado === "archivado") {
    const { data: doc } = await supabase
      .from("documentos")
      .select("oficina_id, nombre")
      .eq("id", id)
      .maybeSingle();
    if (doc?.oficina_id) {
      const {
        data: { user },
      } = await supabase.auth.getUser();
      const responsables = await getResponsablesIds(supabase, doc.oficina_id);
      const destinatarios = responsables.filter((uid) => uid !== user?.id);
      const etiqueta = estado === "activo" ? "activado" : "archivado";
      await emitirNotificaciones(supabase, {
        destinatarios,
        tipo:
          estado === "activo" ? "documento_activado" : "documento_archivado",
        asunto: `Documento ${etiqueta} — ${doc.nombre ?? id}`,
        entidadTipo: "documento",
        entidadId: id,
      });
    }
  }

  revalidatePath("/documentos");
  revalidatePath("/notificaciones");
}

/** Elimina un documento — solo aprobador. */
export async function eliminarDocumento(formData: FormData) {
  const supabase = await requireCapacidad(apruebaTRD);
  const { error } = await supabase
    .from("documentos")
    .delete()
    .eq("id", str(formData.get("id")));
  if (error) throw new Error(error.message);
  revalidatePath("/documentos");
}

/**
 * Carga masiva de documentos desde Excel (archivo global): cada fila es un
 * documento de una oficina identificada por su código. Hace upsert por
 * (oficina, código); si el código va vacío, siempre inserta uno nuevo.
 */
export async function importarDocumentos(
  _prev: ResultadoImport,
  formData: FormData,
): Promise<ResultadoImport> {
  let supabase: Awaited<ReturnType<typeof requireCapacidad>>;
  try {
    supabase = await requireCapacidad(apruebaTRD);
  } catch {
    return fallo("No tienes permiso para cargar documentos.");
  }

  const archivo = formData.get("archivo");
  if (!(archivo instanceof File) || archivo.size === 0) {
    return fallo("No se recibió ningún archivo.");
  }

  let filas: Record<string, string>[];
  try {
    filas = await leerFilas(archivo);
  } catch {
    return fallo("No se pudo leer el archivo. ¿Es un Excel válido?");
  }
  if (filas.length === 0) return fallo("El archivo no tiene filas de datos.");

  const {
    data: { user },
  } = await supabase.auth.getUser();

  const cacheOficina = new Map<string, string | null>();
  async function oficinaId(codigo: string): Promise<string | null> {
    if (cacheOficina.has(codigo)) return cacheOficina.get(codigo)!;
    const { data } = await supabase
      .from("oficinas")
      .select("id")
      .eq("codigo", codigo)
      .maybeSingle();
    const id = data?.id ?? null;
    cacheOficina.set(codigo, id);
    return id;
  }

  let creados = 0;
  let omitidos = 0;
  const errores: string[] = [];

  for (let i = 0; i < filas.length; i++) {
    const f = filas[i];
    const linea = i + 2;
    try {
      if (!f.oficina_codigo || !f.nombre || !f.tipo) {
        errores.push(`Fila ${linea}: faltan campos obligatorios.`);
        continue;
      }
      const tipo = f.tipo.toLowerCase() as TipoDocumento;
      if (!TIPOS_DOCUMENTO.includes(tipo)) {
        errores.push(
          `Fila ${linea}: tipo inválido "${f.tipo}" (consulta, formato o formulario_electronico).`,
        );
        continue;
      }
      const estado = (f.estado?.toLowerCase() || "borrador") as EstadoDocumento;
      if (!ESTADOS_DOCUMENTO.includes(estado)) {
        errores.push(`Fila ${linea}: estado inválido "${f.estado}".`);
        continue;
      }
      const ofId = await oficinaId(f.oficina_codigo);
      if (!ofId) {
        errores.push(
          `Fila ${linea}: no existe la oficina "${f.oficina_codigo}".`,
        );
        continue;
      }

      let serie_id: string | null = null;
      if (f.serie_codigo) {
        const { data: serie } = await supabase
          .from("series")
          .select("id")
          .eq("oficina_id", ofId)
          .eq("codigo", f.serie_codigo)
          .limit(1)
          .maybeSingle();
        if (!serie) {
          errores.push(
            `Fila ${linea}: no se encontró la serie "${f.serie_codigo}" en la oficina.`,
          );
          continue;
        }
        serie_id = serie.id;
      }

      const fila = {
        oficina_id: ofId,
        serie_id,
        codigo: textoONull(f.codigo),
        nombre: f.nombre,
        tipo,
        estado,
        url_plantilla: textoONull(f.url_plantilla),
        creado_por: user?.id ?? null,
      };

      // Solo se agregan documentos nuevos: si el código ya existe en la oficina,
      // se omite. Los creados en la web no llevan código: se comparan por nombre
      // dentro de la misma serie.
      let busqueda = supabase
        .from("documentos")
        .select("id")
        .eq("oficina_id", ofId);
      if (fila.codigo) {
        busqueda = busqueda.eq("codigo", fila.codigo);
      } else {
        busqueda = busqueda.eq("nombre", fila.nombre);
        busqueda = serie_id
          ? busqueda.eq("serie_id", serie_id)
          : busqueda.is("serie_id", null);
      }
      const { data: existentes, error: errorBusqueda } =
        await busqueda.limit(1);
      if (errorBusqueda) throw new Error(errorBusqueda.message);
      if (existentes.length > 0) {
        omitidos++;
        continue;
      }
      const { error } = await supabase.from("documentos").insert(fila);
      if (error) throw new Error(error.message);
      creados++;
    } catch (e) {
      errores.push(`Fila ${linea}: ${(e as Error).message}`);
    }
  }

  revalidatePath("/documentos");
  return { ok: true, creados, actualizados: 0, omitidos, errores };
}

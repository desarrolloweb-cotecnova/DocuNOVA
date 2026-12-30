import "server-only";
import type { createClient } from "@/lib/supabase/server";
import {
  asegurarCarpeta,
  asegurarRutaCarpetas,
  obtenerArchivo,
} from "@/lib/drive";
import type { CampoFormulario, TipoDocumento } from "@/lib/tipos";

type Supabase = Awaited<ReturnType<typeof createClient>>;

export type DocumentoCarga = {
  id: string;
  nombre: string;
  tipo: TipoDocumento;
  estado: string;
  oficina_id: string;
  drive_carpeta_id: string | null;
  plantilla_drive_file_id: string | null;
  campos_formulario: CampoFormulario[];
  oficinas: { nombre: string; unidades: { nombre: string } | null } | null;
};

/** Documento con lo necesario para cargar archivos (la RLS decide si se ve). */
export async function documentoParaCarga(
  supabase: Supabase,
  id: string,
): Promise<DocumentoCarga | null> {
  const { data } = await supabase
    .from("documentos")
    .select(
      "id, nombre, tipo, estado, oficina_id, drive_carpeta_id, plantilla_drive_file_id, campos_formulario, oficinas(nombre, unidades(nombre))",
    )
    .eq("id", id)
    .maybeSingle();
  return data as unknown as DocumentoCarga | null;
}

/**
 * Carpeta de Drive del documento: `Proceso / Oficina / Documento` (CA-5). Se
 * crea en la primera carga y se guarda en el documento si el usuario puede
 * editarlo; si no (RLS), se vuelve a resolver por nombre la próxima vez. Si la
 * guardada está en la papelera se crea otra: Drive borraría lo que se suba ahí.
 */
export async function carpetaDelDocumento(
  supabase: Supabase,
  doc: DocumentoCarga,
): Promise<string> {
  if (doc.drive_carpeta_id) {
    const guardada = await obtenerArchivo(doc.drive_carpeta_id);
    if (guardada && !guardada.enPapelera) return guardada.id;
  }
  const carpeta = await asegurarRutaCarpetas([
    "Documentos",
    doc.oficinas?.unidades?.nombre ?? "Sin proceso",
    doc.oficinas?.nombre ?? "Sin oficina",
    doc.nombre,
  ]);
  await supabase
    .from("documentos")
    .update({ drive_carpeta_id: carpeta })
    .eq("id", doc.id);
  return carpeta;
}

/**
 * Carpeta de una persona dentro de la del documento:
 * Proceso / Oficina / Documento / <Nombre de quien sube>.
 */
export async function carpetaDePersona(
  supabase: Supabase,
  doc: DocumentoCarga,
  persona: string,
): Promise<string> {
  return asegurarCarpeta(persona, await carpetaDelDocumento(supabase, doc));
}

"use server";

import { revalidatePath } from "next/cache";
import { requireCapacidad } from "@/lib/auth/roles-server";
import { apruebaTRD } from "@/lib/roles";
import type { ResultadoCorrespondencia } from "../actions";

function str(v: FormDataEntryValue | null): string {
  return typeof v === "string" ? v.trim() : "";
}

function resultado(
  error: { code?: string; message: string } | null,
  exito: string,
): ResultadoCorrespondencia {
  if (error) {
    return {
      ok: false,
      mensaje:
        error.code === "23505"
          ? "Ya existe."
          : `No se pudo guardar: ${error.message}`,
    };
  }
  revalidatePath("/correspondencia", "layout");
  return { ok: true, mensaje: exito };
}

export async function agregarVentanilla(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const supabase = await requireCapacidad(apruebaTRD);
  const { error } = await supabase
    .from("correspondencia_ventanilla")
    .insert({ usuario_id: str(formData.get("usuario_id")) });
  return resultado(error, "Usuario agregado a la ventanilla.");
}

export async function quitarVentanilla(formData: FormData) {
  const supabase = await requireCapacidad(apruebaTRD);
  const { error } = await supabase
    .from("correspondencia_ventanilla")
    .delete()
    .eq("usuario_id", str(formData.get("usuario_id")));
  if (error) throw new Error(error.message);
  revalidatePath("/correspondencia", "layout");
}

/** Crea (sin `id`) o modifica un plazo. No recalcula lo ya radicado. */
export async function guardarPlazo(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const supabase = await requireCapacidad(apruebaTRD);
  const id = str(formData.get("id"));
  const dias = Number(str(formData.get("dias_habiles")));
  const nombre = str(formData.get("nombre"));
  if (!nombre || !Number.isInteger(dias) || dias < 1 || dias > 365) {
    return {
      ok: false,
      mensaje: "Escribe el nombre y un plazo entre 1 y 365 días hábiles.",
    };
  }
  const fila = {
    nombre,
    dias_habiles: dias,
    activo: !id || formData.get("activo") === "on",
  };
  const { error } = id
    ? await supabase.from("correspondencia_plazos").update(fila).eq("id", id)
    : await supabase.from("correspondencia_plazos").insert(fila);
  return resultado(error, "Plazo guardado.");
}

export async function agregarFestivo(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const supabase = await requireCapacidad(apruebaTRD);
  const { error } = await supabase.from("festivos").insert({
    fecha: str(formData.get("fecha")),
    nombre: str(formData.get("nombre")),
  });
  return resultado(error, "Festivo agregado.");
}

export async function quitarFestivo(formData: FormData) {
  const supabase = await requireCapacidad(apruebaTRD);
  const { error } = await supabase
    .from("festivos")
    .delete()
    .eq("fecha", str(formData.get("fecha")));
  if (error) throw new Error(error.message);
  revalidatePath("/correspondencia", "layout");
}

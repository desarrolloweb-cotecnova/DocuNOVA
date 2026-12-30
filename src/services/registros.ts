import { createClient } from "@/lib/supabase/server";
import type { CampoFormulario, EstadoRegistro } from "@/lib/tipos";

/** Registro con el nombre de su documento y oficina. */
export type RegistroListado = {
  id: string;
  documento_id: string;
  usuario_id: string;
  oficina_id: string | null;
  url_archivo: string | null;
  drive_enlace: string | null;
  cargado_por_nombre: string | null;
  estado: EstadoRegistro;
  creado_en: string;
  documento_nombre: string | null;
  oficina_nombre: string | null;
  /** Tiene un flujo de firmas en curso: su estado lo decide ese flujo. */
  en_aprobacion: boolean;
};

type RegistroRow = Omit<
  RegistroListado,
  "documento_nombre" | "oficina_nombre" | "en_aprobacion"
> & {
  aprobacion_solicitudes: { estado: string }[] | null;
  documentos: { nombre: string } | null;
  oficinas: { nombre: string } | null;
};

function mapRegistro(row: RegistroRow): RegistroListado {
  const { documentos, oficinas, aprobacion_solicitudes, ...rest } = row;
  return {
    ...rest,
    documento_nombre: documentos?.nombre ?? null,
    oficina_nombre: oficinas?.nombre ?? null,
    en_aprobacion: (aprobacion_solicitudes ?? []).some(
      (s) => s.estado === "en_curso",
    ),
  };
}

const SELECT =
  "id, documento_id, usuario_id, oficina_id, url_archivo, drive_enlace, cargado_por_nombre, estado, creado_en, documentos(nombre), oficinas(nombre), aprobacion_solicitudes(estado)";

/** Registros creados por el usuario autenticado. */
export async function listRegistrosDelUsuario(): Promise<RegistroListado[]> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return [];

  const { data } = await supabase
    .from("registros")
    .select(SELECT)
    .eq("usuario_id", user.id)
    .order("creado_en", { ascending: false });
  return (data as unknown as RegistroRow[] | null)?.map(mapRegistro) ?? [];
}

/** Registros de una oficina (la RLS decide qué filas ve cada rol). */
export async function listRegistrosPorOficina(
  oficinaId: string,
): Promise<RegistroListado[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("registros")
    .select(SELECT)
    .eq("oficina_id", oficinaId)
    .order("creado_en", { ascending: false });
  return (data as unknown as RegistroRow[] | null)?.map(mapRegistro) ?? [];
}

/** Últimos N registros del usuario (para el panel). */
export async function listRegistrosRecientes(
  limite = 5,
): Promise<RegistroListado[]> {
  const todos = await listRegistrosDelUsuario();
  return todos.slice(0, limite);
}

/** Lo diligenciado o adjuntado en un documento (la RLS decide qué filas ve). */
export type RegistroDeDocumento = {
  id: string;
  usuario_id: string;
  estado: EstadoRegistro;
  creado_en: string;
  cargado_por_nombre: string | null;
  drive_enlace: string | null;
  archivo_nombre: string | null;
  datos_formulario: Record<string, unknown>;
  /** Preguntas tal como estaban al diligenciar. */
  formulario_campos: CampoFormulario[];
};

export async function listRegistrosPorDocumento(
  documentoId: string,
): Promise<RegistroDeDocumento[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("registros")
    .select(
      "id, usuario_id, estado, creado_en, cargado_por_nombre, drive_enlace, archivo_nombre, datos_formulario, formulario_campos",
    )
    .eq("documento_id", documentoId)
    .order("creado_en", { ascending: false });
  return (data as RegistroDeDocumento[] | null) ?? [];
}

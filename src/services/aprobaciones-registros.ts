import { createClient } from "@/lib/supabase/server";
import type { EstadoPaso, EstadoSolicitud } from "@/lib/tipos";

export type PasoFlujo = {
  id: string;
  orden: number;
  aprobador_id: string;
  estado: EstadoPaso;
  comentario: string | null;
  decidido_en: string | null;
  aprobador: string;
};

export type FirmaFlujo = {
  paso_id: string;
  firmante_nombre: string;
  rol: string;
  tipo_firma: string;
  hash_sha256: string;
  ip: string | null;
  firmado_en: string;
};

export type FlujoRegistro = {
  id: string;
  registro_id: string;
  estado: EstadoSolicitud;
  paso_actual: number;
  creado_en: string;
  pasos: PasoFlujo[];
  firmas: FirmaFlujo[];
};

type FilaSolicitud = Omit<FlujoRegistro, "pasos" | "firmas"> & {
  aprobacion_pasos: (Omit<PasoFlujo, "aprobador"> & {
    aprobador_nombre: string | null;
  })[];
  firmas: FirmaFlujo[];
};

/** Último flujo de aprobación de cada registro (la RLS limita a los implicados). */
export async function flujosPorRegistro(
  registroIds: string[],
): Promise<Map<string, FlujoRegistro>> {
  const mapa = new Map<string, FlujoRegistro>();
  if (registroIds.length === 0) return mapa;
  const supabase = await createClient();
  const { data } = await supabase
    .from("aprobacion_solicitudes")
    .select(
      "id, registro_id, estado, paso_actual, creado_en, aprobacion_pasos(id, orden, aprobador_id, estado, comentario, decidido_en, aprobador_nombre), firmas(paso_id, firmante_nombre, rol, tipo_firma, hash_sha256, ip, firmado_en)",
    )
    .in("registro_id", registroIds)
    .order("creado_en", { ascending: false });

  for (const s of (data as unknown as FilaSolicitud[] | null) ?? []) {
    if (mapa.has(s.registro_id)) continue; // ya está el más reciente
    mapa.set(s.registro_id, {
      id: s.id,
      registro_id: s.registro_id,
      estado: s.estado,
      paso_actual: s.paso_actual,
      creado_en: s.creado_en,
      pasos: s.aprobacion_pasos
        .map(({ aprobador_nombre, ...p }) => ({
          ...p,
          aprobador: aprobador_nombre ?? "Usuario",
        }))
        .sort((a, b) => a.orden - b.orden),
      firmas: s.firmas,
    });
  }
  return mapa;
}

export type PendienteFirma = {
  solicitud_id: string;
  registro_id: string;
  documento_id: string;
  documento_nombre: string;
  autor: string | null;
  orden: number;
  total: number;
  enviado_en: string;
};

type FilaPendiente = {
  orden: number;
  aprobacion_solicitudes: {
    id: string;
    estado: EstadoSolicitud;
    paso_actual: number;
    creado_en: string;
    registro_id: string;
    aprobacion_pasos: { id: string }[];
    registros: {
      cargado_por_nombre: string | null;
      documento_id: string;
      documentos: { nombre: string } | null;
    } | null;
  };
};

/** Lo que espera la firma del usuario autenticado (su paso es el actual). */
export async function listPendientesDeMiFirma(): Promise<PendienteFirma[]> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return [];
  const { data } = await supabase
    .from("aprobacion_pasos")
    .select(
      "orden, aprobacion_solicitudes!inner(id, estado, paso_actual, creado_en, registro_id, aprobacion_pasos(id), registros(cargado_por_nombre, documento_id, documentos(nombre)))",
    )
    .eq("aprobador_id", user.id)
    .eq("estado", "pendiente");

  return ((data as unknown as FilaPendiente[] | null) ?? [])
    .filter(
      (p) =>
        p.aprobacion_solicitudes.estado === "en_curso" &&
        p.aprobacion_solicitudes.paso_actual === p.orden,
    )
    .map((p) => {
      const s = p.aprobacion_solicitudes;
      return {
        solicitud_id: s.id,
        registro_id: s.registro_id,
        documento_id: s.registros?.documento_id ?? "",
        documento_nombre: s.registros?.documentos?.nombre ?? "Documento",
        autor: s.registros?.cargado_por_nombre ?? null,
        orden: p.orden,
        total: s.aprobacion_pasos.length,
        enviado_en: s.creado_en,
      };
    })
    .sort((a, b) => a.enviado_en.localeCompare(b.enviado_en));
}

/** Usuarios activos que pueden aprobar (solo id y nombre; ver 0019). */
export async function listAprobadores(): Promise<
  { id: string; nombre: string }[]
> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("listar_aprobadores");
  return ((data as { usuario_id: string; nombre: string }[] | null) ?? []).map(
    (u) => ({ id: u.usuario_id, nombre: u.nombre }),
  );
}

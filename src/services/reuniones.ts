import { createClient } from "@/lib/supabase/server";
import {
  actaInicial,
  debeAprobar,
  normalizarActa,
  type ContenidoActa,
  type Participante,
  type PersonaDirectorio,
  type Reunion,
} from "@/lib/reuniones";

const CAMPOS =
  "id, tipo_id, unidad_id, asunto, inicio, fin, modalidad, lugar, estado, repeticion_id, " +
  "convocante_id, convocante_nombre, encargado_id, encargado_nombre, cancelacion_motivo, " +
  "anio, consecutivo, calendar_en, calendar_error, reunion_tipos(nombre), unidades(nombre)";

type Fila = Omit<Reunion, "tipo_nombre" | "unidad_nombre"> & {
  reunion_tipos: { nombre: string } | null;
  unidades: { nombre: string } | null;
};

function mapa({ reunion_tipos, unidades, ...r }: Fila): Reunion {
  return {
    ...r,
    tipo_nombre: reunion_tipos?.nombre ?? "",
    unidad_nombre: unidades?.nombre ?? "",
  };
}

export type TipoReunion = { id: string; nombre: string; activo: boolean };

export async function listTiposReunion(): Promise<TipoReunion[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("reunion_tipos")
    .select("id, nombre, activo")
    .order("nombre");
  return data ?? [];
}

export async function puedeConvocar(): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("puede_convocar_reuniones");
  return data === true;
}

export async function puedeGestionarReunion(id: string): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("puede_gestionar_reunion", { p_id: id });
  return data === true;
}

export async function listDirectorio(): Promise<PersonaDirectorio[]> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("listar_directorio_reuniones");
  return (data as PersonaDirectorio[] | null) ?? [];
}

export async function listFestivos(desde: string): Promise<string[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("festivos")
    .select("fecha")
    .gte("fecha", desde);
  return (data ?? []).map((f) => f.fecha as string);
}

/** Programación entre dos instantes (visible para toda la institución). */
export async function listAgenda(
  desde: string,
  hasta: string | null,
  limite = 500,
): Promise<{ filas: Reunion[]; error: boolean }> {
  const supabase = await createClient();
  let consulta = supabase
    .from("reuniones")
    .select(CAMPOS)
    .neq("estado", "cancelada")
    .gte("inicio", desde)
    .order("inicio")
    .limit(limite);
  if (hasta) consulta = consulta.lt("inicio", hasta);
  const { data, error } = await consulta;
  return {
    filas: ((data as unknown as Fila[] | null) ?? []).map(mapa),
    error: !!error,
  };
}

export type PendienteReunion = Pick<
  Reunion,
  "id" | "asunto" | "inicio" | "estado"
>;
export type Pendientes = {
  porResponder: PendienteReunion[];
  porAprobar: PendienteReunion[];
  porRedactar: PendienteReunion[];
};

/** Lo que el usuario tiene por hacer en el módulo. */
export async function getMisPendientes(): Promise<Pendientes> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { porResponder: [], porAprobar: [], porRedactar: [] };

  const ahora = new Date().toISOString();
  const campos = "id, asunto, inicio, estado";
  const [responder, revision, redactar] = await Promise.all([
    supabase
      .from("reunion_participantes")
      .select(`reuniones!inner(${campos})`)
      .eq("usuario_id", user.id)
      .eq("respuesta", "pendiente")
      .eq("reuniones.estado", "programada")
      .gt("reuniones.inicio", ahora),
    supabase
      .from("reunion_participantes")
      .select(
        `clase, asistio, respuesta, reuniones!inner(${campos}, reunion_actas(ronda), reunion_aprobaciones(ronda, usuario_id))`,
      )
      .eq("usuario_id", user.id)
      .eq("clase", "convocado")
      .eq("reuniones.estado", "en_revision"),
    supabase
      .from("reuniones")
      .select(campos)
      .eq("encargado_id", user.id)
      .or(`estado.eq.en_acta,and(estado.eq.programada,fin.lt.${ahora})`)
      .order("inicio"),
  ]);

  type EnRevision = Pick<Participante, "clase" | "asistio" | "respuesta"> & {
    reuniones: PendienteReunion & {
      reunion_actas: { ronda: number } | null;
      reunion_aprobaciones: { ronda: number; usuario_id: string }[];
    };
  };
  const orden = (a: PendienteReunion, b: PendienteReunion) =>
    a.inicio.localeCompare(b.inicio);
  return {
    porResponder: (
      (responder.data as unknown as { reuniones: PendienteReunion }[] | null) ??
      []
    )
      .map((p) => p.reuniones)
      .sort(orden),
    porAprobar: ((revision.data as unknown as EnRevision[] | null) ?? [])
      .filter(
        (p) =>
          debeAprobar(p) &&
          !p.reuniones.reunion_aprobaciones.some(
            (a) =>
              a.usuario_id === user.id &&
              a.ronda === p.reuniones.reunion_actas?.ronda,
          ),
      )
      .map((p) => p.reuniones)
      .sort(orden),
    porRedactar: (redactar.data as PendienteReunion[] | null) ?? [],
  };
}

export type Observacion = {
  id: string;
  ronda: number;
  autor_id: string;
  autor_nombre: string;
  texto: string;
  aceptada: boolean | null;
  respuesta: string | null;
  creado_en: string;
};
export type Aprobacion = {
  ronda: number;
  usuario_id: string;
  usuario_nombre: string;
  aprobado_en: string;
};
export type DetalleActa = {
  orden_dia: string[];
  enlace_virtual: string | null;
  enlace_de_meet: boolean;
  version: number;
  ronda: number;
  sha256: string | null;
  aprobada_en: string | null;
  /** Lo guardado o, si aún no hay nada, el acta inicial. */
  contenido: ContenidoActa;
  guardada: boolean;
};
export type DetalleReunion = {
  r: Reunion;
  /** Nulo: el usuario solo puede ver la programación. */
  acta: DetalleActa | null;
  participantes: Participante[];
};

export async function getReunion(id: string): Promise<DetalleReunion | null> {
  const supabase = await createClient();
  const [reunion, acta, participantes] = await Promise.all([
    supabase.from("reuniones").select(CAMPOS).eq("id", id).maybeSingle(),
    supabase
      .from("reunion_actas")
      .select(
        "orden_dia, enlace_virtual, enlace_de_meet, contenido, version, ronda, sha256, aprobada_en",
      )
      .eq("reunion_id", id)
      .maybeSingle(),
    supabase
      .from("reunion_participantes")
      .select("id, usuario_id, nombre, cargo, email, clase, respuesta, asistio")
      .eq("reunion_id", id)
      .order("orden"),
  ]);
  if (!reunion.data) return null;
  const r = mapa(reunion.data as unknown as Fila);
  const personas = (participantes.data as Participante[] | null) ?? [];
  if (!acta.data) return { r, acta: null, participantes: personas };
  const { contenido, ...resto } = acta.data;
  return {
    r,
    participantes: personas,
    acta: {
      ...resto,
      guardada: contenido !== null,
      contenido: contenido
        ? normalizarActa(contenido)
        : actaInicial(r, resto.orden_dia, personas),
    },
  };
}

export async function getAprobaciones(
  id: string,
  ronda: number,
): Promise<Aprobacion[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("reunion_aprobaciones")
    .select("ronda, usuario_id, usuario_nombre, aprobado_en")
    .eq("reunion_id", id)
    .eq("ronda", ronda)
    .order("aprobado_en");
  return data ?? [];
}

export async function getSeguimiento(id: string): Promise<{
  excusas: Record<string, string>;
  observaciones: Observacion[];
  bitacora: {
    id: number;
    actor_nombre: string;
    accion: string;
    detalle: string | null;
    creado_en: string;
  }[];
}> {
  const supabase = await createClient();
  const [excusas, observaciones, bitacora] = await Promise.all([
    supabase
      .from("reunion_excusas")
      .select("usuario_id, motivo")
      .eq("reunion_id", id),
    supabase
      .from("reunion_observaciones")
      .select(
        "id, ronda, autor_id, autor_nombre, texto, aceptada, respuesta, creado_en",
      )
      .eq("reunion_id", id)
      .order("creado_en"),
    supabase
      .from("reunion_bitacora")
      .select("id, actor_nombre, accion, detalle, creado_en")
      .eq("reunion_id", id)
      .order("id", { ascending: false }),
  ]);
  return {
    excusas: Object.fromEntries(
      (excusas.data ?? []).map((e) => [e.usuario_id, e.motivo]),
    ),
    observaciones: (observaciones.data as Observacion[] | null) ?? [],
    bitacora: bitacora.data ?? [],
  };
}

export type FiltrosActas = {
  q: string;
  tipo: string;
  proceso: string;
  anio: string;
};
export const ACTAS_POR_PAGINA = 25;

/** Archivo de actas que el usuario puede ver (CA-13). */
export async function listActas(
  f: FiltrosActas & { pagina: number },
): Promise<{ filas: Reunion[]; total: number; error: boolean }> {
  const supabase = await createClient();
  const desde = (f.pagina - 1) * ACTAS_POR_PAGINA;
  // La unión interna con reunion_actas aplica su RLS: solo las que puede ver.
  let consulta = supabase
    .from("reuniones")
    .select(`${CAMPOS}, reunion_actas!inner(ronda)`, { count: "exact" })
    .in("estado", ["en_revision", "aprobada"]);
  if (f.q) {
    const { data, error } = await supabase.rpc("buscar_actas", {
      p_texto: f.q,
    });
    if (error) return { filas: [], total: 0, error: true };
    // Un id por coincidencia viaja en la URL: se acota a las primeras 150.
    consulta = consulta.in("id", ((data as string[]) ?? []).slice(0, 150));
  }
  if (f.tipo) consulta = consulta.eq("tipo_id", f.tipo);
  if (f.proceso) consulta = consulta.eq("unidad_id", f.proceso);
  if (f.anio) consulta = consulta.eq("anio", f.anio);
  const { data, count, error } = await consulta
    .order("inicio", { ascending: false })
    .range(desde, desde + ACTAS_POR_PAGINA - 1);
  return {
    filas: ((data as unknown as Fila[] | null) ?? []).map(mapa),
    total: count ?? 0,
    error: !!error,
  };
}

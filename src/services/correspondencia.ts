import { createClient } from "@/lib/supabase/server";
import { diaISO } from "@/lib/fechas";
import {
  limpiarBusqueda,
  type Correspondencia,
  type EventoCorrespondencia,
  type FirmaCorrespondencia,
  type Participante,
  type PasoCorrespondencia,
} from "@/lib/correspondencia";
import { listAprobadores } from "@/services/aprobaciones-registros";

const COLUMNAS =
  "id, sentido, es_proyecto, estado, radicado, radicado_en, tipo, plazo_id, serie_id, remitente, remitente_tipo, remitente_documento, destinatario, destinatario_tipo, destinatario_documento, destino_oficina_id, formato, referencia, contacto, asunto, descripcion, medio, folios, anexos, oficina_id, responsable_id, responsable_nombre, vence_en, respuesta_a, ronda, paso_actual, cierre_motivo, cerrado_en, drive_file_id, archivo_sha256, creado_por, creado_por_nombre, creado_en";

export const POR_PAGINA = 25;

export const VISTAS = {
  abiertas: "Abiertas",
  por_repartir: "Por repartir",
  por_vencer: "Por vencer",
  vencidas: "Vencidas",
  por_radicar: "Por radicar salida",
  entrada: "Entradas",
  salida: "Salidas",
  interna: "Internas",
  todas: "Todas",
} as const;
export type Vista = keyof typeof VISTAS;

export type CorrespondenciaListado = Correspondencia & {
  oficina_nombre: string | null;
};

/** Hoy en Colombia y hasta qué día se considera "por vencer" (3 días hábiles). */
export async function getLimitesPlazo(): Promise<{
  hoy: string;
  limite: string;
}> {
  const supabase = await createClient();
  const hoy = diaISO(new Date());
  const { data } = await supabase.rpc("limite_por_vencer_correspondencia");
  return { hoy, limite: (data as string | null) ?? hoy };
}

/** Bandeja paginada (la RLS limita a lo que el usuario puede ver). */
export async function listCorrespondencia(filtros: {
  vista: Vista;
  q: string;
  pagina: number;
  hoy: string;
  limite: string;
}): Promise<{
  filas: CorrespondenciaListado[];
  total: number;
  error: boolean;
}> {
  const supabase = await createClient();
  const { vista, pagina, hoy, limite } = filtros;
  let consulta = supabase
    .from("correspondencia")
    .select(`${COLUMNAS}, oficinas(nombre)`, { count: "exact" });

  if (vista === "abiertas") {
    consulta = consulta.not("estado", "in", "(cerrada,enviada,anulada)");
  } else if (vista === "por_repartir") {
    consulta = consulta.eq("estado", "radicada");
  } else if (vista === "por_radicar") {
    consulta = consulta.eq("estado", "aprobada");
  } else if (vista === "vencidas") {
    consulta = consulta
      .in("estado", ["radicada", "en_tramite"])
      .lt("vence_en", hoy);
  } else if (vista === "por_vencer") {
    consulta = consulta
      .in("estado", ["radicada", "en_tramite"])
      .gte("vence_en", hoy)
      .lte("vence_en", limite);
  } else if (vista !== "todas") {
    consulta = consulta.eq("sentido", vista);
  }

  const q = limpiarBusqueda(filtros.q);
  if (q) {
    consulta = consulta.or(
      [
        "radicado",
        "asunto",
        "remitente",
        "destinatario",
        "referencia",
        "remitente_documento",
        "destinatario_documento",
      ]
        .map((c) => `${c}.ilike.%${q}%`)
        .join(","),
    );
  }
  // Lo que tiene plazo, primero lo más urgente; el resto, lo más reciente.
  if (vista === "vencidas" || vista === "por_vencer") {
    consulta = consulta.order("vence_en");
  }
  const { data, count, error } = await consulta
    .order("creado_en", { ascending: false })
    .range((pagina - 1) * POR_PAGINA, pagina * POR_PAGINA - 1);

  const filas = (
    (data as unknown as
      (Correspondencia & { oficinas: { nombre: string } | null })[] | null) ??
    []
  ).map(({ oficinas, ...c }) => ({
    ...c,
    oficina_nombre: oficinas?.nombre ?? null,
  }));
  return { filas, total: count ?? 0, error: Boolean(error) };
}

/** Id de la comunicación con ese radicado, si el usuario puede verla. */
export async function getIdPorRadicado(
  radicado: string,
): Promise<string | null> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia")
    .select("id")
    .eq("radicado", radicado)
    .maybeSingle();
  return data?.id ?? null;
}

/** Contadores del tablero. */
export async function getResumenCorrespondencia(limites: {
  hoy: string;
  limite: string;
}) {
  const supabase = await createClient();
  const contar = () =>
    supabase
      .from("correspondencia")
      .select("id", { count: "exact", head: true });
  const [porRepartir, porVencer, vencidas, porRadicar] = await Promise.all([
    contar().eq("estado", "radicada"),
    contar()
      .in("estado", ["radicada", "en_tramite"])
      .gte("vence_en", limites.hoy)
      .lte("vence_en", limites.limite),
    contar()
      .in("estado", ["radicada", "en_tramite"])
      .lt("vence_en", limites.hoy),
    contar().eq("estado", "aprobada"),
  ]);
  return {
    porRepartir: porRepartir.count ?? 0,
    porVencer: porVencer.count ?? 0,
    vencidas: vencidas.count ?? 0,
    porRadicar: porRadicar.count ?? 0,
  };
}

/** Comunicaciones cuyo paso actual le corresponde al usuario autenticado. */
export async function listCorrespondenciaPorFirmar(): Promise<
  Pick<
    Correspondencia,
    "id" | "asunto" | "destinatario" | "creado_por_nombre"
  >[]
> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return [];
  const { data } = await supabase
    .from("correspondencia_pasos")
    .select(
      "ronda, orden, correspondencia!inner(id, asunto, destinatario, creado_por_nombre, estado, ronda, paso_actual)",
    )
    .eq("aprobador_id", user.id)
    .eq("estado", "pendiente")
    .eq("correspondencia.estado", "en_aprobacion");
  return (
    (data as unknown as
      | { ronda: number; orden: number; correspondencia: Correspondencia }[]
      | null) ?? []
  )
    .filter(
      (p) =>
        p.correspondencia.ronda === p.ronda &&
        p.correspondencia.paso_actual === p.orden,
    )
    .map((p) => p.correspondencia);
}

export type Vinculada = Pick<
  Correspondencia,
  "id" | "radicado" | "asunto" | "estado"
>;

/** Una comunicación con su flujo, bitácora, origen y respuesta vigente. */
export async function getCorrespondencia(id: string) {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia")
    .select(
      `${COLUMNAS}, oficinas(nombre), series(codigo, nombre), correspondencia_plazos(nombre)`,
    )
    .eq("id", id)
    .maybeSingle();
  if (!data) return null;
  const c = data as unknown as Correspondencia & {
    oficinas: { nombre: string } | null;
    series: { codigo: string; nombre: string } | null;
    correspondencia_plazos: { nombre: string } | null;
  };

  const vinculo = "id, radicado, asunto, estado";
  const [pasos, firmas, bitacora, origen, respuesta, destino] =
    await Promise.all([
      supabase
        .from("correspondencia_pasos")
        .select(
          "id, ronda, orden, aprobador_id, aprobador_nombre, estado, comentario, decidido_en",
        )
        .eq("correspondencia_id", id)
        .order("ronda", { ascending: false })
        .order("orden"),
      supabase
        .from("correspondencia_firmas")
        .select("paso_id, firmante_nombre, rol, hash_sha256, ip, firmado_en")
        .eq("correspondencia_id", id),
      supabase
        .from("correspondencia_bitacora")
        .select("id, actor_nombre, accion, detalle, creado_en")
        .eq("correspondencia_id", id)
        .order("id", { ascending: false }),
      c.respuesta_a
        ? supabase
            .from("correspondencia")
            .select(vinculo)
            .eq("id", c.respuesta_a)
            .maybeSingle()
        : null,
      supabase
        .from("correspondencia")
        .select(vinculo)
        .eq("respuesta_a", id)
        .neq("estado", "anulada")
        .maybeSingle(),
      c.destino_oficina_id
        ? supabase
            .from("oficinas")
            .select("nombre")
            .eq("id", c.destino_oficina_id)
            .maybeSingle()
        : null,
    ]);

  return {
    c,
    pasos: (pasos.data as PasoCorrespondencia[] | null) ?? [],
    firmas: (firmas.data as FirmaCorrespondencia[] | null) ?? [],
    bitacora: (bitacora.data as EventoCorrespondencia[] | null) ?? [],
    origen: (origen?.data as Vinculada | null | undefined) ?? null,
    respuesta: (respuesta.data as Vinculada | null) ?? null,
    destino: (destino?.data?.nombre as string | undefined) ?? null,
  };
}

/**
 * Participantes cuyo nombre contiene `q`: usuarios de DocuNOVA y los de las
 * comunicaciones que el usuario puede ver (RLS), lo más reciente primero.
 */
export async function buscarParticipantesPorNombre(
  q: string,
): Promise<Participante[]> {
  const texto = limpiarBusqueda(q);
  if (texto.length < 3) return [];
  const supabase = await createClient();
  const buscar = (rol: "remitente" | "destinatario") =>
    supabase
      .from("correspondencia")
      .select(
        `es_proyecto, contacto, nombre:${rol}, tipo:${rol}_tipo, documento:${rol}_documento`,
      )
      .ilike(rol, `%${texto}%`)
      .neq("estado", "anulada")
      .order("creado_en", { ascending: false })
      .limit(20);
  const [usuarios, remitentes, destinatarios] = await Promise.all([
    listAprobadores(),
    buscar("remitente"),
    buscar("destinatario"),
  ]);
  type Fila = Participante & { es_proyecto: boolean };
  // El contacto es del remitente en lo recibido y del destinatario en lo enviado.
  const de = (datos: unknown, contactoEnProyecto: boolean) =>
    ((datos as Fila[] | null) ?? []).map(({ es_proyecto, ...p }) => ({
      ...p,
      contacto: es_proyecto === contactoEnProyecto ? p.contacto : null,
    }));
  const vistos = new Set<string>();
  return [
    ...de(remitentes.data, false),
    ...de(destinatarios.data, true),
    ...usuarios
      .filter((u) => u.nombre.toLowerCase().includes(texto.toLowerCase()))
      .map((u) => ({
        nombre: u.nombre,
        tipo: "administrativo" as const,
        documento: null,
        contacto: null,
      })),
  ]
    .filter((p) => {
      const clave = `${p.nombre.toLowerCase()}|${p.documento ?? ""}`;
      return !vistos.has(clave) && vistos.add(clave);
    })
    .slice(0, 8);
}

/** ¿El usuario actúa como ventanilla? (administradores y designados). */
export async function esVentanilla(): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("es_ventanilla");
  return data === true;
}

/** ¿El usuario puede actuar sobre esta comunicación? */
export async function puedeGestionar(id: string): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("puede_gestionar_correspondencia", {
    p_id: id,
  });
  return data === true;
}

export type Plazo = {
  id: string;
  nombre: string;
  dias_habiles: number;
  activo: boolean;
};

export async function listPlazos(): Promise<Plazo[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia_plazos")
    .select("id, nombre, dias_habiles, activo")
    .order("nombre");
  return (data as Plazo[] | null) ?? [];
}

export async function listFestivos(
  anio: number,
): Promise<{ fecha: string; nombre: string }[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("festivos")
    .select("fecha, nombre")
    .gte("fecha", `${anio}-01-01`)
    .lte("fecha", `${anio}-12-31`)
    .order("fecha");
  return data ?? [];
}

export async function listVentanillaIds(): Promise<string[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia_ventanilla")
    .select("usuario_id");
  return (data ?? []).map((v) => v.usuario_id as string);
}

/** Responsables por oficina (solo ids; el principal va primero). */
export async function listResponsablesIds(): Promise<Record<string, string[]>> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("responsables_oficina")
    .select("oficina_id, usuario_id")
    .order("es_principal", { ascending: false });
  const mapa: Record<string, string[]> = {};
  for (const r of data ?? []) (mapa[r.oficina_id] ??= []).push(r.usuario_id);
  return mapa;
}

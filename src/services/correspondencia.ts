import { createClient } from "@/lib/supabase/server";
import { diaISO } from "@/lib/fechas";
import {
  diaValido,
  limpiarBusqueda,
  type AdjuntoCorrespondencia,
  type ConsultaRadicado,
  type Correspondencia,
  type EventoCorrespondencia,
  type Participante,
  type PasoCorrespondencia,
  type Planilla,
} from "@/lib/correspondencia";
import { listOficinas } from "@/services/oficinas";
import { listAprobadores } from "@/services/aprobaciones-registros";

const COLUMNAS =
  "id, sentido, es_proyecto, estado, radicado, radicado_en, tipo, plazo_id, serie_id, remitente, remitente_tipo, remitente_documento, destinatario, destinatario_tipo, destinatario_documento, destino_oficina_id, origen_oficina_id, formato, referencia, requiere_recibido, planilla_id, entregado_en, recibido_por, contacto, contacto_correo, contacto_telefono, contacto_direccion, cita_radicado, recepcion_fecha, recepcion_nombre, asunto, descripcion, medio, folios, anexos, oficina_id, responsable_id, responsable_nombre, vence_en, respuesta_a, ronda, paso_actual, cierre_motivo, cerrado_en, drive_file_id, archivo_sha256, creado_por, creado_por_nombre, creado_en";

export const POR_PAGINA = 25;

export const VISTAS = {
  abiertas: "Abiertas",
  por_repartir: "Por repartir",
  por_vencer: "Por vencer",
  vencidas: "Vencidas",
  por_enviar: "Por enviar",
  por_entregar: "Por entregar",
  entrada: "Entradas",
  salida: "Salidas",
  todas: "Todas",
} as const;
export type Vista = keyof typeof VISTAS;

/** Salidas listas para registrar su envío. */
const POR_ENVIAR = ["proyectada", "aprobada"];
/** Una salida se entrega después de enviarse. */
const ENTREGABLE = "es_proyecto.eq.false,estado.eq.enviada";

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

export type FiltrosBandeja = {
  vista: Vista;
  q: string;
  /** Días de radicación, AAAA-MM-DD; vacío = sin límite. */
  desde: string;
  hasta: string;
  /** Oficina asignada, destinataria o que envía; vacío = todas. */
  oficina: string;
};

/** Lee los filtros de la URL; lo que no es válido se ignora. */
export function leerFiltros(
  p: Record<string, string | string[] | undefined>,
): FiltrosBandeja {
  const { vista, q, oficina } = p;
  return {
    vista: (typeof vista === "string" && Object.hasOwn(VISTAS, vista)
      ? vista
      : "abiertas") as Vista,
    q: typeof q === "string" ? q.trim() : "",
    desde: diaValido(p.desde),
    hasta: diaValido(p.hasta),
    oficina:
      typeof oficina === "string" && /^[0-9a-f-]{36}$/i.test(oficina)
        ? oficina
        : "",
  };
}

/** Consulta de la bandeja con sus filtros, en orden estable. */
function consultaBandeja(
  supabase: Awaited<ReturnType<typeof createClient>>,
  filtros: FiltrosBandeja & { hoy: string; limite: string },
) {
  const { vista, hoy, limite, desde, hasta, oficina } = filtros;
  let consulta = supabase
    .from("correspondencia")
    .select(`${COLUMNAS}, oficinas(nombre)`, { count: "exact" });

  if (vista === "abiertas") {
    consulta = consulta.not("estado", "in", "(cerrada,enviada,anulada)");
  } else if (vista === "por_repartir") {
    consulta = consulta.eq("estado", "radicada");
  } else if (vista === "por_enviar") {
    consulta = consulta.in("estado", POR_ENVIAR);
  } else if (vista === "por_entregar") {
    consulta = consulta
      .eq("requiere_recibido", true)
      .is("entregado_en", null)
      .not("radicado", "is", null)
      .neq("estado", "anulada")
      .or(ENTREGABLE);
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

  // Días en hora de Colombia (UTC-5 todo el año).
  if (desde) consulta = consulta.gte("radicado_en", `${desde}T00:00:00-05:00`);
  if (hasta) {
    consulta = consulta.lte("radicado_en", `${hasta}T23:59:59.999999-05:00`);
  }
  if (oficina) {
    consulta = consulta.or(
      `oficina_id.eq.${oficina},destino_oficina_id.eq.${oficina},origen_oficina_id.eq.${oficina}`,
    );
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
  return consulta.order("creado_en", { ascending: false }).order("id");
}

function aListado(data: unknown): CorrespondenciaListado[] {
  return (
    (data as
      (Correspondencia & { oficinas: { nombre: string } | null })[] | null) ??
    []
  ).map(({ oficinas, ...c }) => ({
    ...c,
    oficina_nombre: oficinas?.nombre ?? null,
  }));
}

/** Bandeja paginada (la RLS limita a lo que el usuario puede ver). */
export async function listCorrespondencia(
  filtros: FiltrosBandeja & { pagina: number; hoy: string; limite: string },
): Promise<{
  filas: CorrespondenciaListado[];
  total: number;
  error: boolean;
}> {
  const { pagina } = filtros;
  const { data, count, error } = await consultaBandeja(
    await createClient(),
    filtros,
  ).range((pagina - 1) * POR_PAGINA, pagina * POR_PAGINA - 1);
  return {
    filas: aListado(data),
    total: count ?? 0,
    error: Boolean(error),
  };
}

/** Todo lo que coincide con los filtros, para exportarlo. */
export async function listCorrespondenciaCompleta(
  filtros: FiltrosBandeja,
): Promise<CorrespondenciaListado[]> {
  const supabase = await createClient();
  const limites = await getLimitesPlazo();
  const filas: CorrespondenciaListado[] = [];
  // PostgREST entrega máximo 1000 filas por consulta.
  for (;;) {
    const { data, count, error } = await consultaBandeja(supabase, {
      ...filtros,
      ...limites,
    }).range(filas.length, filas.length + 999);
    if (error) throw new Error(error.message);
    const parte = aListado(data);
    filas.push(...parte);
    if (parte.length === 0 || filas.length >= (count ?? 0)) return filas;
  }
}

const COLUMNAS_PLANILLA =
  "id, numero, drive_file_id, archivo_sha256, cerrada_en, creado_por_nombre, creado_en";

/** Últimas planillas de entrega. */
export async function listPlanillas(): Promise<Planilla[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia_planillas")
    .select(COLUMNAS_PLANILLA)
    .order("creado_en", { ascending: false })
    .limit(100);
  return (data as Planilla[] | null) ?? [];
}

export type FilaEntrega = Correspondencia & { dependencia: string | null };

/** Comunicaciones de una planilla o, con null, las pendientes de incluir. */
export async function listEntregas(
  planilla: string | null,
): Promise<FilaEntrega[]> {
  const supabase = await createClient();
  const base = supabase.from("correspondencia").select(COLUMNAS);
  const [{ data }, oficinas] = await Promise.all([
    (planilla
      ? base.eq("planilla_id", planilla)
      : base
          .eq("requiere_recibido", true)
          .is("planilla_id", null)
          .not("radicado", "is", null)
          .neq("estado", "anulada")
          .or(ENTREGABLE)
    ).order("radicado_en"),
    listOficinas(),
  ]);
  const nombres = new Map(oficinas.map((o) => [o.id, o.nombre]));
  return ((data as unknown as Correspondencia[] | null) ?? []).map((c) => ({
    ...c,
    // La oficina de un proyecto es la que lo envía, no la que lo recibe.
    dependencia: c.es_proyecto
      ? null
      : (nombres.get(c.destino_oficina_id ?? c.oficina_id ?? "") ?? null),
  }));
}

export async function getPlanilla(id: string): Promise<Planilla | null> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia_planillas")
    .select(COLUMNAS_PLANILLA)
    .eq("id", id)
    .maybeSingle();
  return data as Planilla | null;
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
  const [porRepartir, porVencer, vencidas, porEnviar] = await Promise.all([
    contar().eq("estado", "radicada"),
    contar()
      .in("estado", ["radicada", "en_tramite"])
      .gte("vence_en", limites.hoy)
      .lte("vence_en", limites.limite),
    contar()
      .in("estado", ["radicada", "en_tramite"])
      .lt("vence_en", limites.hoy),
    contar().in("estado", POR_ENVIAR),
  ]);
  return {
    porRepartir: porRepartir.count ?? 0,
    porVencer: porVencer.count ?? 0,
    vencidas: vencidas.count ?? 0,
    porEnviar: porEnviar.count ?? 0,
  };
}

/** Comunicaciones cuyo paso actual le corresponde al usuario autenticado. */
export async function listCorrespondenciaPorAprobar(): Promise<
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
      `${COLUMNAS}, oficinas(nombre), series(codigo, nombre), correspondencia_plazos(nombre), correspondencia_planillas(numero, drive_file_id)`,
    )
    .eq("id", id)
    .maybeSingle();
  if (!data) return null;
  const c = data as unknown as Correspondencia & {
    oficinas: { nombre: string } | null;
    series: { codigo: string; nombre: string } | null;
    correspondencia_plazos: { nombre: string } | null;
    correspondencia_planillas: {
      numero: string;
      drive_file_id: string | null;
    } | null;
  };

  const vinculo = "id, radicado, asunto, estado";
  const [
    pasos,
    bitacora,
    origen,
    respuesta,
    cita,
    citadaPor,
    oficinas,
    adjuntos,
  ] = await Promise.all([
    supabase
      .from("correspondencia_pasos")
      .select(
        "id, ronda, orden, aprobador_id, aprobador_nombre, estado, comentario, decidido_en",
      )
      .eq("correspondencia_id", id)
      .order("ronda", { ascending: false })
      .order("orden"),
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
    c.cita_radicado
      ? supabase
          .from("correspondencia")
          .select(vinculo)
          .eq("radicado", c.cita_radicado)
          .maybeSingle()
      : null,
    c.sentido === "salida" && c.radicado
      ? supabase
          .from("correspondencia")
          .select(vinculo)
          .eq("cita_radicado", c.radicado)
          .neq("estado", "anulada")
          .order("radicado_en")
      : null,
    supabase
      .from("oficinas")
      .select("id, nombre")
      .in(
        "id",
        [c.destino_oficina_id, c.origen_oficina_id].filter((o) => o !== null),
      ),
    supabase
      .from("correspondencia_adjuntos")
      .select("id, nombre, tipo, tamano")
      .eq("correspondencia_id", id)
      .order("orden"),
  ]);

  const nombreOficina = (o: string | null): string | null =>
    oficinas.data?.find((x) => x.id === o)?.nombre ?? null;
  return {
    c,
    pasos: (pasos.data as PasoCorrespondencia[] | null) ?? [],
    bitacora: (bitacora.data as EventoCorrespondencia[] | null) ?? [],
    origen: (origen?.data as Vinculada | null | undefined) ?? null,
    respuesta: (respuesta.data as Vinculada | null) ?? null,
    /** Null también si el usuario no puede ver la salida citada. */
    cita: (cita?.data as Vinculada | null | undefined) ?? null,
    citadaPor: (citadaPor?.data as Vinculada[] | null | undefined) ?? [],
    adjuntos: (adjuntos.data as AdjuntoCorrespondencia[] | null) ?? [],
    destino: nombreOficina(c.destino_oficina_id),
    envia: nombreOficina(c.origen_oficina_id),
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
        `es_proyecto, contacto, correo:contacto_correo, telefono:contacto_telefono, direccion:contacto_direccion, nombre:${rol}, tipo:${rol}_tipo, documento:${rol}_documento`,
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
    ((datos as Fila[] | null) ?? []).map(({ es_proyecto, ...p }) =>
      es_proyecto === contactoEnProyecto
        ? p
        : {
            nombre: p.nombre,
            tipo: p.tipo,
            documento: p.documento,
            contacto: null,
          },
    );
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

/** Usuarios que pueden aprobar una salida (gestor o superior). */
export async function listAprobadoresCorrespondencia(): Promise<
  { id: string; nombre: string }[]
> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("listar_aprobadores_correspondencia");
  return ((data as { usuario_id: string; nombre: string }[] | null) ?? []).map(
    (u) => ({ id: u.usuario_id, nombre: u.nombre }),
  );
}

/** ¿Puede repartir y corregir esta entrada? (ventanilla o quien la radicó). */
export async function recibeCorrespondencia(id: string): Promise<boolean> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("recibe_correspondencia", { p_id: id });
  return data === true;
}

export type EtiquetaCorrespondencia = {
  radicado: string;
  lote: string;
  orden: number;
  oficina_id: string;
  usada_en: string | null;
  anulada_en: string | null;
  anulada_motivo: string | null;
  anulada_por: string | null;
  creado_por_nombre: string;
  creado_en: string;
};
const COLUMNAS_ETIQUETA =
  "radicado, lote, orden, oficina_id, usada_en, anulada_en, anulada_motivo, anulada_por, creado_por_nombre, creado_en";

/** Etiquetas de un lote, en orden (la RLS las limita a los administradores). */
export async function getLoteEtiquetas(
  lote: string,
): Promise<EtiquetaCorrespondencia[]> {
  const supabase = await createClient();
  const { data } = await supabase
    .from("correspondencia_etiquetas")
    .select(COLUMNAS_ETIQUETA)
    .eq("lote", lote)
    .order("orden");
  return (data as EtiquetaCorrespondencia[] | null) ?? [];
}

export type LoteEtiquetas = {
  lote: string;
  oficina_id: string;
  primera: string;
  ultima: string;
  total: number;
  usadas: number;
  anuladas: number;
  creado_por_nombre: string;
  creado_en: string;
};

/** Lotes generados, el más reciente primero. */
export async function listLotesEtiquetas(): Promise<LoteEtiquetas[]> {
  const supabase = await createClient();
  const { data } = await supabase.rpc("lotes_etiquetas_correspondencia");
  return (data as LoteEtiquetas[] | null) ?? [];
}

/** Consulta pública de una entrada; null si el número no existe. */
export async function consultarRadicado(
  radicado: string,
): Promise<ConsultaRadicado | null> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("consultar_radicado", {
    p_radicado: radicado,
  });
  if (error) throw new Error(error.message);
  return data as ConsultaRadicado | null;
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

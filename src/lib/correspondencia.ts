import { diaISO } from "@/lib/fechas";
import type { EstadoPaso } from "@/lib/tipos";

/** Dominio del módulo de Correspondencia (spec 008, migración 0020). */

export type Sentido = "entrada" | "salida" | "interna";
export const SENTIDO_LABELS: Record<Sentido, string> = {
  entrada: "Entrada",
  salida: "Salida",
  interna: "Interna",
};

export type TipoCorrespondencia =
  "carta" | "memorando" | "pqrsf" | "correo_oficial";
export const TIPO_CORRESPONDENCIA_LABELS: Record<TipoCorrespondencia, string> =
  {
    carta: "Carta",
    memorando: "Memorando",
    pqrsf: "PQRSF",
    correo_oficial: "Correo oficial",
  };

export type MedioCorrespondencia =
  "ventanilla" | "mensajeria" | "correo_electronico" | "formulario_web";
export const MEDIO_LABELS: Record<MedioCorrespondencia, string> = {
  ventanilla: "Ventanilla (en persona)",
  mensajeria: "Mensajería",
  correo_electronico: "Correo electrónico",
  formulario_web: "Ventanilla virtual",
};

export type TipoParticipante =
  | "administrativo"
  | "docente"
  | "estudiante"
  | "graduado"
  | "grupo"
  | "particular";
export const TIPO_PARTICIPANTE_LABELS: Record<TipoParticipante, string> = {
  administrativo: "Administrativo",
  docente: "Docente",
  estudiante: "Estudiante",
  graduado: "Graduado",
  grupo: "Grupo",
  particular: "Particular o entidad",
};

/** Remitente o destinatario, como lo propone el autocompletado. */
export type Participante = {
  nombre: string;
  tipo: TipoParticipante | null;
  documento: string | null;
  contacto: string | null;
  /** Solo los trae el remitente de una entrada. */
  correo?: string | null;
  telefono?: string | null;
  direccion?: string | null;
};

export type FormatoCorrespondencia = "fisico" | "digital";
export const FORMATO_LABELS: Record<FormatoCorrespondencia, string> = {
  fisico: "Físico",
  digital: "Digital",
};

export type EstadoCorrespondencia =
  | "radicada"
  | "en_tramite"
  | "cerrada"
  | "proyectada"
  | "en_aprobacion"
  | "devuelta"
  | "aprobada"
  | "enviada"
  | "anulada";
export const ESTADO_CORRESPONDENCIA_LABELS: Record<
  EstadoCorrespondencia,
  string
> = {
  radicada: "Por repartir",
  en_tramite: "En trámite",
  cerrada: "Cerrada",
  proyectada: "En preparación",
  en_aprobacion: "En aprobación",
  devuelta: "Devuelta para corregir",
  aprobada: "Aprobada, por enviar",
  enviada: "Enviada",
  anulada: "Anulada",
};

export type Correspondencia = {
  id: string;
  sentido: Sentido;
  es_proyecto: boolean;
  estado: EstadoCorrespondencia;
  radicado: string | null;
  radicado_en: string | null;
  tipo: TipoCorrespondencia;
  plazo_id: string | null;
  serie_id: string | null;
  remitente: string;
  remitente_tipo: TipoParticipante | null;
  remitente_documento: string | null;
  destinatario: string;
  destinatario_tipo: TipoParticipante | null;
  destinatario_documento: string | null;
  /** Dependencia a la que viene dirigida; propone el reparto. */
  destino_oficina_id: string | null;
  /** Oficina que envía una interna. */
  origen_oficina_id: string | null;
  formato: FormatoCorrespondencia | null;
  referencia: string | null;
  requiere_recibido: boolean;
  planilla_id: string | null;
  entregado_en: string | null;
  recibido_por: string | null;
  /** En un solo campo: salidas y entradas anteriores a la spec 011. */
  contacto: string | null;
  contacto_correo: string | null;
  contacto_telefono: string | null;
  contacto_direccion: string | null;
  /** Radicado de la salida nuestra que esta entrada responde. */
  cita_radicado: string | null;
  /** Cuándo y quién recibió la entrada, según lo escrito en la etiqueta. */
  recepcion_fecha: string | null;
  recepcion_nombre: string | null;
  asunto: string;
  descripcion: string | null;
  medio: MedioCorrespondencia | null;
  folios: number;
  anexos: string | null;
  oficina_id: string | null;
  responsable_id: string | null;
  responsable_nombre: string | null;
  vence_en: string | null;
  respuesta_a: string | null;
  ronda: number;
  paso_actual: number | null;
  cierre_motivo: string | null;
  /** En una salida, cuándo se envió. */
  cerrado_en: string | null;
  drive_file_id: string | null;
  archivo_sha256: string | null;
  /** Null si la radicó una persona externa (ventanilla virtual). */
  creado_por: string | null;
  creado_por_nombre: string;
  creado_en: string;
};

export type PasoCorrespondencia = {
  id: string;
  ronda: number;
  orden: number;
  aprobador_id: string;
  aprobador_nombre: string;
  estado: EstadoPaso;
  comentario: string | null;
  decidido_en: string | null;
};

export type EventoCorrespondencia = {
  id: number;
  actor_nombre: string;
  accion: string;
  detalle: string | null;
  creado_en: string;
};

export const ACCION_LABELS: Record<string, string> = {
  radicada: "Radicada",
  clasificada: "Clasificada",
  corregida: "Corregida",
  recibido_requerido: "Requiere firma de recibido",
  recibido_no_requerido: "Ya no requiere firma de recibido",
  en_planilla: "Incluida en planilla de entrega",
  entregada: "Entregada",
  no_entregada: "No entregada",
  planilla_adjuntada: "Planilla firmada adjuntada",
  repartida: "Repartida",
  reasignada: "Reasignada",
  cerrada: "Cerrada",
  anulada: "Anulada",
  soporte_adjuntado: "Soporte adjuntado",
  proyectada: "Proyectada",
  respuesta_proyectada: "Respuesta en preparación",
  modificada: "Datos modificados",
  enviada_aprobacion: "Enviada a aprobación",
  devuelta: "Devuelta para corregir",
  visto_bueno: "Aprobada",
  // Anterior a la spec 011.
  firmada: "Aprobada",
  aprobada: "Aprobación completa",
  enviada: "Enviada",
};

/** Días calendario (AAAA-MM-DD): no pasan por zona horaria. */
export function fechaDia(dia: string): string {
  const [a, m, d] = dia.slice(0, 10).split("-");
  return `${Number(d)}/${Number(m)}/${a}`;
}

/** Situación frente al plazo; null si no tiene o ya no está abierta. */
export function situacionPlazo(
  c: Pick<Correspondencia, "estado" | "vence_en">,
  hoy: string,
  limitePorVencer: string,
): "vencida" | "por_vencer" | "a_tiempo" | null {
  if (!c.vence_en) return null;
  if (c.estado !== "radicada" && c.estado !== "en_tramite") return null;
  if (c.vence_en < hoy) return "vencida";
  return c.vence_en <= limitePorVencer ? "por_vencer" : "a_tiempo";
}

type DatosSoporte = Pick<
  Correspondencia,
  "id" | "radicado" | "radicado_en" | "creado_en" | "sentido"
>;

/** Nombre del PDF en Drive: el radicado, o el del proyecto si aún no lo tiene. */
export function nombreSoporte(c: DatosSoporte): string {
  return c.radicado ? `${c.radicado}.pdf` : `PROYECTO-${c.id.slice(0, 8)}.pdf`;
}

/** Carpeta en Drive: `Correspondencia / Año / Sentido` (CA-3). */
export function rutaSoporte(c: DatosSoporte): string[] {
  const anio = diaISO(new Date(c.radicado_en ?? c.creado_en)).slice(0, 4);
  return [
    "Correspondencia",
    anio,
    c.radicado ? SENTIDO_LABELS[c.sentido] : "Proyectos",
  ];
}

/** Planilla «Correspondencia entregada» (spec 010, etapa 3). */
export type Planilla = {
  id: string;
  numero: string;
  drive_file_id: string | null;
  archivo_sha256: string | null;
  cerrada_en: string | null;
  creado_por_nombre: string;
  creado_en: string;
};

/** Carpeta en Drive de las planillas firmadas: `Correspondencia / Año / Planillas`. */
export function rutaPlanilla(p: Pick<Planilla, "numero">): string[] {
  return ["Correspondencia", p.numero.slice(2, 6), "Planillas"];
}

/**
 * Estado de la entrega, o null si no aplica: no requiere firma de recibido, aún
 * no tiene radicado, es una salida sin enviar o se anuló sin entregar.
 */
export function estadoEntrega(
  c: Pick<
    Correspondencia,
    | "requiere_recibido"
    | "planilla_id"
    | "entregado_en"
    | "radicado"
    | "estado"
    | "es_proyecto"
  >,
): string | null {
  if (c.entregado_en) return "Entregada";
  if (!c.requiere_recibido || !c.radicado || c.estado === "anulada") {
    return null;
  }
  if (c.es_proyecto && c.estado !== "enviada") return null;
  return c.planilla_id ? "En planilla" : "Por entregar";
}

/** Fecha AAAA-MM-DD válida, o cadena vacía. */
export function diaValido(v: unknown): string {
  if (typeof v !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(v)) return "";
  const d = new Date(`${v}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().startsWith(v) ? v : "";
}

/** Lo que se pide incluir junto al radicado en una salida. */
export const TEXTO_CITA =
  "Para dar respuesta a este comunicado, cite este número de radicado";

/**
 * Radicado exacto escrito o leído con un lector de códigos, o null. El QR de una
 * etiqueta trae la dirección de consulta. Un lector configurado con teclado
 * inglés escribe `'` en lugar de `-` en Windows.
 */
export function radicadoExacto(q: string): string | null {
  let r = q.trim().toUpperCase().replace(/'/g, "-");
  if (r.startsWith("HTTP")) {
    r = /[ES]-[A-Z0-9]+-\d{4}-\d{4,}(-[A-Z0-9]{4})?$/.exec(r)?.[0] ?? "";
  }
  return /^([ESI]-\d{4}-\d{6}|S-[A-Z0-9]+-\d{4}-\d{4,}|E-[A-Z0-9]+-\d{4}-\d{4,}-[A-Z0-9]{4})$/.test(
    r,
  )
    ? r
    : null;
}

/** Archivo que adjuntó quien radicó por la ventanilla virtual (spec 012). */
export type AdjuntoCorrespondencia = {
  id: string;
  nombre: string;
  tipo: string;
  tamano: number;
};

/** Lo que devuelve la consulta pública de una entrada (`consultar_radicado`). */
export type ConsultaRadicado = {
  radicado: string;
  estado:
    | "sin_registrar"
    | "radicada"
    | "en_tramite"
    | "respondida"
    | "cerrada"
    | "anulada";
  recibida?: string | null;
  registrada?: string | null;
  asignada?: string | null;
  finalizada?: string | null;
  dependencia?: string | null;
};

/** Quita lo que tiene significado en los filtros de PostgREST. */
export function limpiarBusqueda(q: string): string {
  return q
    .replace(/[,()"\\%*]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 100);
}

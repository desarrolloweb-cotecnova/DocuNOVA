/**
 * Tipos y reglas puras del módulo de Reuniones (spec 011). Cliente-safe.
 */
export type ModalidadReunion = "presencial" | "virtual" | "mixta";
export type EstadoReunion =
  "programada" | "cancelada" | "en_acta" | "en_revision" | "aprobada";
export type ClaseParticipante = "convocado" | "invitado";
export type RespuestaReunion = "pendiente" | "confirmada" | "excusa";

export const MODALIDAD_LABELS: Record<ModalidadReunion, string> = {
  presencial: "Presencial",
  virtual: "Virtual",
  mixta: "Presencial y virtual",
};

export const ESTADO_REUNION_LABELS: Record<EstadoReunion, string> = {
  programada: "Programada",
  cancelada: "Cancelada",
  en_acta: "Acta en elaboración",
  en_revision: "Acta en aprobación",
  aprobada: "Acta aprobada",
};

export const RESPUESTA_LABELS: Record<RespuestaReunion, string> = {
  pendiente: "Sin responder",
  confirmada: "Confirmó",
  excusa: "Con excusa",
};

export type Reunion = {
  id: string;
  tipo_id: string;
  unidad_id: string;
  asunto: string;
  inicio: string;
  fin: string;
  modalidad: ModalidadReunion;
  lugar: string | null;
  estado: EstadoReunion;
  repeticion_id: string | null;
  convocante_id: string;
  convocante_nombre: string;
  encargado_id: string;
  encargado_nombre: string;
  cancelacion_motivo: string | null;
  anio: number | null;
  consecutivo: number | null;
  calendar_en: string | null;
  calendar_error: string | null;
  tipo_nombre: string;
  unidad_nombre: string;
};

export type Participante = {
  id: string;
  usuario_id: string | null;
  nombre: string;
  cargo: string | null;
  email: string | null;
  clase: ClaseParticipante;
  respuesta: RespuestaReunion;
  asistio: boolean | null;
};

export type PersonaDirectorio = {
  usuario_id: string;
  nombre: string;
  cargo: string | null;
  puede_redactar: boolean;
};

/** Lo que envía el formulario de programación. */
export type DatosReunion = {
  tipo_id: string;
  unidad_id: string;
  asunto: string;
  modalidad: ModalidadReunion;
  lugar: string;
  enlace: string;
  encargado_id: string;
  convocados: string[];
  invitados: {
    usuario_id?: string;
    nombre?: string;
    cargo?: string;
    email?: string;
  }[];
  orden_dia: string[];
  /** Días AAAA-MM-DD; varios si se repite. */
  fechas: string[];
  hora_inicio: string;
  hora_fin: string;
};

/** «012 de 2026», como en el formato institucional. */
export function numeroActa(
  r: Pick<Reunion, "anio" | "consecutivo">,
): string | null {
  return r.consecutivo === null
    ? null
    : `${String(r.consecutivo).padStart(3, "0")} de ${r.anio}`;
}

/** ¿Debe aprobar el acta? Igual que `reunion_aprobadores` en la BD. */
export function debeAprobar(
  p: Pick<Participante, "clase" | "asistio" | "respuesta">,
): boolean {
  return (
    p.clase === "convocado" && (p.asistio === true || p.respuesta === "excusa")
  );
}

export function asistenciaTexto(
  p: Pick<Participante, "asistio" | "respuesta">,
): string {
  if (p.asistio) return "Asistió";
  if (p.respuesta === "excusa") return "Con excusa";
  return p.asistio === false ? "No asistió" : RESPUESTA_LABELS[p.respuesta];
}

// -----------------------------------------------------------------------------
// Fechas (hora de Colombia, UTC-5 sin horario de verano)
// -----------------------------------------------------------------------------
export function instante(dia: string, hora: string): string {
  return `${dia}T${hora}:00-05:00`;
}

/** Hora HH:MM en Colombia. */
export function horaCorta(iso: string): string {
  return new Date(Date.parse(iso) - 5 * 3600_000).toISOString().slice(11, 16);
}

/** «4:45 p. m.» a partir de HH:MM. */
export function hora12(hora: string): string {
  const [h, m] = hora.split(":");
  const n = Number(h);
  return `${n % 12 || 12}:${m} ${n < 12 ? "a. m." : "p. m."}`;
}

export const MAX_REPETICIONES = 24;
export type Frecuencia = "semanal" | "quincenal" | "mensual";

/**
 * Fechas de una serie, incluida la primera. «Mensual» conserva el día de la
 * semana y su posición (tercer jueves); el quinto pasa a ser el último del mes.
 */
export function fechasSerie(
  desde: string,
  frecuencia: Frecuencia,
  hasta: string,
): string[] {
  const inicio = new Date(`${desde}T00:00:00Z`);
  if (Number.isNaN(inicio.getTime()) || !hasta) return [];
  const dia = (d: Date) => d.toISOString().slice(0, 10);
  const posicion = Math.ceil(inicio.getUTCDate() / 7);
  const fechas: string[] = [];
  for (let i = 0; i < MAX_REPETICIONES; i++) {
    let d: Date;
    if (frecuencia === "mensual") {
      const a = inicio.getUTCFullYear();
      const m = inicio.getUTCMonth() + i;
      const primero = new Date(Date.UTC(a, m, 1)).getUTCDay();
      let n = 1 + ((inicio.getUTCDay() - primero + 7) % 7) + (posicion - 1) * 7;
      if (n > new Date(Date.UTC(a, m + 1, 0)).getUTCDate()) n -= 7;
      d = new Date(Date.UTC(a, m, n));
    } else {
      const paso = frecuencia === "semanal" ? 7 : 14;
      d = new Date(inicio.getTime() + i * paso * 86_400_000);
    }
    if (dia(d) > hasta) break;
    fechas.push(dia(d));
  }
  return fechas;
}

// -----------------------------------------------------------------------------
// Contenido del acta
// -----------------------------------------------------------------------------
export type Marca = { type: string; attrs?: { href: string } };
/** Nodo de texto enriquecido (formato JSON de TipTap/ProseMirror). */
export type Nodo = {
  type: string;
  text?: string;
  attrs?: Record<string, string | number>;
  marks?: Marca[];
  content?: Nodo[];
};

export type Compromiso = {
  tarea: string;
  responsable: string;
  recursos: string;
  responsable_recurso: string;
  inicio: string;
  entrega: string;
};
export type Anexo = { numero: number; titulo: string; url: string };
export type PuntoActa = { titulo: string; contenido: Nodo };

export type ContenidoActa = {
  hora_inicio: string;
  hora_fin: string;
  llamado: Nodo;
  puntos: PuntoActa[];
  proposiciones: Nodo;
  compromisos: Compromiso[];
  anexos: Anexo[];
  proxima: string;
};

export function docDeTexto(texto = ""): Nodo {
  return {
    type: "doc",
    content: [
      texto
        ? { type: "paragraph", content: [{ type: "text", text: texto }] }
        : { type: "paragraph" },
    ],
  };
}

/** Solo Google Drive (decisión de la spec 011). */
export function esEnlaceDrive(url: string): boolean {
  return /^https:\/\/(drive|docs)\.google\.com\/\S+$/.test(url);
}

const UUID = "[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}";
/** Imágenes del acta: bucket `reuniones`, servidas por la app. */
export const RUTA_IMAGEN = new RegExp(`^(${UUID})/(${UUID})\\.(png|jpg|webp)$`);
const PREFIJO_IMAGEN = "/reuniones/imagen/";

export function urlImagen(ruta: string): string {
  return PREFIJO_IMAGEN + ruta;
}

const NODOS = new Set([
  "paragraph",
  "bulletList",
  "orderedList",
  "listItem",
  "table",
  "tableRow",
  "tableHeader",
  "tableCell",
  "image",
  "hardBreak",
]);
const MARCAS = new Set(["bold", "italic", "underline", "strike"]);

function registro(v: unknown): Record<string, unknown> {
  return v && typeof v === "object" ? (v as Record<string, unknown>) : {};
}
function texto(v: unknown, max = 500): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}
function lista(v: unknown): unknown[] {
  return Array.isArray(v) ? v : [];
}

function limpiarNodo(v: unknown, nivel: number): Nodo | null {
  const n = registro(v);
  if (nivel > 20) return null;
  if (n.type === "text") {
    if (typeof n.text !== "string" || !n.text) return null;
    const marks = lista(n.marks).flatMap((m): Marca[] => {
      const { type, attrs } = registro(m);
      if (type === "link") {
        const href = registro(attrs).href;
        return typeof href === "string" && /^https?:\/\//i.test(href)
          ? [{ type, attrs: { href } }]
          : [];
      }
      return typeof type === "string" && MARCAS.has(type) ? [{ type }] : [];
    });
    return {
      type: "text",
      text: n.text,
      ...(marks.length ? { marks } : {}),
    };
  }
  if (typeof n.type !== "string" || !NODOS.has(n.type)) return null;
  const attrs = registro(n.attrs);
  if (n.type === "image") {
    const src = typeof attrs.src === "string" ? attrs.src : "";
    return src.startsWith(PREFIJO_IMAGEN) &&
      RUTA_IMAGEN.test(src.slice(PREFIJO_IMAGEN.length))
      ? { type: "image", attrs: { src, alt: texto(attrs.alt) } }
      : null;
  }
  const limpio: Nodo = { type: n.type };
  if (n.type === "tableCell" || n.type === "tableHeader") {
    const entero = (x: unknown) =>
      Number.isInteger(x) && (x as number) > 0 && (x as number) <= 100
        ? (x as number)
        : 1;
    limpio.attrs = {
      colspan: entero(attrs.colspan),
      rowspan: entero(attrs.rowspan),
    };
  }
  const content = lista(n.content).flatMap(
    (h) => limpiarNodo(h, nivel + 1) ?? [],
  );
  if (content.length) limpio.content = content;
  return limpio;
}

/** Deja solo los nodos, marcas y atributos conocidos. */
export function limpiarDoc(v: unknown): Nodo {
  const content = lista(registro(v).content).flatMap(
    (h) => limpiarNodo(h, 0) ?? [],
  );
  return content.length ? { type: "doc", content } : docDeTexto();
}

export function docVacio(n: Nodo): boolean {
  if (n.type === "image" || n.text?.trim()) return false;
  return (n.content ?? []).every(docVacio);
}

/**
 * Forma segura de un acta que viene del navegador o de la base de datos. Se usa
 * al guardar y al mostrar.
 */
export function normalizarActa(v: unknown): ContenidoActa {
  const a = registro(v);
  const hora = (x: unknown) =>
    typeof x === "string" && /^\d{2}:\d{2}$/.test(x) ? x : "";
  const dia = (x: unknown) =>
    typeof x === "string" && /^\d{4}-\d{2}-\d{2}$/.test(x) ? x : "";
  return {
    hora_inicio: hora(a.hora_inicio),
    hora_fin: hora(a.hora_fin),
    llamado: limpiarDoc(a.llamado),
    puntos: lista(a.puntos).map((p) => ({
      titulo: texto(registro(p).titulo),
      contenido: limpiarDoc(registro(p).contenido),
    })),
    proposiciones: limpiarDoc(a.proposiciones),
    compromisos: lista(a.compromisos)
      .map((c) => {
        const f = registro(c);
        return {
          tarea: texto(f.tarea, 1000),
          responsable: texto(f.responsable),
          recursos: texto(f.recursos),
          responsable_recurso: texto(f.responsable_recurso),
          inicio: dia(f.inicio),
          entrega: dia(f.entrega),
        };
      })
      .filter((c) => c.tarea),
    anexos: lista(a.anexos).map((x) => {
      const f = registro(x);
      return {
        numero: Number(f.numero) || 0,
        titulo: texto(f.titulo),
        url: texto(f.url, 2000),
      };
    }),
    proxima: texto(a.proxima),
  };
}

/** Acta nueva a partir de la programación y la asistencia registrada. */
export function actaInicial(
  r: Pick<Reunion, "inicio" | "fin">,
  ordenDia: string[],
  participantes: Pick<Participante, "clase" | "asistio">[],
): ContenidoActa {
  const convocados = participantes.filter((p) => p.clase === "convocado");
  const presentes = convocados.filter((p) => p.asistio).length;
  const quorum = presentes * 2 > convocados.length;
  return {
    hora_inicio: horaCorta(r.inicio),
    hora_fin: horaCorta(r.fin),
    llamado: docDeTexto(
      quorum
        ? "Se hace llamado a lista, verificando que existe quorum para deliberar y decidir."
        : `Se hace llamado a lista: asisten ${presentes} de ${convocados.length} convocados.`,
    ),
    puntos: ordenDia.map((titulo) => ({ titulo, contenido: docDeTexto() })),
    proposiciones: docDeTexto(),
    compromisos: [],
    anexos: [],
    proxima: "",
  };
}

/** Lo que falta para poder enviar el acta a aprobación; null si está completa. */
export function faltaEnActa(a: ContenidoActa): string | null {
  if (!a.hora_inicio || !a.hora_fin) {
    return "Escribe la hora de inicio y la de finalización.";
  }
  if (a.puntos.length === 0) return "El acta necesita al menos un punto.";
  for (const [i, p] of a.puntos.entries()) {
    if (!p.titulo) return `Escribe el título del punto ${letra(i)}.`;
    if (docVacio(p.contenido)) {
      return `Falta el desarrollo del punto ${letra(i)}: ${p.titulo}.`;
    }
  }
  return null;
}

/** a, b, c… para los puntos del desarrollo. */
export function letra(i: number): string {
  return i < 26
    ? String.fromCharCode(97 + i)
    : `a${String.fromCharCode(97 + i - 26)}`;
}

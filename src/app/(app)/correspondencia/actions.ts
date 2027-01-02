"use server";

import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { requireAuth } from "@/lib/auth/guard";
import { esSesionImpersonada } from "@/lib/auth/impersonacion";
import {
  emitirNotificaciones,
  getAprobadoresIds,
} from "@/lib/notificaciones-server";
import {
  asegurarRutaCarpetas,
  driveConfigurado,
  iniciarCargaReanudable,
  moverArchivo,
  obtenerArchivo,
} from "@/lib/drive";
import { MAX_BYTES_REGISTRO, archivoPermitido } from "@/lib/formularios";
import {
  nombreSoporte,
  radicadoExacto,
  rutaPlanilla,
  rutaSoporte,
  type Correspondencia,
  type Participante,
} from "@/lib/correspondencia";
import {
  buscarParticipantesPorNombre,
  getPlanilla,
  listVentanillaIds,
} from "@/services/correspondencia";

export type ResultadoCorrespondencia = {
  ok: boolean;
  mensaje: string;
  /** Comunicación creada, para abrir su detalle. */
  id?: string;
};

type Supabase = Awaited<ReturnType<typeof requireAuth>>["supabase"];

function str(v: FormDataEntryValue | null): string {
  return typeof v === "string" ? v.trim() : "";
}

function campos(formData: FormData, nombres: string[]) {
  return Object.fromEntries(nombres.map((n) => [n, str(formData.get(n))]));
}

/** Radicado escrito o leído del QR; si no se reconoce, lo valida la BD. */
function radicadoEscrito(v: FormDataEntryValue | null): string {
  return radicadoExacto(str(v)) ?? str(v);
}

/** Las validaciones de la BD ya vienen en español; el resto se resume. */
function fallo(error: {
  code?: string;
  message: string;
}): ResultadoCorrespondencia {
  if (error.code === "P0001") return { ok: false, mensaje: error.message };
  if (error.code === "23505") {
    return { ok: false, mensaje: "Ya existe un dato igual registrado." };
  }
  if (
    ["23514", "23502", "22P02", "22007", "22008"].includes(error.code ?? "")
  ) {
    return {
      ok: false,
      mensaje: "Revisa los campos: falta un dato obligatorio o no es válido.",
    };
  }
  return { ok: false, mensaje: `No se pudo completar: ${error.message}` };
}

function refrescar() {
  revalidatePath("/correspondencia", "layout");
  revalidatePath("/dashboard");
}

async function leer(supabase: Supabase, id: string) {
  const { data } = await supabase
    .from("correspondencia")
    .select(
      "id, radicado, radicado_en, creado_en, sentido, es_proyecto, asunto, creado_por, drive_file_id",
    )
    .eq("id", id)
    .maybeSingle();
  return data as Pick<
    Correspondencia,
    | "id"
    | "radicado"
    | "radicado_en"
    | "creado_en"
    | "sentido"
    | "es_proyecto"
    | "asunto"
    | "creado_por"
    | "drive_file_id"
  > | null;
}

/** Quienes actúan como ventanilla o, si no hay designados, administradores. */
async function idsVentanilla(supabase: Supabase): Promise<string[]> {
  const ids = await listVentanillaIds();
  return ids.length > 0 ? ids : getAprobadoresIds(supabase);
}

/** Lo que se digita al radicar una entrada y se puede corregir después. */
const CAMPOS_RECIBIDA = [
  "remitente",
  "remitente_tipo",
  "remitente_documento",
  "contacto_correo",
  "contacto_telefono",
  "contacto_direccion",
  "destino_oficina_id",
  "recepcion_fecha",
  "recepcion_nombre",
  "asunto",
  "referencia",
  "medio",
  "formato",
  "folios",
  "anexos",
];

/** Radica una entrada, con la etiqueta que se le pegó o con un número nuevo. */
export async function radicar(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase, user } = await requireAuth();
  const { data, error } = await supabase.rpc("radicar_correspondencia", {
    p: {
      sentido: "entrada",
      ...campos(formData, [
        "tipo",
        "plazo_id",
        "requiere_recibido",
        "recibe_oficina_id",
        ...CAMPOS_RECIBIDA,
      ]),
      cita_radicado: radicadoEscrito(formData.get("cita_radicado")),
      etiqueta: radicadoEscrito(formData.get("etiqueta")),
    },
  });
  if (error) return fallo(error);
  const { id, radicado } = data as { id: string; radicado: string };
  // La reparte quien la radicó o la ventanilla, a la que se le avisa.
  const { data: ventanilla } = await supabase.rpc("es_ventanilla");
  if (ventanilla !== true) {
    await emitirNotificaciones(supabase, {
      destinatarios: (await idsVentanilla(supabase)).filter(
        (u) => u !== user.id,
      ),
      tipo: "correspondencia_asignada",
      asunto: `Entrada por repartir: ${radicado}`,
      mensaje: str(formData.get("asunto")),
      entidadTipo: "correspondencia",
      entidadId: id,
    });
  }
  refrescar();
  return { ok: true, mensaje: `Radicada con el número ${radicado}.`, id };
}

/** Spec 010: corrige lo digitado; la bitácora guarda antes y después. */
export async function corregir(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("corregir_correspondencia", {
    p_id: str(formData.get("id")),
    p: {
      ...campos(formData, CAMPOS_RECIBIDA),
      cita_radicado: radicadoEscrito(formData.get("cita_radicado")),
    },
    p_motivo: str(formData.get("motivo")),
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Datos corregidos." };
}

/** Sugerencias al escribir un remitente o destinatario. */
export async function buscarParticipantes(q: string): Promise<Participante[]> {
  await requireAuth();
  return buscarParticipantesPorNombre(String(q));
}

export async function clasificar(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("clasificar_correspondencia", {
    p_id: str(formData.get("id")),
    p_tipo: str(formData.get("tipo")),
    p_plazo: str(formData.get("plazo_id")) || null,
    p_serie: str(formData.get("serie_id")) || null,
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Clasificación guardada." };
}

/** CA-4: reparte o reasigna y avisa al responsable. */
export async function repartir(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase, user } = await requireAuth();
  const id = str(formData.get("id"));
  const responsable = str(formData.get("responsable_id"));
  // Se lee antes: quien reasigna puede dejar de ver la comunicación.
  const c = await leer(supabase, id);
  const { data: reasignada, error } = await supabase.rpc(
    "repartir_correspondencia",
    {
      p_id: id,
      p_oficina: str(formData.get("oficina_id")) || null,
      p_responsable: responsable || null,
      p_motivo: str(formData.get("motivo")),
    },
  );
  if (error) return fallo(error);
  if (responsable !== user.id) {
    await emitirNotificaciones(supabase, {
      destinatarios: [responsable],
      tipo: "correspondencia_asignada",
      asunto: `Te asignaron ${c?.radicado ?? "una comunicación"}`,
      mensaje: c?.asunto,
      entidadTipo: "correspondencia",
      entidadId: id,
    });
  }
  refrescar();
  return { ok: true, mensaje: reasignada ? "Reasignada." : "Repartida." };
}

/** CA-7: cierra sin respuesta, con justificación. */
export async function cerrar(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("cerrar_correspondencia", {
    p_id: str(formData.get("id")),
    p_motivo: str(formData.get("motivo")),
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Comunicación cerrada." };
}

export async function anular(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("anular_correspondencia", {
    p_id: str(formData.get("id")),
    p_motivo: str(formData.get("motivo")),
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Comunicación anulada." };
}

/** Radica (sin `id`) o corrige una salida o una respuesta. */
export async function guardarProyecto(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { data, error } = await supabase.rpc(
    "guardar_proyecto_correspondencia",
    {
      p_id: str(formData.get("id")) || null,
      p: campos(formData, [
        "respuesta_a",
        "oficina_id",
        "tipo",
        "destinatario",
        "destinatario_tipo",
        "destinatario_documento",
        "contacto",
        "asunto",
        "formato",
        "folios",
        "anexos",
        "serie_id",
      ]),
    },
  );
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Guardada.", id: data as string };
}

type ArchivoElegido = { nombre: string; tipo: string; tamano: number };
type Carga = { ok: true; uploadUrl: string } | { ok: false; mensaje: string };

/** Valida el PDF elegido y abre la sesión de subida en Drive. */
async function abrirCarga(
  archivo: ArchivoElegido,
  destino: { nombre: string; ruta: string[]; descripcion: string },
): Promise<Carga> {
  if (!driveConfigurado()) {
    return {
      ok: false,
      mensaje:
        "El Drive institucional no está configurado. Avisa al administrador.",
    };
  }
  if (!archivoPermitido("consulta", archivo.nombre, archivo.tipo)) {
    return { ok: false, mensaje: "El soporte debe ser un archivo PDF." };
  }
  if (!archivo.tamano || archivo.tamano > MAX_BYTES_REGISTRO) {
    return { ok: false, mensaje: "El archivo está vacío o supera 25 MB." };
  }
  try {
    const cabeceras = await headers();
    const uploadUrl = await iniciarCargaReanudable({
      nombre: destino.nombre,
      mimeType: "application/pdf",
      descripcion: destino.descripcion,
      origen:
        cabeceras.get("origin") ??
        `https://${cabeceras.get("host") ?? "localhost"}`,
      carpetaId: await asegurarRutaCarpetas(destino.ruta),
    });
    return { ok: true, uploadUrl };
  } catch (e) {
    return {
      ok: false,
      mensaje: e instanceof Error ? e.message : "Error al conectar con Drive.",
    };
  }
}

/** Vincula el PDF ya subido, tras comprobar que es el que se autorizó. */
async function vincularCarga(
  supabase: Supabase,
  id: string,
  driveFileId: string,
  destino: { nombre: string; ruta: string[] },
): Promise<ResultadoCorrespondencia> {
  try {
    const [archivo, carpeta] = await Promise.all([
      obtenerArchivo(driveFileId),
      asegurarRutaCarpetas(destino.ruta),
    ]);
    if (
      !archivo?.parents.includes(carpeta) ||
      archivo.name !== destino.nombre
    ) {
      return {
        ok: false,
        mensaje: "El archivo no llegó a la carpeta de Drive.",
      };
    }
    if (
      archivo.mimeType !== "application/pdf" ||
      (archivo.size ?? 0) > MAX_BYTES_REGISTRO
    ) {
      return { ok: false, mensaje: "El archivo no cumple las condiciones." };
    }
    const { error } = await supabase.rpc("adjuntar_planilla_correspondencia", {
      p_id: id,
      p_file_id: archivo.id,
      p_enlace: archivo.webViewLink,
      p_nombre: archivo.name,
      p_sha256: archivo.sha256,
    });
    if (error) return fallo(error);
  } catch (e) {
    return {
      ok: false,
      mensaje: e instanceof Error ? e.message : "Error al conectar con Drive.",
    };
  }
  refrescar();
  return { ok: true, mensaje: "Planilla cerrada." };
}

/** Spec 010, etapa 3: marca o desmarca «requiere firma de recibido». */
export async function marcarRecibido(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("marcar_recibido_correspondencia", {
    p_id: str(formData.get("id")),
    p_requiere: str(formData.get("requiere")) === "si",
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Guardado." };
}

export async function crearPlanilla(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { data, error } = await supabase.rpc("crear_planilla_correspondencia", {
    p_ids: formData.getAll("ids").map(str),
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Planilla generada.", id: data as string };
}

/** Resultado de cada entrega; lo que sigue pendiente no se envía. */
export async function registrarEntregas(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const entregas = formData
    .getAll("ids")
    .map(str)
    .map((id) => ({
      id,
      resultado: str(formData.get(`resultado_${id}`)),
      fecha: str(formData.get(`fecha_${id}`)) || null,
      recibido_por: str(formData.get(`recibido_${id}`)),
    }))
    .filter((e) => e.resultado);
  const { error } = await supabase.rpc("registrar_entregas_correspondencia", {
    p_planilla: str(formData.get("id")),
    p: entregas,
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Entregas registradas." };
}

const destinoPlanilla = (p: { numero: string }) => ({
  nombre: `${p.numero}.pdf`,
  ruta: rutaPlanilla(p),
  descripcion: `Correspondencia entregada ${p.numero}`,
});

/** Autoriza la carga de la planilla firmada. */
export async function prepararPlanilla(
  id: string,
  archivo: ArchivoElegido,
): Promise<Carga> {
  const { supabase } = await requireAuth();
  const [p, { data: puede }] = await Promise.all([
    getPlanilla(id),
    supabase.rpc("es_ventanilla"),
  ]);
  if (!p || p.cerrada_en || puede !== true) {
    return { ok: false, mensaje: "No se puede adjuntar a esta planilla." };
  }
  return abrirCarga(archivo, destinoPlanilla(p));
}

export async function registrarPlanilla(
  id: string,
  driveFileId: string,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const p = await getPlanilla(id);
  if (!p) return { ok: false, mensaje: "La planilla no existe." };
  return vincularCarga(supabase, id, driveFileId, destinoPlanilla(p));
}

/** Envía la salida a los aprobadores, en orden. */
export async function enviarCorrespondencia(
  id: string,
  aprobadores: string[],
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("enviar_correspondencia_aprobacion", {
    p_id: id,
    p_aprobadores: aprobadores,
  });
  if (error) return fallo(error);
  const c = await leer(supabase, id);
  await emitirNotificaciones(supabase, {
    destinatarios: [aprobadores[0]],
    tipo: "correspondencia_por_firmar",
    asunto: `Pendiente de tu aprobación — ${c?.asunto ?? "Comunicación"}`,
    entidadTipo: "correspondencia",
    entidadId: id,
  });
  refrescar();
  return { ok: true, mensaje: "Enviada a aprobación." };
}

/** El aprobador en turno aprueba o devuelve; queda en la bitácora. */
export async function decidirCorrespondencia(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase, user } = await requireAuth();
  // Una aprobación debe ser de su titular, no de un administrador en "Ver como".
  if (await esSesionImpersonada(user.id)) {
    return { ok: false, mensaje: 'No se puede aprobar en modo "Ver como".' };
  }
  const id = str(formData.get("solicitud_id"));
  const { data, error } = await supabase.rpc("decidir_correspondencia", {
    p_id: id,
    p_aprobar: str(formData.get("decision")) === "aprobar",
    p_comentario: str(formData.get("comentario")),
  });
  if (error) return fallo(error);

  const { estado, siguiente } = data as { estado: string; siguiente?: string };
  const c = await leer(supabase, id);
  const asunto = c?.asunto ?? "Comunicación";
  const comun = { entidadTipo: "correspondencia" as const, entidadId: id };
  if (siguiente) {
    await emitirNotificaciones(supabase, {
      destinatarios: [siguiente],
      tipo: "correspondencia_por_firmar",
      asunto: `Pendiente de tu aprobación — ${asunto}`,
      ...comun,
    });
  } else {
    await emitirNotificaciones(supabase, {
      destinatarios: [c?.creado_por ?? ""],
      tipo: "correspondencia_decidida",
      asunto: `${estado === "aprobada" ? "Aprobada, por enviar" : "Devuelta para corregir"} — ${asunto}`,
      ...comun,
    });
  }
  refrescar();
  return {
    ok: true,
    mensaje: estado === "devuelta" ? "Devuelta." : "Aprobación registrada.",
  };
}

/** CA-24: registra el envío de la salida; cierra la entrada que responde. */
export async function enviarSalida(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase, user } = await requireAuth();
  const id = str(formData.get("id"));
  const { data: radicado, error } = await supabase.rpc(
    "radicar_salida_correspondencia",
    { p_id: id, p_medio: str(formData.get("medio")) || null },
  );
  if (error) return fallo(error);

  const c = await leer(supabase, id);
  let aviso = "";
  if (c?.drive_file_id) {
    try {
      await moverArchivo(
        c.drive_file_id,
        nombreSoporte(c),
        await asegurarRutaCarpetas(rutaSoporte(c)),
      );
    } catch {
      // El envío ya es definitivo: no se deshace por un fallo de Drive.
      aviso =
        " El PDF no se pudo mover a su carpeta de Drive; sigue en Proyectos.";
    }
  }
  if (c && c.creado_por !== user.id) {
    await emitirNotificaciones(supabase, {
      destinatarios: [c.creado_por ?? ""],
      tipo: "correspondencia_decidida",
      asunto: `Enviada ${radicado} — ${c.asunto}`,
      entidadTipo: "correspondencia",
      entidadId: id,
    });
  }
  refrescar();
  return { ok: true, mensaje: `Enviada con el radicado ${radicado}.${aviso}` };
}

/** Genera hojas de etiquetas numeradas para una dependencia (spec 011). */
export async function generarEtiquetas(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { data, error } = await supabase.rpc(
    "generar_etiquetas_correspondencia",
    {
      p_oficina: str(formData.get("oficina_id")) || null,
      p_hojas: Number(str(formData.get("hojas"))) || null,
    },
  );
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Etiquetas generadas.", id: data as string };
}

/** Anula una etiqueta dañada o perdida, con motivo. */
export async function anularEtiqueta(
  _prev: ResultadoCorrespondencia,
  formData: FormData,
): Promise<ResultadoCorrespondencia> {
  const { supabase } = await requireAuth();
  const { error } = await supabase.rpc("anular_etiqueta_correspondencia", {
    p_radicado: radicadoEscrito(formData.get("radicado")),
    p_motivo: str(formData.get("motivo")),
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Etiqueta anulada." };
}

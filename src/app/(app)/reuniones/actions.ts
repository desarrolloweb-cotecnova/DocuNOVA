"use server";

import { headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { requireAuth } from "@/lib/auth/guard";
import { requireCapacidad } from "@/lib/auth/roles-server";
import { esSesionImpersonada } from "@/lib/auth/impersonacion";
import { apruebaTRD } from "@/lib/roles";
import {
  calendarConfigurado,
  eliminarEvento,
  guardarEvento,
} from "@/lib/calendar";
import {
  faltaEnActa,
  instante,
  normalizarActa,
  type DatosReunion,
} from "@/lib/reuniones";
import { getReunion, puedeGestionarReunion } from "@/services/reuniones";

export type ResultadoReunion = {
  ok: boolean;
  mensaje: string;
  id?: string;
  version?: number;
};

type Supabase = Awaited<ReturnType<typeof requireAuth>>["supabase"];

/** Las validaciones de la BD ya vienen en español; el resto se resume. */
function fallo(error: { code?: string; message: string }): ResultadoReunion {
  if (error.code === "P0001") return { ok: false, mensaje: error.message };
  if (error.message.includes("reuniones_horario")) {
    return { ok: false, mensaje: "La hora final debe ser posterior." };
  }
  if (error.message.includes("reuniones_lugar")) {
    return { ok: false, mensaje: "Escribe el lugar de la reunión." };
  }
  if (error.code === "23505") {
    return { ok: false, mensaje: "Ya existe un dato igual registrado." };
  }
  if (/^2[23]/.test(error.code ?? "")) {
    return {
      ok: false,
      mensaje: "Revisa los campos: falta un dato obligatorio o no es válido.",
    };
  }
  return { ok: false, mensaje: `No se pudo completar: ${error.message}` };
}

function refrescar() {
  revalidatePath("/reuniones", "layout");
  revalidatePath("/dashboard");
}

/** Ejecuta una función de la BD y traduce su resultado. */
async function ejecutar(
  funcion: string,
  args: Record<string, unknown>,
  exito: string,
  { personal = false } = {},
): Promise<ResultadoReunion> {
  const { supabase, user } = await requireAuth();
  // Responder, opinar y aprobar son actos del titular de la cuenta (CA-10).
  if (personal && (await esSesionImpersonada(user.id))) {
    return {
      ok: false,
      mensaje: "En modo «Ver como» no puedes responder por otra persona.",
    };
  }
  const { error } = await supabase.rpc(funcion, args);
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: exito };
}

/**
 * Lleva la reunión a Google Calendar y guarda el resultado (CA-4). Devuelve el
 * error, o null si quedó sincronizada o no hay nada que sincronizar.
 */
async function sincronizar(
  supabase: Supabase,
  id: string,
): Promise<string | null> {
  if (!calendarConfigurado()) return null;
  const d = await getReunion(id);
  if (!d?.acta || d.r.estado !== "programada") return null;
  // No se invita a algo que ya pasó.
  if (Date.parse(d.r.fin) < Date.now()) return null;

  const { r, acta } = d;
  const origen = (await headers()).get("origin");
  const manual =
    acta.enlace_virtual && !acta.enlace_de_meet ? acta.enlace_virtual : null;
  let error: string | null = null;
  let meet: string | null = null;
  let confirmados: string[] = [];
  try {
    ({ meet, confirmados } = await guardarEvento({
      id: r.id,
      asunto: r.asunto,
      descripcion: [
        `${r.tipo_nombre} · ${r.unidad_nombre}`,
        `Convoca: ${r.convocante_nombre}`,
        "",
        "Orden del día:",
        ...acta.orden_dia.map((p, i) => `${i + 1}. ${p}`),
        ...(manual ? ["", `Enlace: ${manual}`] : []),
        ...(origen
          ? [
              "",
              `Confirma o deja tu excusa en DocuNOVA: ${origen}/reuniones/${r.id}`,
            ]
          : []),
      ].join("\n"),
      lugar: r.lugar ?? manual,
      inicio: r.inicio,
      fin: r.fin,
      conMeet: r.modalidad !== "presencial" && !manual,
      participantes: d.participantes.flatMap((p) =>
        p.email
          ? [
              {
                email: p.email,
                nombre: p.nombre,
                opcional: p.clase === "invitado",
              },
            ]
          : [],
      ),
    }));
  } catch (e) {
    error = e instanceof Error ? e.message : String(e);
  }
  await supabase.rpc("anotar_calendar_reunion", {
    p_id: id,
    p_error: error,
    p_meet: meet,
    p_confirmados: confirmados,
  });
  return error;
}

/** Aplica `tarea` de a cuatro, para no exceder el ritmo que admite Google. */
async function porTandas<T>(ids: string[], tarea: (id: string) => Promise<T>) {
  const resultados: T[] = [];
  for (let i = 0; i < ids.length; i += 4) {
    resultados.push(...(await Promise.all(ids.slice(i, i + 4).map(tarea))));
  }
  return resultados;
}

/** CA-1 / CA-2: programa (sin `id`) o modifica una reunión. */
export async function guardarReunion(
  id: string | null,
  datos: DatosReunion,
): Promise<ResultadoReunion> {
  const { supabase } = await requireAuth();
  if (!datos.hora_inicio || !datos.hora_fin || datos.fechas.length === 0) {
    return { ok: false, mensaje: "Indica la fecha y las horas." };
  }
  if (datos.enlace && !/^https:\/\/\S+$/.test(datos.enlace.trim())) {
    return {
      ok: false,
      mensaje: "El enlace virtual debe empezar por https://",
    };
  }
  const { fechas, hora_inicio, hora_fin, ...resto } = datos;
  const { data, error } = await supabase.rpc("guardar_reunion", {
    p_id: id,
    p: {
      ...resto,
      horarios: fechas.map((f) => ({
        inicio: instante(f, hora_inicio),
        fin: instante(f, hora_fin),
      })),
    },
  });
  if (error) return fallo(error);
  const ids = data as string[];
  await porTandas(ids, (x) => sincronizar(supabase, x));
  refrescar();
  // Si Calendar falló, el detalle muestra el error y cómo reintentar.
  return { ok: true, mensaje: "Reunión guardada.", id: ids[0] };
}

export async function cancelarReunion(
  id: string,
  motivo: string,
  siguientes: boolean,
): Promise<ResultadoReunion> {
  const { supabase } = await requireAuth();
  const { data, error } = await supabase.rpc("cancelar_reunion", {
    p_id: id,
    p_motivo: motivo,
    p_siguientes: siguientes,
  });
  if (error) return fallo(error);
  const fallidos = calendarConfigurado()
    ? await porTandas(data as string[], (x) => retirarEvento(supabase, x))
    : [];
  refrescar();
  return fallidos.some(Boolean)
    ? {
        ok: false,
        mensaje:
          "Se canceló, pero no se pudo retirar de Google Calendar. Pulsa «Retirar de Calendar».",
      }
    : { ok: true, mensaje: "Reunión cancelada." };
}

async function retirarEvento(
  supabase: Supabase,
  id: string,
): Promise<string | null> {
  let error: string | null = null;
  try {
    await eliminarEvento(id);
  } catch (e) {
    error = e instanceof Error ? e.message : String(e);
  }
  await supabase.rpc("anotar_calendar_reunion", {
    p_id: id,
    p_error: error,
    p_meet: null,
    p_confirmados: [],
  });
  return error;
}

/** Reintenta la sincronización y trae quién aceptó en Calendar. */
export async function sincronizarReunion(
  id: string,
): Promise<ResultadoReunion> {
  const { supabase } = await requireAuth();
  if (!(await puedeGestionarReunion(id))) {
    return { ok: false, mensaje: "No puedes gestionar esta reunión." };
  }
  if (!calendarConfigurado()) {
    return { ok: false, mensaje: "Google Calendar no está configurado." };
  }
  const d = await getReunion(id);
  const error =
    d?.r.estado === "cancelada"
      ? await retirarEvento(supabase, id)
      : await sincronizar(supabase, id);
  refrescar();
  return error
    ? { ok: false, mensaje: `Google Calendar respondió: ${error}` }
    : { ok: true, mensaje: "Sincronizada con Google Calendar." };
}

export async function responderReunion(
  id: string,
  asistira: boolean,
  motivo = "",
): Promise<ResultadoReunion> {
  return ejecutar(
    "responder_reunion",
    { p_id: id, p_asistira: asistira, p_motivo: motivo },
    asistira ? "Asistencia confirmada." : "Excusa registrada.",
    { personal: true },
  );
}

export async function recordarReunion(id: string): Promise<ResultadoReunion> {
  const { supabase } = await requireAuth();
  const { data, error } = await supabase.rpc("recordar_reunion", { p_id: id });
  if (error) return fallo(error);
  refrescar();
  return {
    ok: true,
    mensaje:
      data === 1 ? "Se avisó a 1 persona." : `Se avisó a ${data} personas.`,
  };
}

export async function registrarAsistencia(
  id: string,
  asistentes: string[],
): Promise<ResultadoReunion> {
  return ejecutar(
    "registrar_asistencia",
    { p_id: id, p_asistentes: asistentes },
    "Asistencia registrada.",
  );
}

export async function guardarActa(
  id: string,
  version: number,
  contenido: unknown,
): Promise<ResultadoReunion> {
  const { supabase } = await requireAuth();
  const { data, error } = await supabase.rpc("guardar_acta", {
    p_id: id,
    p_version: version,
    p_contenido: normalizarActa(contenido),
  });
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Acta guardada.", version: data as number };
}

/** CA-9: congela lo último guardado y pide la aprobación. */
export async function enviarActa(id: string): Promise<ResultadoReunion> {
  const d = await getReunion(id);
  if (!d?.acta?.guardada) {
    return { ok: false, mensaje: "Guarda el acta antes de enviarla." };
  }
  const falta = faltaEnActa(d.acta.contenido);
  if (falta) return { ok: false, mensaje: falta };
  return ejecutar("enviar_acta", { p_id: id }, "Acta enviada a aprobación.");
}

export async function retomarActa(id: string): Promise<ResultadoReunion> {
  return ejecutar("retomar_acta", { p_id: id }, "Ya puedes corregir el acta.");
}

export async function aprobarActa(
  id: string,
  sha256: string,
): Promise<ResultadoReunion> {
  return ejecutar(
    "aprobar_acta",
    { p_id: id, p_sha256: sha256 },
    "Aprobaste el acta.",
    { personal: true },
  );
}

export async function observarActa(
  id: string,
  texto: string,
): Promise<ResultadoReunion> {
  return ejecutar(
    "observar_acta",
    { p_id: id, p_texto: texto },
    "Cambio propuesto al encargado del acta.",
    { personal: true },
  );
}

export async function resolverObservacion(
  observacion: string,
  aceptada: boolean,
  respuesta: string,
): Promise<ResultadoReunion> {
  return ejecutar(
    "resolver_observacion",
    {
      p_observacion: observacion,
      p_aceptada: aceptada,
      p_respuesta: respuesta,
    },
    "Respuesta registrada.",
  );
}

/** Crea (sin `id`), renombra o desactiva un tipo de reunión. */
export async function guardarTipoReunion(
  id: string | null,
  nombre: string,
  activo: boolean,
): Promise<ResultadoReunion> {
  const supabase = await requireCapacidad(apruebaTRD);
  const fila = { nombre: nombre.trim(), activo };
  if (!fila.nombre) return { ok: false, mensaje: "Escribe el nombre." };
  const { error } = id
    ? await supabase.from("reunion_tipos").update(fila).eq("id", id)
    : await supabase.from("reunion_tipos").insert(fila);
  if (error) return fallo(error);
  refrescar();
  return { ok: true, mensaje: "Tipo de reunión guardado." };
}

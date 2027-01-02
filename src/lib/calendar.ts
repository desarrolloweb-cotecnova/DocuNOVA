import "server-only";
import { credencialesGoogle, tokenGoogle } from "@/lib/drive";

/**
 * Google Calendar para el módulo de Reuniones (docs/CALENDAR.md). Usa las
 * credenciales de Drive; se activa con GOOGLE_CALENDAR_ID.
 */
const SCOPE = "https://www.googleapis.com/auth/calendar.events";
const API = "https://www.googleapis.com/calendar/v3/calendars";

export type EventoReunion = {
  /** UUID de la reunión; de él sale el id del evento, así reintentar no duplica. */
  id: string;
  asunto: string;
  descripcion: string;
  lugar: string | null;
  inicio: string;
  fin: string;
  /** Crear (o conservar) un enlace de Meet. */
  conMeet: boolean;
  participantes: { email: string; nombre: string; opcional: boolean }[];
};

type Asistente = { email: string; responseStatus?: string };
type Evento = {
  status?: string;
  hangoutLink?: string;
  attendees?: Asistente[];
};

export function calendarConfigurado(): boolean {
  return !!process.env.GOOGLE_CALENDAR_ID?.trim() && credencialesGoogle();
}

async function llamar(
  metodo: string,
  ruta: string,
  cuerpo?: unknown,
): Promise<{ estado: number; datos: Evento; error: string }> {
  const calendario = encodeURIComponent(process.env.GOOGLE_CALENDAR_ID!.trim());
  const res = await fetch(`${API}/${calendario}/events${ruta}`, {
    method: metodo,
    headers: {
      authorization: `Bearer ${await tokenGoogle(SCOPE)}`,
      "content-type": "application/json; charset=UTF-8",
    },
    body: cuerpo ? JSON.stringify(cuerpo) : undefined,
    signal: AbortSignal.timeout(20_000),
  });
  const datos = (await res.json().catch(() => ({}))) as Evento & {
    error?: { message?: string };
  };
  return {
    estado: res.status,
    datos,
    error: res.ok ? "" : (datos.error?.message ?? `Error ${res.status}`),
  };
}

const AVISAR = "conferenceDataVersion=1&sendUpdates=all";

/**
 * Crea o actualiza el evento. Devuelve el enlace de Meet y los correos que
 * aceptaron la invitación en Calendar. Lanza si Google lo rechaza.
 */
export async function guardarEvento(
  e: EventoReunion,
): Promise<{ meet: string | null; confirmados: string[] }> {
  const id = e.id.replaceAll("-", "");
  const previo = await llamar("GET", `/${id}`);
  if (previo.error && previo.estado !== 404) throw new Error(previo.error);
  const existe = previo.estado !== 404;

  // Google reemplaza la lista completa: sin esto se perderían las respuestas.
  const respuestas = new Map(
    (previo.datos.attendees ?? []).map((a) => [
      a.email.toLowerCase(),
      a.responseStatus,
    ]),
  );
  const conMeetPrevio = !!previo.datos.hangoutLink;
  const cuerpo = {
    summary: e.asunto,
    description: e.descripcion,
    location: e.lugar ?? "",
    start: { dateTime: e.inicio, timeZone: "America/Bogota" },
    end: { dateTime: e.fin, timeZone: "America/Bogota" },
    status: "confirmed",
    attendees: e.participantes.map((p) => ({
      email: p.email,
      displayName: p.nombre,
      optional: p.opcional,
      responseStatus: respuestas.get(p.email.toLowerCase()) ?? "needsAction",
    })),
    ...(e.conMeet
      ? conMeetPrevio
        ? {}
        : {
            conferenceData: {
              createRequest: {
                requestId: `${id}-${Date.now()}`,
                conferenceSolutionKey: { type: "hangoutsMeet" },
              },
            },
          }
      : { conferenceData: null }),
  };

  const r = existe
    ? await llamar("PATCH", `/${id}?${AVISAR}`, cuerpo)
    : await llamar("POST", `?${AVISAR}`, {
        ...cuerpo,
        id,
        // Solo los participantes ven el detalle si el calendario se comparte.
        visibility: "private",
      });
  if (r.error) throw new Error(r.error);

  let meet = r.datos.hangoutLink ?? null;
  // Meet puede tardar un instante en asignar el enlace.
  if (e.conMeet && !meet) {
    await new Promise((listo) => setTimeout(listo, 1500));
    meet = (await llamar("GET", `/${id}`)).datos.hangoutLink ?? null;
  }
  return {
    meet: e.conMeet ? meet : null,
    confirmados: [...respuestas]
      .filter(([, estado]) => estado === "accepted")
      .map(([email]) => email),
  };
}

/** Cancela el evento y avisa a los invitados. Si ya no existe, no falla. */
export async function eliminarEvento(id: string): Promise<void> {
  const r = await llamar(
    "DELETE",
    `/${id.replaceAll("-", "")}?sendUpdates=all`,
  );
  if (r.error && ![404, 410].includes(r.estado)) throw new Error(r.error);
}

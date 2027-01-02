import { requireAuth } from "@/lib/auth/guard";
import {
  ESTADO_CORRESPONDENCIA_LABELS,
  FORMATO_LABELS,
  MEDIO_LABELS,
  SENTIDO_LABELS,
  TIPO_CORRESPONDENCIA_LABELS,
  TIPO_PARTICIPANTE_LABELS,
  estadoEntrega,
} from "@/lib/correspondencia";
import { construirListado } from "@/lib/excel";
import { diaISO, fechaHora } from "@/lib/fechas";
import {
  leerFiltros,
  listCorrespondenciaCompleta,
  type CorrespondenciaListado,
} from "@/services/correspondencia";
import { listOficinas } from "@/services/oficinas";

type Celda = string | number | null;

/** Exporta a Excel lo que coincide con los filtros de la bandeja (RLS). */
export async function GET(req: Request) {
  await requireAuth();
  const filtros = leerFiltros(
    Object.fromEntries(new URL(req.url).searchParams),
  );
  let filas: CorrespondenciaListado[];
  try {
    filas = await listCorrespondenciaCompleta(filtros);
  } catch {
    return new Response("No se pudo exportar la correspondencia.", {
      status: 502,
    });
  }
  const oficinas = new Map(
    (await listOficinas()).map((o) => [o.id, o.nombre] as const),
  );

  const columnas: [string, (c: CorrespondenciaListado) => Celda][] = [
    ["Radicado", (c) => c.radicado],
    ["Fecha", (c) => c.radicado_en && diaISO(new Date(c.radicado_en))],
    [
      "Hora",
      (c) =>
        c.radicado_en &&
        fechaHora(c.radicado_en, {
          hour: "2-digit",
          minute: "2-digit",
          hourCycle: "h23",
        }),
    ],
    ["Sentido", (c) => SENTIDO_LABELS[c.sentido]],
    ["Tipo", (c) => TIPO_CORRESPONDENCIA_LABELS[c.tipo]],
    ["Recibida el", (c) => c.recepcion_fecha],
    ["Quién recibió", (c) => c.recepcion_nombre],
    ["Responde a", (c) => c.cita_radicado],
    ["Referencia", (c) => c.referencia],
    ["Asunto", (c) => c.asunto],
    ["Remitente", (c) => c.remitente],
    [
      "Tipo de remitente",
      (c) => c.remitente_tipo && TIPO_PARTICIPANTE_LABELS[c.remitente_tipo],
    ],
    ["Documento remitente", (c) => c.remitente_documento],
    ["Correo", (c) => c.contacto_correo],
    ["Teléfono", (c) => c.contacto_telefono],
    ["Dirección", (c) => c.contacto_direccion],
    ["Destinatario", (c) => c.destinatario],
    [
      "Tipo de destinatario",
      (c) =>
        c.destinatario_tipo && TIPO_PARTICIPANTE_LABELS[c.destinatario_tipo],
    ],
    ["Documento destinatario", (c) => c.destinatario_documento],
    [
      "Oficina que envía",
      (c) =>
        c.es_proyecto
          ? c.oficina_nombre
          : (oficinas.get(c.origen_oficina_id ?? "") ?? null),
    ],
    [
      "Dependencia destinataria",
      (c) => oficinas.get(c.destino_oficina_id ?? "") ?? null,
    ],
    ["Medio", (c) => c.medio && MEDIO_LABELS[c.medio]],
    ["Formato", (c) => c.formato && FORMATO_LABELS[c.formato]],
    ["Folios", (c) => c.folios],
    ["Anexos", (c) => c.anexos],
    ["Oficina asignada", (c) => c.oficina_nombre],
    ["Responsable", (c) => c.responsable_nombre],
    ["Vence", (c) => c.vence_en],
    [
      "Fecha de envío",
      (c) =>
        c.estado === "enviada" && c.cerrado_en
          ? diaISO(new Date(c.cerrado_en))
          : null,
    ],
    ["Estado", (c) => ESTADO_CORRESPONDENCIA_LABELS[c.estado]],
    ["Entrega", (c) => estadoEntrega(c)],
    ["Fecha de recibido", (c) => c.entregado_en],
    ["Recibió", (c) => c.recibido_por],
    ["Radicada por", (c) => c.creado_por_nombre],
  ];

  const libro = construirListado(
    "Correspondencia",
    columnas.map(([nombre]) => nombre),
    filas.map((c) =>
      Object.fromEntries(columnas.map(([nombre, valor]) => [nombre, valor(c)])),
    ),
  );
  // En flujo: Vercel limita a 4,5 MB las respuestas que no lo son.
  return new Response(new Blob([libro]).stream(), {
    headers: {
      "content-type":
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
      "content-disposition": `attachment; filename="correspondencia-${diaISO(new Date())}.xlsx"`,
      "cache-control": "private, no-store",
    },
  });
}

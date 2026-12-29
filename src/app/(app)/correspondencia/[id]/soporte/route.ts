import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import {
  llevaEstampado,
  nombreSoporte,
  tieneEtiqueta,
  type Correspondencia,
} from "@/lib/correspondencia";
import { descargarArchivo, obtenerArchivo } from "@/lib/drive";
import { estamparPdf, pegarEtiqueta } from "@/lib/estampar";
import { datosEtiqueta } from "@/lib/etiqueta";
import { fechaHora } from "@/lib/fechas";
import { servirArchivoDrive } from "@/lib/servir-drive";

/**
 * Abre el PDF de una comunicación (la RLS decide si se ve). Con `?radicado`
 * entrega una copia con el número estampado (salidas) o la etiqueta (entradas).
 */
export async function GET(
  req: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  const { supabase } = await requireAuth();
  const { data } = await supabase
    .from("correspondencia")
    .select(
      "id, radicado, radicado_en, creado_en, sentido, estado, es_proyecto, folios, anexos, destinatario, creado_por_nombre, drive_file_id, archivo_sha256",
    )
    .eq("id", id)
    .maybeSingle();
  const c = data as Correspondencia | null;
  if (!c?.drive_file_id) {
    return NextResponse.json(
      { error: "La comunicación no tiene soporte." },
      { status: 404 },
    );
  }
  // Lo que se muestra debe ser exactamente lo registrado (y firmado).
  const archivo = await obtenerArchivo(c.drive_file_id);
  if (!archivo || archivo.sha256 !== c.archivo_sha256) {
    return NextResponse.json(
      {
        error:
          "El archivo no está en Drive o su contenido no coincide con el registrado.",
      },
      { status: 409 },
    );
  }
  const etiqueta = tieneEtiqueta(c);
  if (
    !new URL(req.url).searchParams.has("radicado") ||
    !(etiqueta || llevaEstampado(c))
  ) {
    return servirArchivoDrive(c.drive_file_id, nombreSoporte(c));
  }

  const original = await descargarArchivo(c.drive_file_id);
  if (!original.ok) {
    return NextResponse.json(
      { error: "No se pudo obtener el archivo desde Google Drive." },
      { status: 502 },
    );
  }
  let copia: Uint8Array;
  try {
    const bytes = await original.arrayBuffer();
    copia = etiqueta
      ? await pegarEtiqueta(bytes, c.radicado!, datosEtiqueta(c))
      : await estamparPdf(
          bytes,
          `COTECNOVA · Radicado ${c.radicado} · ${fechaHora(c.radicado_en!, { dateStyle: "short", timeStyle: "short" })}`,
        );
  } catch {
    return NextResponse.json(
      {
        error:
          "Este PDF está protegido o dañado y no admite el radicado. Abre el original y copia el número.",
      },
      { status: 422 },
    );
  }
  // En flujo: Vercel limita a 4,5 MB las respuestas que no lo son.
  return new NextResponse(new Blob([new Uint8Array(copia)]).stream(), {
    headers: {
      "content-type": "application/pdf",
      "x-content-type-options": "nosniff",
      "content-disposition": `inline; filename="${nombreSoporte(c)}"`,
      "cache-control": "private, no-store",
    },
  });
}

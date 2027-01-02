import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import { nombreSoporte, type Correspondencia } from "@/lib/correspondencia";
import { obtenerArchivo } from "@/lib/drive";
import { servirArchivoDrive } from "@/lib/servir-drive";

/**
 * Abre el PDF de una comunicación que lo tenga, de antes de la spec 011 (la RLS
 * decide si se ve).
 */
export async function GET(
  _req: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  const { supabase } = await requireAuth();
  const { data } = await supabase
    .from("correspondencia")
    .select(
      "id, radicado, radicado_en, creado_en, sentido, drive_file_id, archivo_sha256",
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
  // Lo que se muestra debe ser exactamente lo registrado.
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
  return servirArchivoDrive(c.drive_file_id, nombreSoporte(c));
}

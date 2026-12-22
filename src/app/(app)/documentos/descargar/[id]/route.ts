import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import { servirArchivoDrive } from "@/lib/servir-drive";

/** Descarga la plantilla de un documento tipo formato (la RLS decide si se ve). */
export async function GET(
  _req: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  const { supabase } = await requireAuth();
  const { data: doc } = await supabase
    .from("documentos")
    .select("plantilla_drive_file_id, plantilla_nombre, nombre")
    .eq("id", id)
    .maybeSingle();
  if (!doc?.plantilla_drive_file_id) {
    return NextResponse.json(
      { error: "El documento no tiene plantilla." },
      { status: 404 },
    );
  }
  return servirArchivoDrive(
    doc.plantilla_drive_file_id,
    doc.plantilla_nombre ?? `Plantilla - ${doc.nombre}`,
  );
}

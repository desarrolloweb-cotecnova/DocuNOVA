import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import { obtenerArchivo } from "@/lib/drive";
import { servirArchivoDrive } from "@/lib/servir-drive";
import { getPlanilla } from "@/services/correspondencia";

/** Abre la planilla firmada (la RLS decide si se ve). */
export async function GET(
  _req: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  await requireAuth();
  const p = await getPlanilla(id);
  if (!p?.drive_file_id) {
    return NextResponse.json(
      { error: "La planilla no tiene copia firmada." },
      { status: 404 },
    );
  }
  const archivo = await obtenerArchivo(p.drive_file_id);
  if (!archivo || archivo.sha256 !== p.archivo_sha256) {
    return NextResponse.json(
      {
        error:
          "El archivo no está en Drive o su contenido no coincide con el registrado.",
      },
      { status: 409 },
    );
  }
  return servirArchivoDrive(p.drive_file_id, `${p.numero}.pdf`);
}

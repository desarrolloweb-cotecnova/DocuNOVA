import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import { obtenerArchivo } from "@/lib/drive";
import { servirArchivoDrive } from "@/lib/servir-drive";

/** Abre un archivo de la ventanilla virtual (la RLS decide si se ve). */
export async function GET(
  _req: Request,
  { params }: { params: Promise<{ id: string; adjunto: string }> },
) {
  const { id, adjunto } = await params;
  const { supabase } = await requireAuth();
  const { data: a } = await supabase
    .from("correspondencia_adjuntos")
    .select("nombre, drive_file_id, sha256")
    .eq("id", adjunto)
    .eq("correspondencia_id", id)
    .maybeSingle();
  if (!a) {
    return NextResponse.json(
      { error: "El archivo no existe." },
      { status: 404 },
    );
  }
  // Lo que se muestra debe ser exactamente lo que se radicó.
  const archivo = await obtenerArchivo(a.drive_file_id);
  if (!archivo || archivo.sha256 !== a.sha256) {
    return NextResponse.json(
      {
        error:
          "El archivo no está en Drive o su contenido no coincide con el registrado.",
      },
      { status: 409 },
    );
  }
  return servirArchivoDrive(a.drive_file_id, a.nombre);
}

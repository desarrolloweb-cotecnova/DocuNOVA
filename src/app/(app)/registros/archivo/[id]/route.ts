import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import { servirArchivoDrive } from "@/lib/servir-drive";

/** Abre el archivo adjunto de un registro (la RLS decide si se ve). */
export async function GET(
  _req: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  const { supabase } = await requireAuth();
  const { data: reg } = await supabase
    .from("registros")
    .select("drive_file_id, archivo_nombre")
    .eq("id", id)
    .maybeSingle();
  if (!reg?.drive_file_id) {
    return NextResponse.json(
      { error: "El registro no tiene archivo." },
      { status: 404 },
    );
  }
  return servirArchivoDrive(reg.drive_file_id, reg.archivo_nombre ?? "archivo");
}

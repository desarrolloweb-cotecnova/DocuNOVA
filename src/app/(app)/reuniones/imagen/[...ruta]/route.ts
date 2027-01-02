import { NextResponse } from "next/server";
import { requireAuth } from "@/lib/auth/guard";
import { RUTA_IMAGEN } from "@/lib/reuniones";

/** Imagen de un acta. La RLS del bucket decide quién la ve (CA-3). */
export async function GET(
  _req: Request,
  { params }: { params: Promise<{ ruta: string[] }> },
) {
  const ruta = (await params).ruta.join("/");
  const { supabase } = await requireAuth();
  const { data } = RUTA_IMAGEN.test(ruta)
    ? await supabase.storage.from("reuniones").createSignedUrl(ruta, 60)
    : { data: null };
  if (!data?.signedUrl) {
    return NextResponse.json(
      { error: "Imagen no disponible." },
      { status: 404 },
    );
  }
  return NextResponse.redirect(data.signedUrl);
}

import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import {
  borrarCookiesSesion,
  leerImpersonacion,
} from "@/lib/auth/impersonacion";

/**
 * Cierra la sesión del usuario, borra lo almacenado en el navegador y redirige
 * a /login.
 * Acepta GET (enlaces / redirecciones del proxy) y POST (botón de la app).
 * El parámetro opcional `reason` (p. ej. `domain`) se propaga a /login.
 */
async function handle(request: NextRequest) {
  const { origin, searchParams } = new URL(request.url);
  const reason = searchParams.get("reason");

  const supabase = await createClient();
  // En "Ver como" solo se cierra esta sesión; el cierre global expulsaría al
  // usuario real de sus propios dispositivos.
  const impersonada = (await leerImpersonacion()) !== null;
  await supabase.auth.signOut({ scope: impersonada ? "local" : "global" });
  // Aunque Supabase falle, el navegador no debe conservar ninguna sesión.
  await borrarCookiesSesion();

  const suffix = reason ? `?error=${encodeURIComponent(reason)}` : "";
  // 303: tras el POST del botón, el navegador pide /login con GET.
  const response = NextResponse.redirect(`${origin}/login${suffix}`, 303);
  // Sin "cookies": esa directiva borraría las de todo el dominio institucional.
  response.headers.set("Clear-Site-Data", '"cache", "storage"');
  return response;
}

export async function GET(request: NextRequest) {
  return handle(request);
}

export async function POST(request: NextRequest) {
  return handle(request);
}

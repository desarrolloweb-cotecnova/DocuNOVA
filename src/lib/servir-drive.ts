import "server-only";
import { NextResponse } from "next/server";
import { descargarArchivo } from "@/lib/drive";

/**
 * Sirve un archivo de Drive con la cuenta de servicio: el usuario no necesita
 * permisos en Drive (la autorización ya la hizo la RLS al leer la fila). Solo
 * se muestran en línea los tipos que no ejecutan código en el dominio.
 */
export async function servirArchivoDrive(
  fileId: string,
  nombre: string,
): Promise<NextResponse> {
  const respuesta = await descargarArchivo(fileId);
  if (!respuesta.ok || !respuesta.body) {
    return NextResponse.json(
      { error: "No se pudo obtener el archivo desde Google Drive." },
      { status: 502 },
    );
  }
  const tipo =
    respuesta.headers.get("content-type") ?? "application/octet-stream";
  const enLinea = /^(application\/pdf|image\/(png|jpeg)|text\/plain)\b/.test(
    tipo,
  );
  return new NextResponse(respuesta.body, {
    headers: {
      "content-type": tipo,
      "x-content-type-options": "nosniff",
      "content-disposition": `${enLinea ? "inline" : "attachment"}; filename*=UTF-8''${encodeURIComponent(nombre)}`,
      "cache-control": "private, no-store",
    },
  });
}

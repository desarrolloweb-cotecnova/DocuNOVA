import { MAX_BYTES_REGISTRO, extensionDe } from "@/lib/formularios";

/** Ventanilla virtual: radicación en línea sin usuario (spec 012). */

export const MAX_ARCHIVOS = 5;
export const MAX_BYTES_ARCHIVO = MAX_BYTES_REGISTRO;

const TIPO_POR_EXTENSION: Record<string, string> = {
  pdf: "application/pdf",
  jpg: "image/jpeg",
  jpeg: "image/jpeg",
  png: "image/png",
};
export const ACEPTA = ".pdf,.jpg,.jpeg,.png";

export type ArchivoElegido = { nombre: string; tamano: number };

/** Tipo MIME según la extensión, o null si no se acepta. */
export function tipoAceptado(nombre: string): string | null {
  return TIPO_POR_EXTENSION[extensionDe(nombre)] ?? null;
}

/** Problema de los archivos elegidos, o null si sirven. */
export function problemaArchivos(archivos: ArchivoElegido[]): string | null {
  if (archivos.length === 0) return "Adjunta al menos un archivo.";
  if (archivos.length > MAX_ARCHIVOS) {
    return `Adjunta máximo ${MAX_ARCHIVOS} archivos.`;
  }
  for (const a of archivos) {
    if (!tipoAceptado(a.nombre)) {
      return `«${a.nombre}» no se acepta: solo PDF e imágenes JPG o PNG.`;
    }
    if (!(a.tamano > 0)) return `«${a.nombre}» está vacío.`;
    if (a.tamano > MAX_BYTES_ARCHIVO) return `«${a.nombre}» supera 25 MB.`;
  }
  return null;
}

/** ¿El contenido empieza como el tipo que dice ser? */
export function firmaCoincide(tipo: string, inicio: Uint8Array): boolean {
  const empieza = (...bytes: number[]) =>
    bytes.every((b, i) => inicio[i] === b);
  if (tipo === "image/jpeg") return empieza(0xff, 0xd8, 0xff);
  if (tipo === "image/png") return empieza(0x89, 0x50, 0x4e, 0x47);
  // Un PDF puede traer bytes antes de la cabecera, dentro del primer KB.
  return (
    tipo === "application/pdf" &&
    new TextDecoder("latin1").decode(inicio.slice(0, 1024)).includes("%PDF-")
  );
}

/** Nombre en Drive: numerado y sin caracteres que estorben. */
export function nombreAdjunto(orden: number, nombre: string): string {
  const ext = extensionDe(nombre);
  const base = nombre
    .slice(0, nombre.length - ext.length - 1)
    .replace(/[\\/:*?"<>|\p{Cc}]+/gu, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 120);
  return `${orden}. ${base || "archivo"}.${ext}`;
}

/** Una radicación terminada, para el comprobante. */
export type Comprobante = { radicado: string; radicadoEn: string };

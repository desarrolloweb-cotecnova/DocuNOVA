import {
  TIPOS_CAMPO,
  type CampoFormulario,
  type TipoCampo,
  type TipoDocumento,
} from "@/lib/tipos";
import { diaISO } from "@/lib/fechas";

/** Límite de tamaño de un archivo adjunto a un registro. */
export const MAX_BYTES_REGISTRO = 25 * 1024 * 1024;

/** Extensiones aceptadas al adjuntar, según el tipo de documento. */
export const EXTENSIONES_POR_TIPO: Record<TipoDocumento, string[]> = {
  consulta: ["pdf"],
  formato: ["pdf", "doc", "docx", "xls", "xlsx", "odt", "ods"],
  formulario_electronico: [],
};

export function extensionDe(nombre: string): string {
  const i = nombre.lastIndexOf(".");
  return i < 0 ? "" : nombre.slice(i + 1).toLowerCase();
}

/** ¿Se puede adjuntar este archivo a un documento de este tipo? */
export function archivoPermitido(
  tipo: TipoDocumento,
  nombre: string,
  mimeType: string,
): boolean {
  const ext = extensionDe(nombre);
  if (!EXTENSIONES_POR_TIPO[tipo].includes(ext)) return false;
  // En consulta solo PDF: también se exige el tipo MIME (CA-2).
  if (tipo === "consulta") return mimeType === "application/pdf";
  return true;
}

/** Quita caracteres que Drive o los sistemas de archivos no toleran bien. */
function limpiar(texto: string): string {
  return texto
    .replace(/[\\/:*?"<>|]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

/**
 * Nombre del archivo en Drive: `Documento - Persona - AAAA-MM-DD.ext` (CA-5).
 * La persona sale del perfil del usuario autenticado.
 */
export function nombreArchivoDrive(
  documento: string,
  persona: string,
  original: string,
  fecha: Date = new Date(),
): string {
  const ext = extensionDe(original);
  const dia = diaISO(fecha);
  const base = `${limpiar(documento)} - ${limpiar(persona)} - ${dia}`;
  return ext ? `${base}.${ext}` : base;
}

type Resultado<T> = { ok: true; valor: T } | { ok: false; mensaje: string };

/** Valida y normaliza la definición de campos que arma el administrador. */
export function validarCampos(entrada: unknown): Resultado<CampoFormulario[]> {
  if (!Array.isArray(entrada)) {
    return { ok: false, mensaje: "La definición del formulario no es válida." };
  }
  const campos: CampoFormulario[] = [];
  const ids = new Set<string>();
  for (const [i, c] of entrada.entries()) {
    const n = i + 1;
    const etiqueta = typeof c?.etiqueta === "string" ? c.etiqueta.trim() : "";
    const tipo = c?.tipo as TipoCampo;
    if (!etiqueta)
      return { ok: false, mensaje: `El campo ${n} no tiene etiqueta.` };
    if (!TIPOS_CAMPO.includes(tipo)) {
      return {
        ok: false,
        mensaje: `El campo "${etiqueta}" tiene un tipo inválido.`,
      };
    }
    const id =
      typeof c?.id === "string" && c.id.trim() ? c.id.trim() : `campo_${n}`;
    if (ids.has(id)) return { ok: false, mensaje: `Campo repetido: ${id}.` };
    ids.add(id);
    const campo: CampoFormulario = {
      id,
      etiqueta,
      tipo,
      obligatorio: Boolean(c?.obligatorio),
    };
    if (tipo === "seleccion") {
      const opciones = (Array.isArray(c?.opciones) ? c.opciones : [])
        .map((o: unknown) => (typeof o === "string" ? o.trim() : ""))
        .filter(Boolean);
      if (opciones.length === 0) {
        return {
          ok: false,
          mensaje: `"${etiqueta}" necesita al menos una opción.`,
        };
      }
      campo.opciones = opciones;
    }
    campos.push(campo);
  }
  return { ok: true, valor: campos };
}

/** Valida las respuestas del usuario contra la definición del formulario. */
export function validarRespuestas(
  campos: CampoFormulario[],
  entrada: Record<string, string | undefined>,
): Resultado<Record<string, string | number | boolean | null>> {
  const datos: Record<string, string | number | boolean | null> = {};
  for (const c of campos) {
    const crudo = (entrada[c.id] ?? "").trim();
    if (c.tipo === "casilla") {
      const marcado = crudo === "on" || crudo === "1" || crudo === "true";
      if (c.obligatorio && !marcado) {
        return { ok: false, mensaje: `Debes marcar "${c.etiqueta}".` };
      }
      datos[c.id] = marcado;
      continue;
    }
    if (!crudo) {
      if (c.obligatorio) {
        return { ok: false, mensaje: `"${c.etiqueta}" es obligatorio.` };
      }
      datos[c.id] = null;
      continue;
    }
    if (c.tipo === "numero") {
      const num = Number(crudo);
      if (!Number.isFinite(num)) {
        return { ok: false, mensaje: `"${c.etiqueta}" debe ser un número.` };
      }
      datos[c.id] = num;
    } else if (c.tipo === "fecha") {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(crudo) || isNaN(Date.parse(crudo))) {
        return { ok: false, mensaje: `"${c.etiqueta}" debe ser una fecha.` };
      }
      datos[c.id] = crudo;
    } else if (c.tipo === "seleccion") {
      if (!c.opciones?.includes(crudo)) {
        return {
          ok: false,
          mensaje: `"${c.etiqueta}" tiene una opción inválida.`,
        };
      }
      datos[c.id] = crudo;
    } else {
      datos[c.id] = crudo;
    }
  }
  return { ok: true, valor: datos };
}

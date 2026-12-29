/** Etiqueta térmica de las entradas (spec 010). Medidas en milímetros. */

import type { Correspondencia } from "@/lib/correspondencia";
import { fechaHora } from "@/lib/fechas";

export type Medida = { ancho: number; alto: number };

export const MEDIDAS: Medida[] = [
  { ancho: 50, alto: 25 },
  { ancho: 50, alto: 30 },
  { ancho: 60, alto: 40 },
  { ancho: 80, alto: 50 },
  { ancho: 100, alto: 50 },
];
export const MEDIDA_INICIAL = MEDIDAS[1];

const MARGEN = 2;
const INTERLINEA = 1.2;
export const ENCABEZADO = "COTECNOVA · Recibido";

/** Datos bajo el radicado, del más al menos importante. */
export function datosEtiqueta(
  c: Pick<
    Correspondencia,
    "radicado_en" | "folios" | "anexos" | "destinatario" | "creado_por_nombre"
  >,
): string[] {
  return [
    fechaHora(c.radicado_en!, { dateStyle: "short", timeStyle: "short" }),
    `Folios: ${c.folios}`,
    ...(c.anexos ? [`Anexos: ${c.anexos}`] : []),
    `Para: ${c.destinatario}`,
    `Recibió: ${c.creado_por_nombre}`,
  ];
}

export function medidaValida({ ancho, alto }: Medida): boolean {
  return ancho >= 40 && ancho <= 150 && alto >= 20 && alto <= 150;
}

/** Lee la medida guardada (`50x30`); si no sirve, la inicial. */
export function leerMedida(texto: string | null): Medida {
  const [ancho, alto] = (texto ?? "").split("x").map(Number);
  const medida = { ancho, alto };
  return medidaValida(medida) ? medida : MEDIDA_INICIAL;
}

/** Tamaños para que el contenido quepa sin cortarse, sea cual sea el rollo. */
export function distribuir({ ancho, alto }: Medida) {
  const altoUtil = alto - MARGEN * 2;
  const qr = Math.min(altoUtil, ancho * 0.36);
  const anchoTexto = ancho - MARGEN * 3 - qr;
  // Un radicado tiene 13 caracteres; en negrita ocupan unos 0,66 em cada uno.
  const radicado = Math.min(anchoTexto / (13 * 0.66), altoUtil * 0.25);
  const texto = Math.min(3.5, Math.max(2, altoUtil * 0.09));
  const lineas = Math.floor(
    (altoUtil - radicado * INTERLINEA) / (texto * INTERLINEA),
  );
  return {
    encabezado: Math.min(texto, anchoTexto / (ENCABEZADO.length * 0.6)),
    // Caracteres que caben en un renglón (unos 0,5 em cada uno).
    caracteres: Math.floor(anchoTexto / (texto * 0.5)),
    margen: MARGEN,
    interlinea: INTERLINEA,
    qr,
    radicado,
    texto,
    lineas,
  };
}

/**
 * Reparte el alto entre los datos: descarta los últimos si no caben y usa los
 * renglones que sobren para mostrar en dos los textos más largos.
 */
export function repartirRenglones(
  datos: string[],
  medida: Medida,
): { texto: string; renglones: 1 | 2 }[] {
  const { lineas, caracteres } = distribuir(medida);
  const caben = datos.slice(0, Math.max(0, lineas - 1));
  const dobles = caben
    .filter((texto) => texto.length > caracteres)
    .sort((a, b) => b.length - a.length)
    .slice(0, Math.max(0, lineas - 1 - caben.length));
  return caben.map((texto) => ({
    texto,
    renglones: dobles.includes(texto) ? 2 : 1,
  }));
}

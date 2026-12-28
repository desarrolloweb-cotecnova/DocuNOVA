/** Etiqueta térmica de las entradas (spec 010). Medidas en milímetros. */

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
  // Un radicado tiene 13 caracteres; en negrita ocupan unos 0,62 em cada uno.
  const radicado = Math.min(anchoTexto / (13 * 0.62), altoUtil * 0.25);
  const texto = Math.min(3.5, Math.max(2, altoUtil * 0.09));
  const lineas = Math.floor(
    (altoUtil - radicado * INTERLINEA) / (texto * INTERLINEA),
  );
  return {
    margen: MARGEN,
    interlinea: INTERLINEA,
    qr,
    radicado,
    texto,
    lineas,
  };
}

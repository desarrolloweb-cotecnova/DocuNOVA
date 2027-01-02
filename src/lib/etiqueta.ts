/** Hojas de etiquetas preimpresas de las entradas (spec 011). En milímetros. */

/** Hoja de 16 × 22,2 cm con 32 etiquetas de 3,8 × 2,5 cm. */
export const HOJA = {
  ancho: 160,
  alto: 222,
  columnas: 4,
  filas: 8,
  etiqueta: { ancho: 38, alto: 25 },
};
/** Cada número ocupa dos etiquetas: la del original y la del recibido. */
export const NUMEROS_POR_HOJA = (HOJA.columnas * HOJA.filas) / 2;
export const MAX_HOJAS = 20;

/**
 * Ruta en `public/` del escudo de Cotecnova. Mientras sea null la etiqueta lleva
 * el nombre de la institución en su lugar.
 */
export const ESCUDO: string | null = null;

/** Posición de la primera etiqueta y separación entre ellas. */
export type Ajuste = {
  izquierda: number;
  arriba: number;
  entreColumnas: number;
  entreFilas: number;
};
/** Estimado de la foto del producto: se afina con la hoja de prueba. */
export const AJUSTE_INICIAL: Ajuste = {
  izquierda: 1.6,
  arriba: 4.3,
  entreColumnas: 1.6,
  entreFilas: 2.1,
};

/** ¿Caben todas las etiquetas en la hoja? */
export function ajusteValido(a: Ajuste): boolean {
  const { ancho, alto, columnas, filas, etiqueta } = HOJA;
  return (
    Object.values(a).every((v) => Number.isFinite(v) && v >= 0) &&
    a.izquierda +
      columnas * etiqueta.ancho +
      (columnas - 1) * a.entreColumnas <=
      ancho + 0.001 &&
    a.arriba + filas * etiqueta.alto + (filas - 1) * a.entreFilas <=
      alto + 0.001
  );
}

/** Lee el ajuste guardado en el equipo; si no sirve, el inicial. */
export function leerAjuste(texto: string | null): Ajuste {
  try {
    const a = { ...AJUSTE_INICIAL, ...JSON.parse(texto ?? "{}") } as Ajuste;
    return ajusteValido(a) ? a : AJUSTE_INICIAL;
  } catch {
    return AJUSTE_INICIAL;
  }
}

/** Alto de letra para que el radicado quepa en `ancho` en una sola línea. */
export function letraRadicado(radicado: string, ancho: number): number {
  // En negrita, un carácter ocupa como mucho unos 0,68 em.
  return Math.min(3, ancho / (radicado.length * 0.68));
}

/** Parte la lista en grupos de `n`. */
export function enGrupos<T>(lista: T[], n: number): T[][] {
  return Array.from({ length: Math.ceil(lista.length / n) }, (_, i) =>
    lista.slice(i * n, (i + 1) * n),
  );
}

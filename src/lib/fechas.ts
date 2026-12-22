/**
 * Fechas en hora de Colombia. El servidor (Vercel) corre en UTC: sin fijar la
 * zona, lo creado después de las 7 p. m. aparecería con la fecha del día
 * siguiente y no coincidiría con lo que pinta el navegador.
 */
const ZONA = "America/Bogota";

export function fechaCorta(iso: string): string {
  return new Date(iso).toLocaleDateString("es-CO", { timeZone: ZONA });
}

export function fechaHora(
  fecha: string | Date,
  opciones: Intl.DateTimeFormatOptions = {},
): string {
  return new Date(fecha).toLocaleString("es-CO", {
    ...opciones,
    timeZone: ZONA,
  });
}

/** Día en formato AAAA-MM-DD. */
export function diaISO(fecha: Date): string {
  return fecha.toLocaleDateString("en-CA", { timeZone: ZONA });
}

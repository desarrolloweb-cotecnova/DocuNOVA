import { PDFDocument, StandardFonts, degrees, rgb } from "@cantoo/pdf-lib";

const TAMANO = 9;
const MARGEN = 18;
const RELLENO = 3;

/**
 * Copia del PDF con un texto en la esquina superior derecha de la primera
 * página (spec 010). No modifica los bytes recibidos: el original firmado
 * conserva su huella.
 */
export async function estamparPdf(
  original: ArrayBuffer | Uint8Array,
  texto: string,
): Promise<Uint8Array> {
  const pdf = await PDFDocument.load(original);
  const fuente = await pdf.embedFont(StandardFonts.HelveticaBold);
  const pagina = pdf.getPage(0);
  const { x: x0, y: y0, width, height } = pagina.getCropBox();
  const giro = ((pagina.getRotation().angle % 360) + 360) % 360;
  const anchoVisible = giro % 180 === 0 ? width : height;

  // Los espacios finos de las fechas no existen en las fuentes estándar.
  const linea = texto.replace(/\s/g, " ");
  const disponible = anchoVisible - 2 * (MARGEN + RELLENO);
  const tamano = Math.min(
    TAMANO,
    disponible / fuente.widthOfTextAtSize(linea, 1),
  );
  const ancho = fuente.widthOfTextAtSize(linea, tamano);

  // De "lo que se ve" (desde arriba a la izquierda) a coordenadas de la página,
  // que en los escaneos suele venir girada.
  const ubicar = (izquierda: number, arriba: number) => {
    const rotate = degrees(giro);
    if (giro === 90) return { x: x0 + arriba, y: y0 + izquierda, rotate };
    if (giro === 180) {
      return { x: x0 + width - izquierda, y: y0 + arriba, rotate };
    }
    if (giro === 270) {
      return { x: x0 + width - arriba, y: y0 + height - izquierda, rotate };
    }
    return { x: x0 + izquierda, y: y0 + height - arriba, rotate };
  };

  const izquierda = anchoVisible - MARGEN - RELLENO - ancho;
  const base = MARGEN + tamano;
  pagina.drawRectangle({
    ...ubicar(izquierda - RELLENO, base + RELLENO),
    width: ancho + 2 * RELLENO,
    height: tamano + 2 * RELLENO,
    color: rgb(1, 1, 1),
  });
  pagina.drawText(linea, {
    ...ubicar(izquierda, base),
    size: tamano,
    font: fuente,
    color: rgb(0, 0, 0),
  });
  return pdf.save();
}

import {
  PDFDocument,
  StandardFonts,
  degrees,
  rgb,
  type PDFFont,
  type PDFPage,
} from "@cantoo/pdf-lib";
import { encode } from "uqr";
import {
  ENCABEZADO,
  distribuir,
  repartirRenglones,
  type Medida,
} from "@/lib/etiqueta";

const TAMANO = 9;
const MARGEN = 18;
const RELLENO = 3;
const MM = 72 / 25.4;
/** Etiqueta sobre el PDF, en una hoja carta; en otras crece en proporción. */
const MEDIDA_PDF: Medida = { ancho: 70, alto: 30 };
const ANCHO_CARTA = 612;

/**
 * Lleva de "lo que se ve" (desde arriba a la izquierda) a coordenadas de la
 * página, que en los escaneos suele venir girada.
 */
function lienzo(pagina: PDFPage) {
  const { x: x0, y: y0, width, height } = pagina.getCropBox();
  const giro = ((pagina.getRotation().angle % 360) + 360) % 360;
  return {
    ancho: giro % 180 === 0 ? width : height,
    menorLado: Math.min(width, height),
    ubicar: (izquierda: number, arriba: number) => {
      const rotate = degrees(giro);
      if (giro === 90) return { x: x0 + arriba, y: y0 + izquierda, rotate };
      if (giro === 180) {
        return { x: x0 + width - izquierda, y: y0 + arriba, rotate };
      }
      if (giro === 270) {
        return { x: x0 + width - arriba, y: y0 + height - izquierda, rotate };
      }
      return { x: x0 + izquierda, y: y0 + height - arriba, rotate };
    },
  };
}

/** Las fuentes estándar no tienen todos los caracteres (p. ej. emojis). */
function imprimible(texto: string, fuente: PDFFont): string {
  const admitidos = new Set(fuente.getCharacterSet());
  return [...texto.replace(/\s/g, " ")]
    .map((l) => (admitidos.has(l.codePointAt(0)!) ? l : "?"))
    .join("");
}

/** Parte un texto en renglones y recorta el último si no cabe. */
function partir(
  texto: string,
  renglones: number,
  cabe: (t: string) => boolean,
): string[] {
  if (cabe(texto)) return [texto];
  if (renglones > 1) {
    const palabras = texto.split(" ");
    for (let n = palabras.length - 1; n > 0; n--) {
      const inicio = palabras.slice(0, n).join(" ");
      if (cabe(inicio)) {
        const resto = palabras.slice(n).join(" ");
        return [inicio, ...partir(resto, renglones - 1, cabe)];
      }
    }
  }
  let corto = texto;
  while (corto && !cabe(`${corto}…`)) corto = corto.slice(0, -1);
  return [`${corto.trimEnd()}…`];
}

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
  const { ancho: anchoVisible, ubicar } = lienzo(pagina);

  // Los espacios finos de las fechas no existen en las fuentes estándar.
  const linea = texto.replace(/\s/g, " ");
  const disponible = anchoVisible - 2 * (MARGEN + RELLENO);
  const tamano = Math.min(
    TAMANO,
    disponible / fuente.widthOfTextAtSize(linea, 1),
  );
  const ancho = fuente.widthOfTextAtSize(linea, tamano);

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

/**
 * Copia del PDF con la etiqueta de la entrada (QR, radicado y datos) en la
 * esquina superior derecha de la primera página. No modifica el original.
 */
export async function pegarEtiqueta(
  original: ArrayBuffer | Uint8Array,
  radicado: string,
  datos: string[],
): Promise<Uint8Array> {
  const pdf = await PDFDocument.load(original);
  const normal = await pdf.embedFont(StandardFonts.Helvetica);
  const negrita = await pdf.embedFont(StandardFonts.HelveticaBold);
  const pagina = pdf.getPage(0);
  const { ancho: anchoVisible, menorLado, ubicar } = lienzo(pagina);
  const escala = menorLado / ANCHO_CARTA;
  const mm = MM * escala;
  const d = distribuir(MEDIDA_PDF);
  const x0 = anchoVisible - MARGEN * escala - MEDIDA_PDF.ancho * mm;
  const y0 = MARGEN * escala;
  const negro = rgb(0, 0, 0);

  /** Rectángulo en milímetros, desde la esquina superior izquierda. */
  const rectangulo = (x: number, y: number, ancho: number, alto: number) => ({
    ...ubicar(x0 + x * mm, y0 + (y + alto) * mm),
    width: ancho * mm,
    height: alto * mm,
  });
  pagina.drawRectangle({
    ...rectangulo(0, 0, MEDIDA_PDF.ancho, MEDIDA_PDF.alto),
    color: rgb(1, 1, 1),
    borderColor: rgb(0.6, 0.6, 0.6),
    borderWidth: 0.5 * escala,
  });

  const { data: modulos } = encode(radicado, { ecc: "M", border: 0 });
  const lado = d.qr / modulos.length;
  modulos.forEach((fila, f) => {
    for (let c = 0; c < fila.length; c++) {
      if (!fila[c]) continue;
      const desde = c;
      while (fila[c + 1]) c++;
      pagina.drawRectangle({
        ...rectangulo(
          d.margen + desde * lado,
          d.margen + f * lado,
          (c - desde + 1) * lado,
          lado,
        ),
        color: negro,
      });
    }
  });

  const xTexto = d.margen * 2 + d.qr;
  const anchoTexto = (MEDIDA_PDF.ancho - d.margen - xTexto) * mm;
  let y = d.margen;
  const escribir = (texto: string, tamano: number, font: PDFFont) => {
    pagina.drawText(texto, {
      ...ubicar(x0 + xTexto * mm, y0 + (y + tamano * 0.95) * mm),
      size: tamano * mm,
      font,
      color: negro,
    });
    y += tamano * d.interlinea;
  };
  escribir(ENCABEZADO, d.encabezado, negrita);
  escribir(radicado, d.radicado, negrita);
  for (const { texto, renglones } of repartirRenglones(datos, MEDIDA_PDF)) {
    for (const renglon of partir(
      imprimible(texto, normal),
      renglones,
      (t) => normal.widthOfTextAtSize(t, d.texto * mm) <= anchoTexto,
    )) {
      escribir(renglon, d.texto, normal);
    }
  }
  return pdf.save();
}

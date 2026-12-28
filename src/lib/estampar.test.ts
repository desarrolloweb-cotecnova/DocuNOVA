// @vitest-environment node
import { describe, expect, it } from "vitest";
import { PDFDocument, degrees } from "@cantoo/pdf-lib";
import { estamparPdf } from "./estampar";

async function pdf(giro: number, ancho = 612, alto = 792) {
  const doc = await PDFDocument.create();
  doc.addPage([ancho, alto]).setRotation(degrees(giro));
  doc.addPage([ancho, alto]);
  return doc.save();
}

describe("estamparPdf", () => {
  it("deja intacto el original y conserva páginas y giro", async () => {
    for (const giro of [0, 90, 180, 270]) {
      const original = await pdf(giro);
      const antes = original.slice();
      const copia = await estamparPdf(
        original,
        "Radicado S-2026-000045 · 28/12/26, 8:30\u202fp.\u00a0m.",
      );
      expect(original).toEqual(antes);
      expect(copia).not.toEqual(antes);
      const leida = await PDFDocument.load(copia);
      expect(leida.getPageCount()).toBe(2);
      expect(leida.getPage(0).getRotation().angle).toBe(giro);
    }
  });

  it("rechaza lo que no es un PDF", async () => {
    await expect(
      estamparPdf(new TextEncoder().encode("hola"), "x"),
    ).rejects.toThrow();
  });
});

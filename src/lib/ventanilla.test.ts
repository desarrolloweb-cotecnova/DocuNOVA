import { describe, expect, it } from "vitest";
import { firmaCoincide, nombreAdjunto, problemaArchivos } from "./ventanilla";

const a = (nombre: string, tamano = 10) => ({ nombre, tamano });

describe("ventanilla virtual", () => {
  it("solo acepta PDF e imágenes, hasta cinco y de 25 MB", () => {
    expect(problemaArchivos([a("Carta.PDF"), a("foto.jpeg")])).toBeNull();
    expect(problemaArchivos([])).toMatch(/al menos uno?/);
    expect(problemaArchivos([a("hoja.docx")])).toMatch(/no se acepta/);
    expect(problemaArchivos([a("x.pdf.exe")])).toMatch(/no se acepta/);
    expect(problemaArchivos([a("x.pdf", 0)])).toMatch(/vacío/);
    expect(problemaArchivos([a("x.pdf", 26 * 1024 * 1024)])).toMatch(/25 MB/);
    expect(problemaArchivos(Array(6).fill(a("x.pdf")))).toMatch(/máximo 5/);
  });

  it("reconoce el contenido y no se fía de la extensión", () => {
    const pdf = new TextEncoder().encode("%PDF-1.7 …");
    const html = new TextEncoder().encode("<html><script>");
    expect(firmaCoincide("application/pdf", pdf)).toBe(true);
    expect(firmaCoincide("application/pdf", html)).toBe(false);
    expect(firmaCoincide("image/png", pdf)).toBe(false);
    expect(
      firmaCoincide("image/jpeg", new Uint8Array([0xff, 0xd8, 0xff, 0xe0])),
    ).toBe(true);
    expect(firmaCoincide("text/html", html)).toBe(false);
  });

  it("limpia el nombre que se guarda", () => {
    expect(nombreAdjunto(1, "../a/b:c.PDF")).toBe("1. .. a b c.pdf");
    expect(nombreAdjunto(2, ".png")).toBe("2. archivo.png");
  });
});

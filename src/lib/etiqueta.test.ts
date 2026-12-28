import { describe, expect, it } from "vitest";
import { MEDIDAS, MEDIDA_INICIAL, distribuir, leerMedida } from "./etiqueta";

describe("etiqueta", () => {
  it("cabe en cualquier medida y conserva entidad, fecha y folios", () => {
    for (const m of [
      ...MEDIDAS,
      { ancho: 40, alto: 20 },
      { ancho: 40, alto: 150 },
      { ancho: 150, alto: 20 },
      { ancho: 150, alto: 150 },
    ]) {
      const d = distribuir(m);
      expect(d.lineas).toBeGreaterThanOrEqual(3);
      expect(
        (d.radicado + d.lineas * d.texto) * d.interlinea + d.margen * 2,
      ).toBeLessThanOrEqual(m.alto + 0.001);
      expect(d.qr + d.margen * 3 + d.radicado * 13 * 0.62).toBeLessThanOrEqual(
        m.ancho + 0.001,
      );
    }
  });

  it("ignora una medida guardada que no sirve", () => {
    expect(leerMedida("80x50")).toEqual({ ancho: 80, alto: 50 });
    for (const mala of [null, "", "x", "5x5", "900x30", "abc"]) {
      expect(leerMedida(mala)).toEqual(MEDIDA_INICIAL);
    }
  });
});

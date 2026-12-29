import { describe, expect, it } from "vitest";
import {
  MEDIDAS,
  MEDIDA_INICIAL,
  distribuir,
  leerMedida,
  repartirRenglones,
} from "./etiqueta";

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
      expect(d.qr + d.margen * 3 + d.radicado * 13 * 0.66).toBeLessThanOrEqual(
        m.ancho + 0.001,
      );
    }
  });

  it("da dos renglones a los textos largos solo si sobra alto", () => {
    const largo = "Para: Vicerrectoría Académica y de Investigación";
    const datos = [
      "29/12/26, 10:37 a. m.",
      "Folios: 3",
      "Anexos: 1 CD",
      largo,
      "Recibió: Desarrollo Web",
    ];
    for (const m of [...MEDIDAS, { ancho: 40, alto: 20 }]) {
      const usados = repartirRenglones(datos, m).reduce(
        (n, r) => n + r.renglones,
        1,
      );
      expect(usados).toBeLessThanOrEqual(distribuir(m).lineas);
    }
    expect(
      repartirRenglones(datos, { ancho: 60, alto: 40 }).map((r) => r.renglones),
    ).toEqual([1, 1, 1, 2, 2]);
  });

  it("ignora una medida guardada que no sirve", () => {
    expect(leerMedida("80x50")).toEqual({ ancho: 80, alto: 50 });
    for (const mala of [null, "", "x", "5x5", "900x30", "abc"]) {
      expect(leerMedida(mala)).toEqual(MEDIDA_INICIAL);
    }
  });
});

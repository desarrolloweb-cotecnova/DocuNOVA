import { describe, expect, it } from "vitest";
import {
  AJUSTE_INICIAL,
  ajusteValido,
  enGrupos,
  leerAjuste,
  letraRadicado,
} from "./etiqueta";

describe("hojas de etiquetas", () => {
  it("el ajuste inicial cabe en la hoja y uno excesivo no", () => {
    expect(ajusteValido(AJUSTE_INICIAL)).toBe(true);
    expect(ajusteValido({ ...AJUSTE_INICIAL, entreFilas: 4 })).toBe(false);
    expect(ajusteValido({ ...AJUSTE_INICIAL, izquierda: -1 })).toBe(false);
    expect(ajusteValido({ ...AJUSTE_INICIAL, arriba: NaN })).toBe(false);
  });

  it("ignora un ajuste guardado que no sirve", () => {
    const bueno = { ...AJUSTE_INICIAL, arriba: 5 };
    expect(leerAjuste(JSON.stringify(bueno))).toEqual(bueno);
    for (const malo of [
      null,
      "",
      "x",
      "null",
      '{"arriba":"a"}',
      '{"arriba":90}',
    ]) {
      expect(leerAjuste(malo)).toEqual(AJUSTE_INICIAL);
    }
  });

  it("reduce la letra para que un radicado largo no se corte", () => {
    const corto = "E-1011-2027-0001-K7QP";
    const largo = "E-PRUEBA2-2027-10001-K7QP";
    expect(letraRadicado(corto, 34) * corto.length * 0.68).toBeLessThanOrEqual(
      34.001,
    );
    expect(letraRadicado(largo, 34)).toBeLessThan(letraRadicado(corto, 34));
  });

  it("agrupa los números por hoja", () => {
    expect(enGrupos([1, 2, 3, 4, 5], 2)).toEqual([[1, 2], [3, 4], [5]]);
  });
});

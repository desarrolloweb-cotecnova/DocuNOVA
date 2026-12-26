import { describe, expect, it } from "vitest";
import {
  fechaDia,
  limpiarBusqueda,
  nombreSoporte,
  rutaSoporte,
  situacionPlazo,
} from "./correspondencia";

const base = {
  id: "abcdef12-0000-4000-8000-000000000000",
  sentido: "entrada" as const,
  radicado: null,
  radicado_en: null,
  // 1 de enero en UTC, todavía 31 de diciembre en Colombia.
  creado_en: "2027-01-01T03:00:00Z",
};

describe("correspondencia", () => {
  it("clasifica el plazo solo mientras está abierta", () => {
    const s = (vence_en: string | null, estado = "en_tramite" as const) =>
      situacionPlazo({ vence_en, estado }, "2026-12-24", "2026-12-30");
    expect(s("2026-12-23")).toBe("vencida");
    expect(s("2026-12-24")).toBe("por_vencer");
    expect(s("2026-12-30")).toBe("por_vencer");
    expect(s("2026-12-31")).toBe("a_tiempo");
    expect(s(null)).toBeNull();
    expect(
      situacionPlazo(
        { vence_en: "2026-01-01", estado: "cerrada" },
        "2026-12-24",
        "2026-12-30",
      ),
    ).toBeNull();
  });

  it("nombra y ubica el soporte según tenga o no radicado", () => {
    expect(nombreSoporte(base)).toBe("PROYECTO-abcdef12.pdf");
    expect(rutaSoporte(base)).toEqual(["Correspondencia", "2026", "Proyectos"]);
    const radicada = {
      ...base,
      radicado: "E-2027-000001",
      radicado_en: "2027-01-04T15:00:00Z",
    };
    expect(nombreSoporte(radicada)).toBe("E-2027-000001.pdf");
    expect(rutaSoporte(radicada)).toEqual([
      "Correspondencia",
      "2027",
      "Entrada",
    ]);
  });

  it("formatea días calendario sin correrlos por zona horaria", () => {
    expect(fechaDia("2026-12-01")).toBe("1/12/2026");
  });

  it("neutraliza los caracteres de filtro en la búsqueda", () => {
    expect(limpiarBusqueda('a,b).or(id.eq."1"%*')).toBe("a b .or id.eq. 1");
  });
});

import { describe, expect, it } from "vitest";
import {
  fechaDia,
  limpiarBusqueda,
  llevaEstampado,
  nombreSoporte,
  radicadoExacto,
  rutaSoporte,
  situacionPlazo,
  tieneEtiqueta,
  diaValido,
  estadoEntrega,
  rutaPlanilla,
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

  it("reconoce un radicado exacto, también leído con teclado inglés", () => {
    expect(radicadoExacto(" e-2026-000001 ")).toBe("E-2026-000001");
    expect(radicadoExacto("S'2026'000012")).toBe("S-2026-000012");
    expect(radicadoExacto("E-2026")).toBeNull();
    expect(radicadoExacto("Respuesta a E-2026-000001")).toBeNull();
  });

  it("solo da etiqueta a las entradas vigentes", () => {
    const c = { radicado: "E-2026-000001", estado: "radicada" as const };
    expect(tieneEtiqueta({ ...c, sentido: "entrada" })).toBe(true);
    expect(tieneEtiqueta({ ...c, sentido: "salida" })).toBe(false);
    expect(tieneEtiqueta({ ...c, sentido: "interna" })).toBe(false);
    expect(tieneEtiqueta({ ...c, sentido: "entrada", estado: "anulada" })).toBe(
      false,
    );
  });

  it("estampa solo salidas y respuestas radicadas y vigentes", () => {
    const c = {
      es_proyecto: true,
      radicado: "S-2026-000001",
      estado: "enviada" as const,
    };
    expect(llevaEstampado(c)).toBe(true);
    expect(llevaEstampado({ ...c, radicado: null })).toBe(false);
    expect(llevaEstampado({ ...c, es_proyecto: false })).toBe(false);
    expect(llevaEstampado({ ...c, estado: "anulada" })).toBe(false);
  });

  it("neutraliza los caracteres de filtro en la búsqueda", () => {
    expect(limpiarBusqueda('a,b).or(id.eq."1"%*')).toBe("a b .or id.eq. 1");
  });
});

describe("entregas y filtros", () => {
  it("resume el estado de la entrega", () => {
    const c = {
      requiere_recibido: true,
      planilla_id: null,
      entregado_en: null,
      radicado: "I-2026-000001",
      estado: "radicada" as const,
      es_proyecto: false,
    };
    const salida = { ...c, es_proyecto: true };
    expect(estadoEntrega({ ...salida, estado: "proyectada" })).toBeNull();
    expect(estadoEntrega({ ...salida, estado: "enviada" })).toBe(
      "Por entregar",
    );
    expect(estadoEntrega({ ...c, estado: "anulada" })).toBeNull();
    expect(estadoEntrega({ ...c, radicado: null })).toBeNull();
    expect(estadoEntrega({ ...c, requiere_recibido: false })).toBeNull();
    expect(estadoEntrega(c)).toBe("Por entregar");
    expect(estadoEntrega({ ...c, planilla_id: "p" })).toBe("En planilla");
    expect(
      estadoEntrega({ ...c, planilla_id: "p", entregado_en: "2026-12-28" }),
    ).toBe("Entregada");
  });

  it("solo acepta días que existen", () => {
    expect(diaValido("2026-12-28")).toBe("2026-12-28");
    expect(diaValido("2026-02-30")).toBe("");
    expect(diaValido("28/12/2026")).toBe("");
    expect(diaValido(undefined)).toBe("");
  });

  it("guarda la planilla en la carpeta de su año", () => {
    expect(rutaPlanilla({ numero: "P-2026-0001" })).toEqual([
      "Correspondencia",
      "2026",
      "Planillas",
    ]);
  });
});

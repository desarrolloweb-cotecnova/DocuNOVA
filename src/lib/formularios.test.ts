import { describe, it, expect } from "vitest";
import {
  archivoPermitido,
  nombreArchivoDrive,
  validarCampos,
  validarRespuestas,
} from "./formularios";
import type { CampoFormulario } from "./tipos";

describe("archivos adjuntos por tipo de documento", () => {
  it("consulta solo acepta PDF (extensión y MIME)", () => {
    expect(archivoPermitido("consulta", "acta.pdf", "application/pdf")).toBe(
      true,
    );
    expect(archivoPermitido("consulta", "acta.PDF", "application/pdf")).toBe(
      true,
    );
    expect(archivoPermitido("consulta", "acta.docx", "application/pdf")).toBe(
      false,
    );
    expect(archivoPermitido("consulta", "falso.pdf", "image/png")).toBe(false);
  });

  it("formato acepta documentos de oficina", () => {
    expect(archivoPermitido("formato", "f.xlsx", "")).toBe(true);
    expect(archivoPermitido("formato", "f.exe", "")).toBe(false);
  });

  it("formulario electrónico no admite archivos", () => {
    expect(
      archivoPermitido("formulario_electronico", "a.pdf", "application/pdf"),
    ).toBe(false);
  });
});

describe("nombre del archivo en Drive", () => {
  it("incluye documento, persona y fecha, y conserva la extensión", () => {
    const fecha = new Date("2026-12-21T15:00:00Z");
    expect(
      nombreArchivoDrive("Acta / reunión", "Ana Pérez", "x.PDF", fecha),
    ).toBe("Acta reunión - Ana Pérez - 2026-12-21.pdf");
  });

  it("usa el día de Colombia, no el de UTC", () => {
    const noche = new Date("2026-12-22T02:00:00Z"); // 9 p. m. del 21 en Bogotá
    expect(nombreArchivoDrive("Acta", "Ana", "x.pdf", noche)).toBe(
      "Acta - Ana - 2026-12-21.pdf",
    );
  });
});

describe("definición del formulario", () => {
  it("normaliza campos válidos", () => {
    const r = validarCampos([
      { etiqueta: " Nombre ", tipo: "texto", obligatorio: true },
      {
        id: "area",
        etiqueta: "Área",
        tipo: "seleccion",
        opciones: ["A", " ", "B"],
      },
    ]);
    expect(r).toEqual({
      ok: true,
      valor: [
        { id: "campo_1", etiqueta: "Nombre", tipo: "texto", obligatorio: true },
        {
          id: "area",
          etiqueta: "Área",
          tipo: "seleccion",
          obligatorio: false,
          opciones: ["A", "B"],
        },
      ],
    });
  });

  it("rechaza etiquetas vacías, tipos inválidos, ids repetidos y selección sin opciones", () => {
    expect(validarCampos([{ etiqueta: "", tipo: "texto" }]).ok).toBe(false);
    expect(validarCampos([{ etiqueta: "X", tipo: "archivo" }]).ok).toBe(false);
    expect(
      validarCampos([
        { id: "a", etiqueta: "X", tipo: "texto" },
        { id: "a", etiqueta: "Y", tipo: "texto" },
      ]).ok,
    ).toBe(false);
    expect(validarCampos([{ etiqueta: "X", tipo: "seleccion" }]).ok).toBe(
      false,
    );
    expect(validarCampos({}).ok).toBe(false);
  });
});

describe("respuestas del formulario", () => {
  const campos: CampoFormulario[] = [
    { id: "nombre", etiqueta: "Nombre", tipo: "texto", obligatorio: true },
    { id: "edad", etiqueta: "Edad", tipo: "numero", obligatorio: false },
    { id: "fecha", etiqueta: "Fecha", tipo: "fecha", obligatorio: false },
    {
      id: "area",
      etiqueta: "Área",
      tipo: "seleccion",
      obligatorio: false,
      opciones: ["A", "B"],
    },
    { id: "acepta", etiqueta: "Acepta", tipo: "casilla", obligatorio: true },
  ];

  it("convierte tipos y deja vacíos opcionales en null", () => {
    expect(
      validarRespuestas(campos, { nombre: "Ana", edad: "30", acepta: "on" }),
    ).toEqual({
      ok: true,
      valor: { nombre: "Ana", edad: 30, fecha: null, area: null, acepta: true },
    });
  });

  it("rechaza obligatorios vacíos y valores inválidos", () => {
    expect(validarRespuestas(campos, { acepta: "on" }).ok).toBe(false);
    expect(validarRespuestas(campos, { nombre: "Ana" }).ok).toBe(false);
    expect(
      validarRespuestas(campos, { nombre: "Ana", acepta: "on", edad: "x" }).ok,
    ).toBe(false);
    expect(
      validarRespuestas(campos, { nombre: "Ana", acepta: "on", fecha: "21/12" })
        .ok,
    ).toBe(false);
    expect(
      validarRespuestas(campos, { nombre: "Ana", acepta: "on", area: "C" }).ok,
    ).toBe(false);
  });
});

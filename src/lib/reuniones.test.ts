import { describe, expect, it } from "vitest";
import {
  actaInicial,
  debeAprobar,
  docDeTexto,
  esEnlaceDrive,
  faltaEnActa,
  fechasSerie,
  hora12,
  horaCorta,
  instante,
  limpiarDoc,
  normalizarActa,
  numeroActa,
} from "./reuniones";

describe("fechas", () => {
  it("convierte entre hora de Colombia e instante", () => {
    expect(new Date(instante("2027-01-15", "19:30")).toISOString()).toBe(
      "2027-01-16T00:30:00.000Z",
    );
    expect(horaCorta("2027-01-16T00:30:00+00:00")).toBe("19:30");
  });
  it("escribe la hora en formato de 12 horas", () => {
    expect(hora12("16:45")).toBe("4:45 p. m.");
    expect(hora12("00:05")).toBe("12:05 a. m.");
    expect(hora12("12:00")).toBe("12:00 p. m.");
  });
  it("repite cada semana y cada dos semanas hasta la fecha final", () => {
    expect(fechasSerie("2027-01-28", "semanal", "2027-02-11")).toEqual([
      "2027-01-28",
      "2027-02-04",
      "2027-02-11",
    ]);
    expect(fechasSerie("2027-01-28", "quincenal", "2027-02-20")).toHaveLength(
      2,
    );
  });
  it("mensual conserva el tercer jueves", () => {
    expect(fechasSerie("2027-01-21", "mensual", "2027-04-30")).toEqual([
      "2027-01-21",
      "2027-02-18",
      "2027-03-18",
      "2027-04-15",
    ]);
  });
  it("el quinto viernes pasa a ser el último del mes", () => {
    expect(fechasSerie("2027-01-29", "mensual", "2027-03-31")).toEqual([
      "2027-01-29",
      "2027-02-26",
      "2027-03-26",
    ]);
  });
  it("no pasa de 24 fechas ni falla sin datos", () => {
    expect(fechasSerie("2027-01-04", "semanal", "2030-01-01")).toHaveLength(24);
    expect(fechasSerie("", "semanal", "2030-01-01")).toEqual([]);
  });
});

describe("reglas del acta", () => {
  it("numera como el formato institucional", () => {
    expect(numeroActa({ anio: 2026, consecutivo: 12 })).toBe("012 de 2026");
    expect(numeroActa({ anio: null, consecutivo: null })).toBeNull();
  });
  it("aprueban los convocados que asistieron o dejaron excusa", () => {
    const p = (
      clase: "convocado" | "invitado",
      asistio: boolean,
      respuesta: "pendiente" | "excusa",
    ) => debeAprobar({ clase, asistio, respuesta });
    expect(p("convocado", true, "pendiente")).toBe(true);
    expect(p("convocado", false, "excusa")).toBe(true);
    expect(p("convocado", false, "pendiente")).toBe(false);
    expect(p("invitado", true, "pendiente")).toBe(false);
  });
  it("solo acepta anexos de Google Drive", () => {
    expect(esEnlaceDrive("https://drive.google.com/file/d/1/view")).toBe(true);
    expect(esEnlaceDrive("https://docs.google.com/document/d/1")).toBe(true);
    expect(esEnlaceDrive("https://www.dropbox.com/s/1")).toBe(false);
    expect(esEnlaceDrive("https://drive.google.com.malo.co/x")).toBe(false);
    expect(esEnlaceDrive("http://drive.google.com/x")).toBe(false);
  });
  it("afirma el quorum solo si asistió más de la mitad", () => {
    const r = {
      inicio: "2027-01-15T21:00:00Z",
      fin: "2027-01-15T21:45:00Z",
    };
    const persona = (asistio: boolean) => ({
      clase: "convocado" as const,
      asistio,
    });
    const con = actaInicial(r, ["Informe"], [persona(true)]);
    expect(con.hora_inicio).toBe("16:00");
    expect(JSON.stringify(con.llamado)).toContain("existe quorum");
    const sin = actaInicial(r, ["Informe"], [persona(true), persona(false)]);
    expect(JSON.stringify(sin.llamado)).toContain("asisten 1 de 2");
  });
  it("dice qué falta antes de enviar", () => {
    const a = normalizarActa({
      hora_inicio: "16:00",
      hora_fin: "16:45",
      puntos: [{ titulo: "Informe", contenido: docDeTexto() }],
    });
    expect(faltaEnActa(a)).toContain("punto a");
    a.puntos[0].contenido = docDeTexto("Se presentó.");
    expect(faltaEnActa(a)).toBeNull();
    expect(faltaEnActa({ ...a, hora_fin: "" })).toContain("hora");
  });
});

describe("limpieza del contenido", () => {
  const imagen =
    "/reuniones/imagen/00000000-0000-4000-8000-000000000001/00000000-0000-4000-8000-000000000002.png";
  it("descarta nodos, enlaces e imágenes ajenos", () => {
    const doc = limpiarDoc({
      type: "doc",
      content: [
        { type: "script", content: [{ type: "text", text: "x" }] },
        { type: "image", attrs: { src: "https://malo.com/x.png" } },
        { type: "image", attrs: { src: imagen, onerror: "x" } },
        {
          type: "paragraph",
          content: [
            {
              type: "text",
              text: "hola",
              marks: [
                { type: "link", attrs: { href: "javascript:alert(1)" } },
                { type: "bold" },
              ],
            },
          ],
        },
      ],
    });
    expect(doc.content).toEqual([
      { type: "image", attrs: { src: imagen, alt: "" } },
      {
        type: "paragraph",
        content: [{ type: "text", text: "hola", marks: [{ type: "bold" }] }],
      },
    ]);
  });
  it("devuelve objetos planos, que React sí puede enviar al servidor", () => {
    const attrs = Object.assign(Object.create(null), { src: imagen });
    const limpio = limpiarDoc({ content: [{ type: "image", attrs }] });
    expect(Object.getPrototypeOf(limpio.content![0].attrs)).toBe(
      Object.prototype,
    );
  });
  it("conserva las tablas y resiste datos mal formados", () => {
    const tabla = {
      type: "table",
      content: [
        {
          type: "tableRow",
          content: [
            {
              type: "tableCell",
              attrs: { colspan: 2, rowspan: 1 },
              content: [{ type: "paragraph" }],
            },
          ],
        },
      ],
    };
    expect(limpiarDoc({ type: "doc", content: [tabla] }).content).toEqual([
      tabla,
    ]);
    expect(normalizarActa(null).puntos).toEqual([]);
    expect(limpiarDoc("x").content).toHaveLength(1);
  });
});

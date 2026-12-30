import { describe, it, expect, vi } from "vitest";

const { obtenerArchivo, asegurarRutaCarpetas } = vi.hoisted(() => ({
  obtenerArchivo: vi.fn(),
  asegurarRutaCarpetas: vi.fn(async () => "nueva"),
}));
vi.mock("server-only", () => ({}));
vi.mock("@/lib/drive", () => ({
  obtenerArchivo,
  asegurarRutaCarpetas,
  asegurarCarpeta: vi.fn(),
}));

import { carpetaDelDocumento, type DocumentoCarga } from "./documentos-drive";

const eq = vi.fn(async () => ({ error: null }));
const update = vi.fn(() => ({ eq }));
const supabase = { from: () => ({ update }) } as unknown as Parameters<
  typeof carpetaDelDocumento
>[0];
const doc = {
  id: "d",
  nombre: "Acta",
  drive_carpeta_id: "guardada",
  oficinas: { nombre: "Secretaría", unidades: { nombre: "Gestión" } },
} as DocumentoCarga;

describe("carpetaDelDocumento", () => {
  it("usa la carpeta guardada si sigue disponible", async () => {
    obtenerArchivo.mockResolvedValue({ id: "guardada", enPapelera: false });
    expect(await carpetaDelDocumento(supabase, doc)).toBe("guardada");
    expect(asegurarRutaCarpetas).not.toHaveBeenCalled();
  });

  it("crea y guarda otra si la guardada está en la papelera o no existe", async () => {
    for (const estado of [{ id: "guardada", enPapelera: true }, null]) {
      obtenerArchivo.mockResolvedValue(estado);
      expect(await carpetaDelDocumento(supabase, doc)).toBe("nueva");
      expect(asegurarRutaCarpetas).toHaveBeenLastCalledWith([
        "Documentos",
        "Gestión",
        "Secretaría",
        "Acta",
      ]);
      expect(update).toHaveBeenLastCalledWith({ drive_carpeta_id: "nueva" });
    }
  });
});

import { beforeEach, describe, expect, it, vi } from "vitest";

const estado = vi.hoisted(() => ({ registros: 0, update: vi.fn() }));

vi.mock("next/cache", () => ({ revalidatePath: vi.fn() }));
vi.mock("next/headers", () => ({ headers: vi.fn() }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminClient: () => cliente }));
vi.mock("@/lib/auth/roles-server", () => ({
  requireCapacidad: async () => cliente,
}));

const cliente = {
  from: (tabla: string) => ({
    select: () => ({
      eq: () =>
        tabla === "registros"
          ? Promise.resolve({ count: estado.registros, error: null })
          : { maybeSingle: async () => ({ data: { tipo: "consulta" } }) },
    }),
    update: (valores: unknown) => {
      estado.update(valores);
      return { eq: async () => ({ error: null }) };
    },
  }),
};

import { editarDocumento } from "./actions";

const editar = (tipo: string) => {
  const datos = new FormData();
  datos.set("id", "d");
  datos.set("nombre", "Informe");
  datos.set("tipo", tipo);
  return editarDocumento({ ok: false, mensaje: "" }, datos);
};

describe("editarDocumento", () => {
  beforeEach(() => {
    estado.registros = 0;
    estado.update.mockClear();
  });

  it("no cambia el tipo si ya hay registros", async () => {
    estado.registros = 2;
    expect((await editar("formato")).ok).toBe(false);
    expect(estado.update).not.toHaveBeenCalled();
  });

  it("con registros sí permite cambiar el nombre", async () => {
    estado.registros = 2;
    expect((await editar("consulta")).ok).toBe(true);
    expect(estado.update).toHaveBeenCalledWith({
      nombre: "Informe",
      tipo: "consulta",
    });
  });

  it("sin registros cambia el tipo", async () => {
    expect((await editar("formato")).ok).toBe(true);
  });

  it("exige campos al pasar a formulario electrónico", async () => {
    expect((await editar("formulario_electronico")).ok).toBe(false);
  });
});

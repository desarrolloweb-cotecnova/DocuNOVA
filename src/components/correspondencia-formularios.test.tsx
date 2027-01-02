import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CamposReparto, FormAccion } from "./correspondencia-formularios";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, refresh: vi.fn() }),
  unstable_rethrow: vi.fn(),
}));
const acciones = vi.hoisted(() => ({
  prepararPlanilla: vi.fn(),
  registrarPlanilla: vi.fn(),
}));
vi.mock("@/app/(app)/correspondencia/actions", () => acciones);
vi.mock("@/app/(app)/registros/actions", () => ({}));

beforeEach(() => vi.clearAllMocks());

describe("CamposReparto", () => {
  it("propone al responsable principal de la oficina elegida", async () => {
    render(
      <CamposReparto
        oficinas={[
          { id: "o1", nombre: "Archivo" },
          { id: "o2", nombre: "Rectoría" },
        ]}
        usuarios={[
          { id: "u1", nombre: "Ana" },
          { id: "u2", nombre: "Luis" },
        ]}
        // El primero de o1 ya no es un usuario activo: se propone el siguiente.
        responsables={{ o1: ["inactivo", "u2"] }}
      />,
    );
    await userEvent.selectOptions(screen.getByLabelText("Oficina"), "o1");
    expect(screen.getByLabelText("Responsable")).toHaveValue("u2");
    await userEvent.selectOptions(screen.getByLabelText("Oficina"), "o2");
    expect(screen.getByLabelText("Responsable")).toHaveValue("");
  });
});

describe("FormAccion", () => {
  it("un segundo clic mientras se abre no radica otra vez", async () => {
    const accion = vi
      .fn()
      .mockResolvedValue({ ok: true, mensaje: "", id: "c1" });
    render(<FormAccion accion={accion} boton="Radicar" abrir />);
    await userEvent.click(screen.getByRole("button", { name: "Radicar" }));
    expect(push).toHaveBeenCalledWith("/correspondencia/c1");
    const boton = screen.getByRole("button");
    expect(boton).toBeDisabled();
    await userEvent.click(boton);
    expect(accion).toHaveBeenCalledTimes(1);
  });

  it("si se corta la conexión pide revisar antes de repetir", async () => {
    const accion = vi.fn().mockRejectedValue(new Error("Failed to fetch"));
    render(<FormAccion accion={accion} boton="Radicar" abrir />);
    await userEvent.click(screen.getByRole("button", { name: "Radicar" }));
    expect(await screen.findByText(/se perdió la conexión/i)).toBeVisible();
    expect(push).not.toHaveBeenCalled();
  });
});

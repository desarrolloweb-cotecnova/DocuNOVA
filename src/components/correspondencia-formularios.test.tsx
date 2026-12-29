import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  CamposReparto,
  FormAccion,
  FormRadicar,
} from "./correspondencia-formularios";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, refresh: vi.fn() }),
  unstable_rethrow: vi.fn(),
}));
const acciones = vi.hoisted(() => ({
  radicar: vi.fn(),
  prepararSoporte: vi.fn(),
  registrarSoporte: vi.fn(),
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

describe("FormRadicar", () => {
  it("radica sin soporte y abre la comunicación", async () => {
    acciones.radicar.mockResolvedValue({ ok: true, mensaje: "ok", id: "c1" });
    render(<FormRadicar>{null}</FormRadicar>);
    await userEvent.click(screen.getByRole("button", { name: "Radicar" }));
    expect(push).toHaveBeenCalledWith("/correspondencia/c1");
    expect(acciones.prepararSoporte).not.toHaveBeenCalled();
  });

  it("un segundo clic mientras se abre no radica otra vez", async () => {
    acciones.radicar.mockResolvedValue({ ok: true, mensaje: "ok", id: "c1" });
    render(<FormRadicar>{null}</FormRadicar>);
    await userEvent.click(screen.getByRole("button", { name: "Radicar" }));
    expect(push).toHaveBeenCalled();
    const boton = screen.getByRole("button");
    expect(boton).toBeDisabled();
    await userEvent.click(boton);
    expect(acciones.radicar).toHaveBeenCalledTimes(1);
  });

  it("si el soporte falla conserva el radicado y no deja radicar dos veces", async () => {
    acciones.radicar.mockResolvedValue({
      ok: true,
      mensaje: "Radicada con el número E-2026-000001.",
      id: "c1",
    });
    acciones.prepararSoporte.mockResolvedValue({
      ok: false,
      mensaje: "Drive no responde.",
    });
    render(<FormRadicar>{null}</FormRadicar>);
    await userEvent.upload(
      screen.getByLabelText(/soporte digital/i),
      new File(["x"], "carta.pdf", { type: "application/pdf" }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Radicar" }));
    expect(await screen.findByText(/E-2026-000001/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Radicar" })).toBeNull();
    expect(
      screen.getByRole("link", { name: /abrir la comunicación/i }),
    ).toHaveAttribute("href", "/correspondencia/c1");
  });
});

describe("FormAccion", () => {
  it("si se corta la conexión pide revisar antes de repetir", async () => {
    const accion = vi.fn().mockRejectedValue(new Error("Failed to fetch"));
    render(<FormAccion accion={accion} boton="Radicar" abrir />);
    await userEvent.click(screen.getByRole("button", { name: "Radicar" }));
    expect(await screen.findByText(/se perdió la conexión/i)).toBeVisible();
    expect(push).not.toHaveBeenCalled();
  });
});

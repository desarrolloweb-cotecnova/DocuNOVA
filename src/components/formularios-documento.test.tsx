import { describe, it, expect, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { CampoFormulario } from "@/lib/tipos";

const { enviarFormulario, guardarCamposFormulario } = vi.hoisted(() => ({
  enviarFormulario: vi.fn(),
  guardarCamposFormulario: vi.fn(),
}));
vi.mock("@/app/(app)/registros/actions", () => ({ enviarFormulario }));
vi.mock("@/app/(app)/documentos/actions", () => ({ guardarCamposFormulario }));

import { FormularioElectronico } from "./formulario-electronico";
import { DisenadorFormulario } from "./disenador-formulario";

const campos: CampoFormulario[] = [
  { id: "a", etiqueta: "Nombre", tipo: "texto", obligatorio: false },
];

describe("formulario electrónico", () => {
  it("conserva lo escrito si el envío falla y se vacía si funciona", async () => {
    enviarFormulario
      .mockResolvedValueOnce({ ok: false, mensaje: "Sin conexión" })
      .mockResolvedValueOnce({ ok: true, mensaje: "Enviado" });
    render(<FormularioElectronico documentoId="d" campos={campos} />);
    const input = screen.getByLabelText("Nombre");
    await userEvent.type(input, "Ana");

    await userEvent.click(screen.getByRole("button"));
    await screen.findByText("Sin conexión");
    expect(input).toHaveValue("Ana");

    await userEvent.click(screen.getByRole("button"));
    await screen.findByText("Enviado");
    await waitFor(() => expect(input).toHaveValue(""));
  });
});

describe("diseñador de formularios", () => {
  it("sigue mostrando el tipo y la casilla elegidos tras guardar", async () => {
    guardarCamposFormulario.mockResolvedValue({
      ok: true,
      mensaje: "Guardado",
    });
    render(<DisenadorFormulario documentoId="d" campos={campos} />);
    const tipo = screen.getByLabelText("Tipo de campo");
    const obligatorio = screen.getByLabelText("Obligatorio");
    await userEvent.selectOptions(tipo, "fecha");
    await userEvent.click(obligatorio);
    await userEvent.click(
      screen.getByRole("button", { name: "Guardar formulario" }),
    );
    await screen.findByText("Guardado");
    expect(tipo).toHaveValue("fecha");
    expect(obligatorio).toBeChecked();
  });
});

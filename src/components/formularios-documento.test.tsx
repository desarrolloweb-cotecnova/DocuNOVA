import { describe, it, expect, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { CampoFormulario } from "@/lib/tipos";

const { enviarFormulario } = vi.hoisted(() => ({
  enviarFormulario: vi.fn(),
}));
vi.mock("@/app/(app)/registros/actions", () => ({ enviarFormulario }));

import { FormularioElectronico } from "./formulario-electronico";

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

import { beforeAll, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const { crearDocumento, editarDocumento } = vi.hoisted(() => ({
  crearDocumento: vi.fn(),
  editarDocumento: vi.fn(),
}));
vi.mock("@/app/(app)/documentos/actions", () => ({
  crearDocumento,
  editarDocumento,
}));

import { BotonCrearDocumento, BotonEditarDocumento } from "./modal-documento";

beforeAll(() => {
  // jsdom no implementa showModal.
  HTMLDialogElement.prototype.showModal = function () {
    this.open = true;
  };
});

describe("ventana de documento", () => {
  it("crea un formulario electrónico con sus campos y se cierra", async () => {
    crearDocumento
      .mockResolvedValueOnce({ ok: false, mensaje: "Sin conexión" })
      .mockResolvedValueOnce({
        ok: true,
        mensaje: "Documento creado.",
        id: "n",
      });
    const irA = vi.fn();
    render(
      <>
        <div
          id="documento-n"
          ref={(fila) => {
            if (fila)
              Object.assign(fila, { scrollIntoView: irA, animate() {} });
          }}
        />
        <BotonCrearDocumento
          oficinaId="o"
          serieId="s"
          serieNombre="1 · Actas"
        />
      </>,
    );
    await userEvent.click(screen.getByText("Agregar documento"));
    expect(screen.getAllByRole("radio")).toHaveLength(3);
    expect(screen.queryByText("Agregar campo")).not.toBeInTheDocument();

    await userEvent.type(screen.getByLabelText("Nombre"), "Encuesta");
    await userEvent.click(
      screen.getByRole("radio", { name: /Formulario electrónico/ }),
    );
    await userEvent.click(screen.getByText("Agregar campo"));
    // Enter agrega el siguiente campo y deja solo ese abierto.
    await userEvent.type(
      screen.getByLabelText("Etiqueta del campo"),
      "Edad{Enter}",
    );
    expect(screen.getAllByLabelText("Etiqueta del campo")).toHaveLength(1);
    expect(screen.getByText("1. Edad")).toBeInTheDocument();
    expect(crearDocumento).not.toHaveBeenCalled();
    await userEvent.type(screen.getByLabelText("Etiqueta del campo"), "Sede");
    await userEvent.click(
      screen.getByRole("button", { name: "Crear documento" }),
    );
    await screen.findByText("Sin conexión");
    expect(screen.getByLabelText("Nombre")).toHaveValue("Encuesta");

    await userEvent.click(
      screen.getByRole("button", { name: "Crear documento" }),
    );
    await waitFor(() =>
      expect(screen.queryByRole("dialog")).not.toBeInTheDocument(),
    );
    await waitFor(() => expect(irA).toHaveBeenCalledOnce());
    const datos = crearDocumento.mock.calls[1][1] as FormData;
    expect(datos.get("serie_id")).toBe("s");
    expect(datos.get("tipo")).toBe("formulario_electronico");
    const campos = JSON.parse(String(datos.get("campos")));
    expect(campos.map((c: { etiqueta: string }) => c.etiqueta)).toEqual([
      "Edad",
      "Sede",
    ]);
  });

  it("al editar con registros bloquea el tipo pero lo envía", async () => {
    editarDocumento.mockResolvedValue({ ok: true, mensaje: "Actualizado" });
    render(
      <BotonEditarDocumento
        tieneRegistros
        documento={{
          id: "d",
          nombre: "Anticipo",
          tipo: "formulario_electronico",
          campos_formulario: [
            { id: "a", etiqueta: "Valor", tipo: "numero", obligatorio: true },
          ],
        }}
      />,
    );
    await userEvent.click(screen.getByLabelText("Editar Anticipo"));
    screen.getAllByRole("radio").forEach((r) => expect(r).toBeDisabled());
    expect(screen.queryByLabelText("Etiqueta del campo")).toBeNull();
    await userEvent.click(screen.getByText("1. Valor"));
    expect(screen.getByLabelText("Etiqueta del campo")).toHaveValue("Valor");
    await userEvent.click(
      screen.getByRole("button", { name: "Guardar cambios" }),
    );
    await waitFor(() => expect(editarDocumento).toHaveBeenCalled());
    const datos = editarDocumento.mock.calls[0][1] as FormData;
    expect(datos.get("id")).toBe("d");
    expect(datos.get("tipo")).toBe("formulario_electronico");
  });
});

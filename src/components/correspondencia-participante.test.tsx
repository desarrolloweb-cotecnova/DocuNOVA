import { expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { CamposParticipante } from "./correspondencia-participante";

const acciones = vi.hoisted(() => ({ buscarParticipantes: vi.fn() }));
vi.mock("@/app/(app)/correspondencia/actions", () => acciones);

it("completa los datos al elegir una sugerencia sin borrar lo que falta", async () => {
  acciones.buscarParticipantes.mockResolvedValue([
    {
      nombre: "Ana Ruiz",
      tipo: "estudiante",
      documento: "123",
      contacto: null,
    },
  ]);
  render(
    <CamposParticipante
      rol="remitente"
      etiquetaContacto="Contacto"
      inicial={{ contacto: "ana@x.co" }}
    />,
  );
  await userEvent.type(screen.getByLabelText("Nombre"), "ana");
  await userEvent.click(
    await screen.findByRole("button", { name: /Ana Ruiz/ }),
  );
  expect(screen.getByLabelText("Nombre")).toHaveValue("Ana Ruiz");
  expect(screen.getByLabelText("Tipo de participante")).toHaveValue(
    "estudiante",
  );
  expect(screen.getByLabelText(/Documento/)).toHaveValue("123");
  expect(screen.getByLabelText("Contacto")).toHaveValue("ana@x.co");
  expect(screen.queryByRole("list")).toBeNull();
  expect(acciones.buscarParticipantes).toHaveBeenCalledTimes(1);
});

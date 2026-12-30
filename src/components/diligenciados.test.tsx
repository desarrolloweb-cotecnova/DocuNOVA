import { describe, it, expect, vi } from "vitest";
import { render, screen } from "@testing-library/react";

vi.mock("@/components/aprobacion-controles", () => ({
  DecidirAprobacion: () => null,
  EnviarAprobacion: () => null,
}));

import { Diligenciados } from "./diligenciados";

describe("diligenciados", () => {
  it("muestra cada respuesta con la pregunta que se respondió", () => {
    const registro = (id: string, etiqueta: string, respuesta: string) => ({
      id,
      usuario_id: "u",
      estado: "borrador" as const,
      creado_en: "2026-12-29T15:00:00Z",
      cargado_por_nombre: "Ana",
      drive_enlace: null,
      archivo_nombre: null,
      datos_formulario: { campo_1: respuesta },
      formulario_campos: [
        { id: "campo_1", etiqueta, tipo: "texto" as const, obligatorio: false },
      ],
    });
    render(
      <Diligenciados
        registros={[
          registro("1", "Ciudad", "Cartago"),
          registro("2", "Cargo", "Docente"),
        ]}
        flujos={new Map()}
        usuarios={[]}
        miId={null}
        esAdmin={false}
      />,
    );
    expect(screen.getByText("Ciudad").nextSibling).toHaveTextContent("Cartago");
    expect(screen.getByText("Cargo").nextSibling).toHaveTextContent("Docente");
  });
});

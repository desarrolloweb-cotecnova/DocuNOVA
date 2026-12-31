"use client";

import { useState } from "react";
import { ArrowUp, ChevronDown, Plus, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  TIPOS_CAMPO,
  TIPO_CAMPO_LABELS,
  type CampoFormulario,
  type TipoCampo,
} from "@/lib/tipos";

export type Fila = CampoFormulario & { opcionesTexto: string };

const SELECT = "h-9 rounded-md border border-input bg-background px-2 text-sm";

function nuevoId(filas: Fila[]): string {
  let n = filas.length + 1;
  while (filas.some((f) => f.id === `campo_${n}`)) n++;
  return `campo_${n}`;
}

export function aFilas(campos: CampoFormulario[]): Fila[] {
  return campos.map((c) => ({
    ...c,
    opcionesTexto: (c.opciones ?? []).join("\n"),
  }));
}

export function aDefinicion(filas: Fila[]): CampoFormulario[] {
  return filas.map(({ opcionesTexto, ...c }) => ({
    ...c,
    ...(c.tipo === "seleccion"
      ? {
          opciones: opcionesTexto
            .split("\n")
            .map((o) => o.trim())
            .filter(Boolean),
        }
      : { opciones: undefined }),
  }));
}

/**
 * Campos en una lista compacta: una línea por campo y solo uno abierto a la vez.
 * Enter en la etiqueta agrega el siguiente.
 */
export function EditorCampos({
  filas,
  setFilas,
}: {
  filas: Fila[];
  setFilas: React.Dispatch<React.SetStateAction<Fila[]>>;
}) {
  const [abierto, setAbierto] = useState<string | null>(null);
  const cambiar = (i: number, cambio: Partial<Fila>) =>
    setFilas((fs) => fs.map((f, j) => (j === i ? { ...f, ...cambio } : f)));
  const faltaEtiqueta = filas.some((f) => !f.etiqueta.trim());

  function agregar() {
    if (faltaEtiqueta) return;
    const id = nuevoId(filas);
    setFilas([
      ...filas,
      {
        id,
        etiqueta: "",
        tipo: "texto",
        obligatorio: false,
        opcionesTexto: "",
      },
    ]);
    setAbierto(id);
  }

  return (
    <div className="flex flex-col gap-2">
      {filas.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          El formulario no tiene campos. Agrega el primero.
        </p>
      ) : (
        <ol className="divide-y rounded-md border bg-background">
          {filas.map((f, i) => (
            <li key={f.id}>
              <div className="flex items-center gap-1 px-2 py-1">
                <button
                  type="button"
                  aria-expanded={abierto === f.id}
                  onClick={() => setAbierto(abierto === f.id ? null : f.id)}
                  className="flex min-w-0 flex-1 cursor-pointer items-center gap-2 py-1 text-left text-sm"
                >
                  <ChevronDown
                    className={`size-4 shrink-0 text-muted-foreground transition-transform ${
                      abierto === f.id ? "" : "-rotate-90"
                    }`}
                  />
                  <span className="flex min-w-0 flex-1 flex-col sm:flex-row sm:items-center sm:gap-2">
                    <span
                      className={`truncate ${
                        f.etiqueta.trim() ? "font-medium" : "text-destructive"
                      }`}
                    >
                      {i + 1}. {f.etiqueta.trim() || "Sin etiqueta"}
                    </span>
                    <span className="shrink-0 text-xs text-muted-foreground sm:ml-auto">
                      {TIPO_CAMPO_LABELS[f.tipo]}
                      {f.obligatorio && " · Obligatorio"}
                    </span>
                  </span>
                </button>
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  aria-label="Subir campo"
                  disabled={i === 0}
                  onClick={() =>
                    setFilas((fs) => {
                      const c = [...fs];
                      [c[i - 1], c[i]] = [c[i], c[i - 1]];
                      return c;
                    })
                  }
                >
                  <ArrowUp className="size-4" />
                </Button>
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  aria-label="Quitar campo"
                  onClick={() => setFilas((fs) => fs.filter((_, j) => j !== i))}
                >
                  <Trash2 className="size-4" />
                </Button>
              </div>

              {abierto === f.id && (
                <div className="grid gap-2 px-3 pb-3 sm:grid-cols-[minmax(0,1fr)_11rem_auto] sm:items-center">
                  <Input
                    aria-label="Etiqueta del campo"
                    placeholder="Etiqueta (p. ej. Nombre del solicitante)"
                    value={f.etiqueta}
                    onChange={(e) => cambiar(i, { etiqueta: e.target.value })}
                    onKeyDown={(e) => {
                      if (e.key !== "Enter") return;
                      e.preventDefault();
                      agregar();
                    }}
                    required
                    autoFocus
                  />
                  <select
                    aria-label="Tipo de campo"
                    className={SELECT}
                    value={f.tipo}
                    onChange={(e) =>
                      cambiar(i, { tipo: e.target.value as TipoCampo })
                    }
                  >
                    {TIPOS_CAMPO.map((t) => (
                      <option key={t} value={t}>
                        {TIPO_CAMPO_LABELS[t]}
                      </option>
                    ))}
                  </select>
                  <label className="flex items-center gap-1.5 text-sm">
                    <input
                      type="checkbox"
                      checked={f.obligatorio}
                      onChange={(e) =>
                        cambiar(i, { obligatorio: e.target.checked })
                      }
                    />
                    Obligatorio
                  </label>
                  {f.tipo === "seleccion" && (
                    <textarea
                      aria-label="Opciones"
                      placeholder="Una opción por línea"
                      rows={3}
                      className="col-span-full rounded-md border border-input bg-background px-2 py-1.5 text-sm"
                      value={f.opcionesTexto}
                      onChange={(e) =>
                        cambiar(i, { opcionesTexto: e.target.value })
                      }
                    />
                  )}
                </div>
              )}
            </li>
          ))}
        </ol>
      )}

      <div className="flex flex-wrap items-center gap-2">
        <Button
          type="button"
          variant="outline"
          size="sm"
          disabled={faltaEtiqueta}
          onClick={agregar}
        >
          <Plus className="size-4" />
          Agregar campo
        </Button>
        {filas.length > 0 && (
          <span className="text-xs text-muted-foreground">
            {faltaEtiqueta
              ? "Escribe la etiqueta del campo para agregar otro."
              : "También puedes pulsar Enter en la etiqueta."}
          </span>
        )}
      </div>
    </div>
  );
}

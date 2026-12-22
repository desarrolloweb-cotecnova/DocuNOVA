"use client";

import { startTransition, useActionState, useState } from "react";
import { Plus, Trash2, ArrowUp, CheckCircle2, AlertCircle } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  TIPOS_CAMPO,
  TIPO_CAMPO_LABELS,
  type CampoFormulario,
  type TipoCampo,
} from "@/lib/tipos";
import { guardarCamposFormulario } from "@/app/(app)/documentos/actions";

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

/** Filas editables de campos: etiqueta, tipo, obligatorio, orden y opciones. */
export function EditorCampos({
  filas,
  setFilas,
}: {
  filas: Fila[];
  setFilas: React.Dispatch<React.SetStateAction<Fila[]>>;
}) {
  const cambiar = (i: number, cambio: Partial<Fila>) =>
    setFilas((fs) => fs.map((f, j) => (j === i ? { ...f, ...cambio } : f)));

  return (
    <div className="flex flex-col gap-2">
      {filas.length === 0 && (
        <p className="text-sm text-muted-foreground">
          El formulario no tiene campos. Agrega el primero.
        </p>
      )}

      {filas.map((f, i) => (
        <div
          key={f.id}
          className="grid grid-cols-[minmax(0,1fr)_auto] gap-2 rounded-md border bg-background p-3"
        >
          <Input
            aria-label="Etiqueta del campo"
            className="col-span-full"
            placeholder="Etiqueta (p. ej. Nombre del solicitante)"
            value={f.etiqueta}
            onChange={(e) => cambiar(i, { etiqueta: e.target.value })}
            required
          />
          <select
            aria-label="Tipo de campo"
            className={SELECT}
            value={f.tipo}
            onChange={(e) => cambiar(i, { tipo: e.target.value as TipoCampo })}
          >
            {TIPOS_CAMPO.map((t) => (
              <option key={t} value={t}>
                {TIPO_CAMPO_LABELS[t]}
              </option>
            ))}
          </select>
          <div className="flex items-center gap-1">
            <label className="flex items-center gap-1.5 text-sm">
              <input
                type="checkbox"
                checked={f.obligatorio}
                onChange={(e) => cambiar(i, { obligatorio: e.target.checked })}
              />
              Obligatorio
            </label>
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
          {f.tipo === "seleccion" && (
            <textarea
              aria-label="Opciones"
              placeholder="Una opción por línea"
              rows={3}
              className="col-span-full rounded-md border border-input bg-background px-2 py-1.5 text-sm"
              value={f.opcionesTexto}
              onChange={(e) => cambiar(i, { opcionesTexto: e.target.value })}
            />
          )}
        </div>
      ))}

      <div>
        <Button
          type="button"
          variant="outline"
          size="sm"
          onClick={() =>
            setFilas((fs) => [
              ...fs,
              {
                id: nuevoId(fs),
                etiqueta: "",
                tipo: "texto",
                obligatorio: false,
                opcionesTexto: "",
              },
            ])
          }
        >
          <Plus className="size-4" />
          Agregar campo
        </Button>
      </div>
    </div>
  );
}

/** Editor de campos de un formulario electrónico ya creado (solo quien elabora). */
export function DisenadorFormulario({
  documentoId,
  campos,
}: {
  documentoId: string;
  campos: CampoFormulario[];
}) {
  const [filas, setFilas] = useState<Fila[]>(aFilas(campos));
  const [estado, accion, pending] = useActionState(guardarCamposFormulario, {
    ok: false,
    mensaje: "",
  });

  return (
    <form
      // Con `action`, React 19 reinicia el formulario al terminar y los selects y
      // casillas mostrarían valores distintos de los guardados.
      onSubmit={(e) => {
        e.preventDefault();
        const datos = new FormData(e.currentTarget);
        startTransition(() => accion(datos));
      }}
      className="flex flex-col gap-4"
    >
      <input type="hidden" name="id" value={documentoId} />
      <input
        type="hidden"
        name="campos"
        value={JSON.stringify(aDefinicion(filas))}
      />

      <EditorCampos filas={filas} setFilas={setFilas} />

      <div>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Guardando…" : "Guardar formulario"}
        </Button>
      </div>

      {estado.mensaje && (
        <p
          className={`flex items-center gap-1.5 text-sm ${
            estado.ok ? "text-primary" : "text-destructive"
          }`}
        >
          {estado.ok ? (
            <CheckCircle2 className="size-4" />
          ) : (
            <AlertCircle className="size-4" />
          )}
          {estado.mensaje}
        </p>
      )}
    </form>
  );
}

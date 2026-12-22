"use client";

import { useState, useTransition } from "react";
import { CheckCircle2, AlertCircle } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { CampoFormulario } from "@/lib/tipos";
import {
  enviarFormulario,
  type ResultadoRegistro,
} from "@/app/(app)/registros/actions";

const INICIAL: ResultadoRegistro = { ok: false, mensaje: "" };
const CONTROL =
  "rounded-md border border-input bg-background px-2 py-1.5 text-sm";

/** Diligenciamiento en línea de un formulario electrónico. */
export function FormularioElectronico({
  documentoId,
  campos,
}: {
  documentoId: string;
  campos: CampoFormulario[];
}) {
  const [estado, setEstado] = useState(INICIAL);
  const [pending, iniciar] = useTransition();

  // Con `action`, React 19 vacía el formulario aunque el envío falle; aquí solo
  // se limpia cuando el registro quedó guardado.
  function enviar(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const datos = new FormData(form);
    iniciar(async () => {
      const resultado = await enviarFormulario(INICIAL, datos);
      setEstado(resultado);
      if (resultado.ok) form.reset();
    });
  }

  return (
    <form onSubmit={enviar} className="flex flex-col gap-4">
      <input type="hidden" name="documento_id" value={documentoId} />
      {campos.map((c) => {
        const nombre = `campo_${c.id}`;
        const etiqueta = `${c.etiqueta}${c.obligatorio ? " *" : ""}`;
        if (c.tipo === "casilla") {
          return (
            <label key={c.id} className="flex items-center gap-2 text-sm">
              <input type="checkbox" name={nombre} required={c.obligatorio} />
              {etiqueta}
            </label>
          );
        }
        return (
          <div key={c.id} className="flex flex-col gap-1">
            <Label htmlFor={nombre}>{etiqueta}</Label>
            {c.tipo === "area" ? (
              <textarea
                id={nombre}
                name={nombre}
                rows={4}
                required={c.obligatorio}
                className={CONTROL}
              />
            ) : c.tipo === "seleccion" ? (
              <select
                id={nombre}
                name={nombre}
                required={c.obligatorio}
                defaultValue=""
                className={`h-9 ${CONTROL}`}
              >
                <option value="">Selecciona…</option>
                {c.opciones?.map((o) => (
                  <option key={o} value={o}>
                    {o}
                  </option>
                ))}
              </select>
            ) : (
              <Input
                id={nombre}
                name={nombre}
                required={c.obligatorio}
                type={
                  c.tipo === "numero"
                    ? "number"
                    : c.tipo === "fecha"
                      ? "date"
                      : "text"
                }
                step={c.tipo === "numero" ? "any" : undefined}
              />
            )}
          </div>
        );
      })}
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
      <div>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Enviando…" : "Enviar formulario"}
        </Button>
      </div>
    </form>
  );
}

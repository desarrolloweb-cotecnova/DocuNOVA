"use client";

import { useState, useTransition } from "react";
import { CheckCircle2, AlertCircle } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  TIPOS_DOCUMENTO,
  TIPO_DOCUMENTO_LABELS,
  type TipoDocumento,
} from "@/lib/tipos";
import {
  EditorCampos,
  aDefinicion,
  type Fila,
} from "@/components/disenador-formulario";
import { crearDocumento } from "@/app/(app)/documentos/actions";

const AYUDA: Record<TipoDocumento, string> = {
  consulta:
    "El usuario busca el PDF en su equipo y lo adjunta. Se guarda en Drive.",
  formato:
    "Después de crear el documento, sube la plantilla con «Subir plantilla». El usuario la descarga, la diligencia y la sube; queda en Drive.",
  formulario_electronico:
    "Define aquí los campos del formulario. El usuario lo diligencia dentro de DocuNOVA y las respuestas se guardan en la base de datos.",
};

/** Crea un documento asociado a un nodo de la TRD; los campos van según el tipo. */
export function FormNuevoDocumento({
  oficinaId,
  serieId,
}: {
  oficinaId: string;
  serieId: string;
}) {
  const [tipo, setTipo] = useState<TipoDocumento>("consulta");
  const [filas, setFilas] = useState<Fila[]>([]);
  const [estado, setEstado] = useState({ ok: false, mensaje: "" });
  const [pending, iniciar] = useTransition();

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        const form = e.currentTarget;
        const datos = new FormData(form);
        iniciar(async () => {
          const r = await crearDocumento(estado, datos);
          setEstado(r);
          if (r.ok) {
            form.reset();
            setTipo("consulta");
            setFilas([]);
          }
        });
      }}
      className="mt-2 grid grid-cols-1 gap-3 sm:grid-cols-2"
    >
      <input type="hidden" name="oficina_id" value={oficinaId} />
      <input type="hidden" name="serie_id" value={serieId} />
      <input
        type="hidden"
        name="campos"
        value={JSON.stringify(aDefinicion(filas))}
      />
      <div className="flex flex-col gap-1 sm:col-span-2">
        <Label>Nombre</Label>
        <Input name="nombre" required />
      </div>
      <div className="flex flex-col gap-1">
        <Label>Código</Label>
        <Input name="codigo" />
      </div>
      <div className="flex flex-col gap-1">
        <Label>Tipo</Label>
        <select
          name="tipo"
          value={tipo}
          onChange={(e) => setTipo(e.target.value as TipoDocumento)}
          className="h-9 rounded-md border border-input bg-background px-2 text-sm"
        >
          {TIPOS_DOCUMENTO.map((t) => (
            <option key={t} value={t}>
              {TIPO_DOCUMENTO_LABELS[t]}
            </option>
          ))}
        </select>
      </div>

      <p className="rounded-md bg-muted/50 p-2 text-xs text-muted-foreground sm:col-span-2">
        {AYUDA[tipo]}
      </p>

      {tipo === "formulario_electronico" && (
        <div className="flex flex-col gap-2 sm:col-span-2">
          <Label>Campos del formulario</Label>
          <EditorCampos filas={filas} setFilas={setFilas} />
        </div>
      )}

      <div className="flex flex-wrap items-center gap-3 sm:col-span-2">
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Creando…" : "Crear documento"}
        </Button>
        {estado.mensaje && (
          <span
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
          </span>
        )}
      </div>
    </form>
  );
}

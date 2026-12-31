"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { AlertCircle, Pencil, Plus, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useToast } from "@/components/ui/toast";
import {
  TIPOS_DOCUMENTO,
  TIPO_DOCUMENTO_LABELS,
  type Documento,
  type TipoDocumento,
} from "@/lib/tipos";
import {
  EditorCampos,
  aDefinicion,
  aFilas,
  type Fila,
} from "@/components/disenador-formulario";
import {
  crearDocumento,
  editarDocumento,
} from "@/app/(app)/documentos/actions";

const AYUDA: Record<TipoDocumento, string> = {
  consulta:
    "El usuario busca el PDF en su equipo y lo adjunta. Se guarda en Drive.",
  formato:
    "La plantilla se sube desde la tabla con «Subir plantilla». El usuario la descarga, la diligencia y la sube; queda en Drive.",
  formulario_electronico:
    "El usuario lo diligencia dentro de DocuNOVA y las respuestas se guardan en la base de datos.",
};

type DocumentoEditable = Pick<
  Documento,
  "id" | "nombre" | "tipo" | "campos_formulario"
>;

/**
 * Lleva hasta el documento en la tabla y lo resalta. Tras crear, la fila tarda
 * un momento en aparecer: se busca hasta 5 segundos.
 */
function irADocumento(id: string) {
  let intentos = 0;
  const reloj = setInterval(() => {
    const fila = document.getElementById(`documento-${id}`);
    if (fila || ++intentos >= 25) clearInterval(reloj);
    if (!fila) return;
    fila.scrollIntoView({ behavior: "smooth", block: "center" });
    fila.animate(
      [
        { backgroundColor: "color-mix(in oklch, var(--primary) 25%, white)" },
        {
          backgroundColor: "color-mix(in oklch, var(--primary) 25%, white)",
          offset: 0.7,
        },
        { backgroundColor: "transparent" },
      ],
      3500,
    );
  }, 200);
}

/** Botón «Agregar documento» de un tipo documental: abre la ventana de creación. */
export function BotonCrearDocumento({
  oficinaId,
  serieId,
  serieNombre,
}: {
  oficinaId: string;
  serieId: string;
  serieNombre: string;
}) {
  const [abierto, setAbierto] = useState(false);
  return (
    <>
      <button
        type="button"
        onClick={() => setAbierto(true)}
        className="flex w-fit cursor-pointer items-center gap-1.5 text-xs font-medium text-primary hover:underline"
      >
        <Plus className="size-3.5" />
        Agregar documento
      </button>
      {abierto && (
        <ModalDocumento
          titulo="Agregar documento"
          subtitulo={serieNombre}
          ocultos={{ oficina_id: oficinaId, serie_id: serieId }}
          onCerrar={() => setAbierto(false)}
        />
      )}
    </>
  );
}

/** Icono de editar de la tabla: abre la ventana con el tipo y los campos. */
export function BotonEditarDocumento({
  documento,
  tieneRegistros,
}: {
  documento: DocumentoEditable;
  tieneRegistros: boolean;
}) {
  const [abierto, setAbierto] = useState(false);
  return (
    <>
      <button
        type="button"
        aria-label={`Editar ${documento.nombre}`}
        title="Editar documento"
        onClick={() => setAbierto(true)}
        className="cursor-pointer text-muted-foreground hover:text-primary"
      >
        <Pencil className="size-4" />
      </button>
      {abierto && (
        <ModalDocumento
          titulo="Editar documento"
          documento={documento}
          tipoBloqueado={tieneRegistros}
          ocultos={{ id: documento.id }}
          onCerrar={() => setAbierto(false)}
        />
      )}
    </>
  );
}

/** Ventana emergente para crear o editar: nombre, tipo y, si aplica, campos. */
function ModalDocumento({
  titulo,
  subtitulo,
  documento,
  tipoBloqueado = false,
  ocultos,
  onCerrar,
}: {
  titulo: string;
  subtitulo?: string;
  documento?: DocumentoEditable;
  tipoBloqueado?: boolean;
  ocultos: Record<string, string>;
  onCerrar: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const [tipo, setTipo] = useState<TipoDocumento>(
    documento?.tipo ?? "consulta",
  );
  const [filas, setFilas] = useState<Fila[]>(
    aFilas(documento?.campos_formulario ?? []),
  );
  const [error, setError] = useState("");
  const [pending, iniciar] = useTransition();
  const { mostrar } = useToast();

  useEffect(() => {
    ref.current?.showModal();
  }, []);

  return (
    <dialog
      ref={ref}
      aria-label={titulo}
      onClose={onCerrar}
      className="m-auto max-h-[90dvh] w-[min(94vw,44rem)] overflow-hidden rounded-lg border bg-card text-left text-card-foreground shadow-lg backdrop:bg-black/50"
    >
      <form
        onSubmit={(e) => {
          e.preventDefault();
          const datos = new FormData(e.currentTarget);
          iniciar(async () => {
            const previo = { ok: false, mensaje: "" };
            const r = documento
              ? { ...(await editarDocumento(previo, datos)), id: documento.id }
              : await crearDocumento(previo, datos);
            if (!r.ok) {
              setError(r.mensaje);
              return;
            }
            mostrar(r.mensaje);
            onCerrar();
            if (r.id) irADocumento(r.id);
          });
        }}
        className="flex max-h-[90dvh] flex-col"
      >
        <div className="flex items-start justify-between gap-3 border-b px-5 py-3">
          <div>
            <h2 className="font-semibold">{titulo}</h2>
            {subtitulo && (
              <p className="text-sm text-muted-foreground">{subtitulo}</p>
            )}
          </div>
          <button
            type="button"
            aria-label="Cerrar"
            onClick={onCerrar}
            className="cursor-pointer text-muted-foreground hover:text-foreground"
          >
            <X className="size-5" />
          </button>
        </div>

        <div className="flex min-h-0 flex-col gap-4 overflow-y-auto px-5 py-4">
          {Object.entries(ocultos).map(([nombre, valor]) => (
            <input key={nombre} type="hidden" name={nombre} value={valor} />
          ))}
          <input type="hidden" name="tipo" value={tipo} />
          <input
            type="hidden"
            name="campos"
            value={JSON.stringify(aDefinicion(filas))}
          />

          <div className="flex flex-col gap-1">
            <Label htmlFor="documento-nombre">Nombre</Label>
            <Input
              id="documento-nombre"
              name="nombre"
              defaultValue={documento?.nombre}
              required
              autoFocus
            />
          </div>

          <fieldset disabled={tipoBloqueado} className="flex flex-col gap-2">
            <legend className="mb-1 text-sm font-medium">
              Tipo de documento
            </legend>
            <div className="grid gap-2 sm:grid-cols-3">
              {TIPOS_DOCUMENTO.map((t) => (
                <label
                  key={t}
                  className="flex cursor-pointer items-start gap-2 rounded-md border px-3 py-2 text-sm has-checked:border-primary has-checked:bg-primary/5 has-disabled:cursor-not-allowed has-disabled:opacity-60"
                >
                  <input
                    type="radio"
                    name="tipo_opcion"
                    className="mt-1"
                    checked={tipo === t}
                    onChange={() => setTipo(t)}
                  />
                  <span>
                    <span className="font-medium">
                      {TIPO_DOCUMENTO_LABELS[t].split(" (")[0]}
                    </span>
                    <span className="block text-xs text-muted-foreground">
                      {AYUDA[t]}
                    </span>
                  </span>
                </label>
              ))}
            </div>
            {tipoBloqueado && (
              <p className="text-xs text-muted-foreground">
                El tipo no se puede cambiar porque el documento ya tiene
                registros diligenciados.
              </p>
            )}
          </fieldset>

          {tipo === "formulario_electronico" && (
            <div className="flex flex-col gap-2">
              <p className="text-sm font-medium">
                Campos del formulario{filas.length > 0 && ` (${filas.length})`}
              </p>
              <EditorCampos filas={filas} setFilas={setFilas} />
            </div>
          )}
        </div>

        <div className="flex flex-col gap-2 border-t px-5 py-3">
          {error && (
            <p
              role="alert"
              className="flex items-center gap-1.5 text-sm text-destructive"
            >
              <AlertCircle className="size-4 shrink-0" />
              {error}
            </p>
          )}

          <div className="flex justify-end gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={onCerrar}
            >
              Cancelar
            </Button>
            <Button type="submit" size="sm" disabled={pending}>
              {pending
                ? "Guardando…"
                : documento
                  ? "Guardar cambios"
                  : "Crear documento"}
            </Button>
          </div>
        </div>
      </form>
    </dialog>
  );
}

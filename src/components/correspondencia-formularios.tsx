"use client";

import { useState, useTransition } from "react";
import { unstable_rethrow, useRouter } from "next/navigation";
import { AlertCircle, CheckCircle2, Upload } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { subirADrive } from "@/components/carga-registro";
import {
  prepararPlanilla,
  registrarPlanilla,
  type ResultadoCorrespondencia,
} from "@/app/(app)/correspondencia/actions";

const INICIAL: ResultadoCorrespondencia = { ok: false, mensaje: "" };
const SELECT =
  "h-9 w-full rounded-md border border-input bg-background px-2 text-sm";

function Mensaje({ estado }: { estado: ResultadoCorrespondencia }) {
  if (!estado.mensaje) return null;
  const Icono = estado.ok ? CheckCircle2 : AlertCircle;
  return (
    <p
      role="status"
      className={`flex items-center gap-1.5 text-sm ${
        estado.ok ? "text-primary" : "text-destructive"
      }`}
    >
      <Icono className="size-4 shrink-0" />
      {estado.mensaje}
    </p>
  );
}

/**
 * Formulario de una acción del módulo: conserva lo escrito si falla, muestra el
 * resultado y, con `abrir`, navega a la comunicación creada.
 */
export function FormAccion({
  accion,
  boton,
  variante = "default",
  confirmar,
  abrir,
  limpiar,
  ruta = "/correspondencia",
  children,
}: {
  accion: (
    prev: ResultadoCorrespondencia,
    datos: FormData,
  ) => Promise<ResultadoCorrespondencia>;
  boton: string;
  variante?: "default" | "outline" | "destructive";
  confirmar?: string;
  abrir?: boolean;
  limpiar?: boolean;
  /** Con `abrir`, dónde vive lo creado. */
  ruta?: string;
  children?: React.ReactNode;
}) {
  const router = useRouter();
  const [estado, setEstado] = useState(INICIAL);
  const [abriendo, setAbriendo] = useState(false);
  const [enviando, iniciar] = useTransition();
  const pending = enviando || abriendo;

  return (
    <form
      className="flex flex-col gap-3"
      onSubmit={(e) => {
        e.preventDefault();
        if (confirmar && !window.confirm(confirmar)) return;
        const form = e.currentTarget;
        const datos = new FormData(form);
        iniciar(async () => {
          let r: ResultadoCorrespondencia;
          try {
            r = await accion(INICIAL, datos);
          } catch (error) {
            unstable_rethrow(error);
            setEstado({
              ok: false,
              mensaje: abrir
                ? "Se perdió la conexión. Revisa si quedó guardada antes de repetir."
                : "Se perdió la conexión. Actualiza la página antes de repetir.",
            });
            return;
          }
          setEstado(r);
          if (!r.ok) return;
          if (limpiar) form.reset();
          if (abrir && r.id) {
            // El botón sigue inactivo mientras se abre lo creado: un segundo
            // clic gastaría otro número.
            setAbriendo(true);
            router.push(`${ruta}/${r.id}`);
          } else router.refresh();
        });
      }}
    >
      {children}
      <div className="flex flex-wrap items-center gap-3">
        <Button type="submit" size="sm" variant={variante} disabled={pending}>
          {pending ? "Procesando…" : boton}
        </Button>
        <Mensaje estado={estado} />
      </div>
    </form>
  );
}

/** PDF elegido en el campo `archivo` del formulario, si hay. */
function archivoElegido(form: HTMLFormElement): File | null {
  const campo = form.elements.namedItem("archivo") as HTMLInputElement | null;
  return campo?.files?.[0] ?? null;
}

/** Sube a Drive la planilla firmada y la cierra. */
async function subirPlanilla(
  id: string,
  archivo: File,
  onProgreso: (pct: number) => void,
): Promise<ResultadoCorrespondencia> {
  try {
    const destino = await prepararPlanilla(id, {
      nombre: archivo.name,
      tipo: archivo.type,
      tamano: archivo.size,
    });
    if (!destino.ok) return destino;
    const fileId = await subirADrive(destino.uploadUrl, archivo, onProgreso);
    if (!fileId) {
      return {
        ok: false,
        mensaje: "Drive no devolvió el identificador del archivo.",
      };
    }
    return await registrarPlanilla(id, fileId);
  } catch (e) {
    return {
      ok: false,
      mensaje: e instanceof Error ? e.message : "Error al subir el archivo.",
    };
  }
}

export function AdjuntarPlanilla({
  id,
  etiqueta,
  nota,
}: {
  id: string;
  etiqueta: string;
  nota: string;
}) {
  const router = useRouter();
  const [estado, setEstado] = useState(INICIAL);
  const [progreso, setProgreso] = useState<number | null>(null);

  return (
    <form
      className="flex flex-col gap-2"
      onSubmit={async (e) => {
        e.preventDefault();
        const form = e.currentTarget;
        const archivo = archivoElegido(form);
        if (!archivo) return;
        setEstado(INICIAL);
        setProgreso(0);
        const r = await subirPlanilla(id, archivo, setProgreso);
        setProgreso(null);
        setEstado(r);
        if (r.ok) {
          form.reset();
          router.refresh();
        }
      }}
    >
      <Label htmlFor="archivo">{etiqueta}</Label>
      <div className="flex flex-wrap items-center gap-2">
        <Input
          id="archivo"
          name="archivo"
          type="file"
          accept=".pdf,application/pdf"
          required
          className="max-w-sm"
        />
        <Button type="submit" size="sm" disabled={progreso !== null}>
          <Upload className="size-4" />
          {progreso === null ? "Adjuntar" : `Subiendo… ${progreso}%`}
        </Button>
      </div>
      <p className="text-xs text-muted-foreground">
        Solo PDF, máximo 25 MB. {nota}
      </p>
      <Mensaje estado={estado} />
    </form>
  );
}

type Opcion = { id: string; nombre: string };

/** Oficina y responsable; al elegir oficina propone a su responsable principal. */
export function CamposReparto({
  oficinas,
  usuarios,
  responsables,
  oficinaInicial = "",
  responsableInicial = "",
}: {
  oficinas: Opcion[];
  usuarios: Opcion[];
  /** Ids de responsables por oficina; el principal va primero. */
  responsables: Record<string, string[]>;
  oficinaInicial?: string;
  responsableInicial?: string;
}) {
  const [oficina, setOficina] = useState(oficinaInicial);
  const [responsable, setResponsable] = useState(responsableInicial);
  const propios = new Set(responsables[oficina] ?? []);
  const deLaOficina = usuarios.filter((u) => propios.has(u.id));
  const otros = usuarios.filter((u) => !propios.has(u.id));

  return (
    <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
      <div className="flex flex-col gap-1">
        <Label htmlFor="oficina_id">Oficina</Label>
        <select
          id="oficina_id"
          name="oficina_id"
          required
          className={SELECT}
          value={oficina}
          onChange={(e) => {
            const nueva = e.target.value;
            setOficina(nueva);
            setResponsable(
              (responsables[nueva] ?? []).find((id) =>
                usuarios.some((u) => u.id === id),
              ) ?? "",
            );
          }}
        >
          <option value="">Elegir oficina…</option>
          {oficinas.map((o) => (
            <option key={o.id} value={o.id}>
              {o.nombre}
            </option>
          ))}
        </select>
      </div>
      <div className="flex flex-col gap-1">
        <Label htmlFor="responsable_id">Responsable</Label>
        <select
          id="responsable_id"
          name="responsable_id"
          required
          className={SELECT}
          value={responsable}
          onChange={(e) => setResponsable(e.target.value)}
        >
          <option value="">Elegir responsable…</option>
          {deLaOficina.length > 0 && (
            <optgroup label="Responsables de la oficina">
              {deLaOficina.map((u) => (
                <option key={u.id} value={u.id}>
                  {u.nombre}
                </option>
              ))}
            </optgroup>
          )}
          <optgroup label="Otros usuarios">
            {otros.map((u) => (
              <option key={u.id} value={u.id}>
                {u.nombre}
              </option>
            ))}
          </optgroup>
        </select>
      </div>
    </div>
  );
}

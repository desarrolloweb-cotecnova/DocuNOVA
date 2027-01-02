"use client";

import { useRef, useState } from "react";
import { CheckCircle2, FileText, Paperclip, X } from "lucide-react";
import {
  iniciarRadicacion,
  terminarRadicacion,
} from "@/app/ventanilla/actions";
import { subirADrive } from "@/components/carga-registro";
import { CopiarRadicado } from "@/components/copiar-radicado";
import { Campo, CampoSelect } from "@/components/correspondencia-campos";
import { Button } from "@/components/ui/button";
import { fechaHora } from "@/lib/fechas";
import { LOGO_INSTITUCION, POLITICA_PRIVACIDAD } from "@/lib/institucion";
import {
  ACEPTA,
  MAX_ARCHIVOS,
  problemaArchivos,
  type Comprobante,
} from "@/lib/ventanilla";

const QUIENES = [
  { id: "particular", nombre: "Ciudadano o entidad" },
  { id: "estudiante", nombre: "Estudiante" },
  { id: "graduado", nombre: "Graduado" },
  { id: "docente", nombre: "Docente" },
];
const ALTO = "h-11";

type Hecho = {
  comprobante: Comprobante;
  correoEnviado: boolean;
  remitente: string;
  correo: string;
  asunto: string;
  archivos: string[];
};

const aElegidos = (archivos: File[]) =>
  archivos.map((a) => ({ nombre: a.name, tamano: a.size }));

/** Radicación en línea sin usuario: datos, archivos y comprobante. */
export function RadicarVirtual() {
  const [archivos, setArchivos] = useState<File[]>([]);
  const [error, setError] = useState("");
  const [progreso, setProgreso] = useState<number | null>(null);
  const [hecho, setHecho] = useState<Hecho | null>(null);
  // Lo ya subido: si falla el último paso, reintentar no radica dos veces.
  const subido = useRef<{ id: string; ids: string[] } | null>(null);
  const enviando = progreso !== null;

  function agregar(nuevos: File[]) {
    const todos = [...archivos, ...nuevos];
    const problema = problemaArchivos(aElegidos(todos));
    setError(problema ?? "");
    if (problema) return;
    subido.current = null;
    setArchivos(todos);
  }

  async function enviar(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const datos = new FormData(e.currentTarget);
    const problema = problemaArchivos(aElegidos(archivos));
    if (problema) return setError(problema);
    setError("");
    setProgreso(0);
    try {
      if (!subido.current) {
        const inicio = await iniciarRadicacion(datos, aElegidos(archivos));
        if (!inicio.ok) return setError(inicio.mensaje);
        const ids: string[] = [];
        for (const [i, url] of inicio.subidas.entries()) {
          const id = await subirADrive(url, archivos[i], (pct) =>
            setProgreso(Math.round((i * 100 + pct) / archivos.length)),
          );
          if (!id) throw new Error("Un archivo no se pudo subir.");
          ids.push(id);
        }
        subido.current = { id: inicio.id, ids };
      }
      setProgreso(100);
      const fin = await terminarRadicacion(
        subido.current.id,
        subido.current.ids,
      );
      if (!fin.ok) {
        // Lo que se rechazó no se reintenta igual.
        if (!fin.reintentar) subido.current = null;
        return setError(fin.mensaje);
      }
      setHecho({
        comprobante: fin.comprobante,
        correoEnviado: fin.correoEnviado,
        remitente: String(datos.get("remitente")),
        correo: String(datos.get("contacto_correo")),
        asunto: String(datos.get("asunto")),
        archivos: archivos.map((a) => a.name),
      });
    } catch {
      setError(
        "Se interrumpió el envío. Revisa tu conexión y vuelve a intentarlo.",
      );
    } finally {
      setProgreso(null);
    }
  }

  if (hecho) {
    return (
      <ComprobanteRadicado
        {...hecho}
        otra={() => {
          subido.current = null;
          setArchivos([]);
          setHecho(null);
        }}
      />
    );
  }

  return (
    <form
      onSubmit={enviar}
      onChange={() => {
        // Si cambia un dato, se envía todo de nuevo.
        subido.current = null;
      }}
      className="flex flex-col gap-6 [&_select]:h-11"
    >
      <fieldset disabled={enviando} className="flex flex-col gap-4">
        <legend className="mb-4 font-semibold">1. Tus datos</legend>
        <div className="grid gap-4 sm:grid-cols-2">
          <Campo
            nombre="remitente"
            etiqueta="Nombre completo o entidad"
            required
            maxLength={200}
            autoComplete="name"
            className={ALTO}
          />
          <Campo
            nombre="remitente_documento"
            etiqueta="Documento o NIT"
            required
            maxLength={30}
            autoComplete="off"
            className={ALTO}
          />
          <Campo
            nombre="contacto_correo"
            etiqueta="Correo electrónico"
            type="email"
            required
            maxLength={200}
            autoComplete="email"
            className={ALTO}
          />
          <CampoSelect
            nombre="remitente_tipo"
            etiqueta="¿Quién radica?"
            valor="particular"
            opciones={QUIENES}
          />
          <Campo
            nombre="contacto_telefono"
            etiqueta="Teléfono (opcional)"
            type="tel"
            maxLength={50}
            autoComplete="tel"
            className={ALTO}
          />
          <Campo
            nombre="contacto_direccion"
            etiqueta="Dirección (opcional)"
            maxLength={300}
            autoComplete="street-address"
            className={ALTO}
          />
        </div>
        {/* Trampa para robots: fuera de la vista y del teclado. */}
        <div className="absolute -left-[9999px]" aria-hidden="true">
          <input
            name="sitio_web"
            tabIndex={-1}
            autoComplete="off"
            aria-label="No diligenciar"
          />
        </div>
      </fieldset>

      <fieldset disabled={enviando} className="flex flex-col gap-4">
        <legend className="mb-4 font-semibold">2. Tu comunicación</legend>
        <CampoSelect
          nombre="tipo"
          etiqueta="¿Qué vas a radicar?"
          valor="carta"
          opciones={[
            { id: "carta", nombre: "Carta u otro documento" },
            {
              id: "pqrsf",
              nombre: "Petición, queja, reclamo, sugerencia o felicitación",
            },
          ]}
        />
        <Campo
          nombre="destinatario"
          etiqueta="¿A quién va dirigida? (opcional)"
          placeholder="Persona, cargo o dependencia"
          maxLength={200}
          className={ALTO}
        />
        <Campo
          nombre="asunto"
          etiqueta="Asunto"
          required
          maxLength={500}
          className={ALTO}
        />
        <Campo nombre="descripcion" etiqueta="Mensaje (opcional)">
          <textarea
            name="descripcion"
            rows={4}
            maxLength={4000}
            className="w-full rounded-md border border-input bg-background px-3 py-2 text-base md:text-sm"
          />
        </Campo>
        <Campo
          nombre="cita_radicado"
          etiqueta="Si respondes a un comunicado nuestro, su número (opcional)"
          placeholder="Ej.: S-1011-2026-0001"
          maxLength={100}
          autoComplete="off"
          className={`${ALTO} font-mono placeholder:font-sans`}
        />
      </fieldset>

      <fieldset disabled={enviando} className="flex flex-col gap-3">
        <legend className="mb-4 font-semibold">3. Tus archivos</legend>
        <label className="flex cursor-pointer flex-col items-center gap-1 rounded-xl border-2 border-dashed border-primary/40 bg-accent p-6 text-center focus-within:ring-[3px] focus-within:ring-ring/50 hover:border-primary">
          <Paperclip className="size-6 text-primary" aria-hidden />
          <span className="font-medium text-primary">Elegir archivos</span>
          <span className="text-sm text-muted-foreground">
            PDF o imágenes JPG y PNG. Hasta {MAX_ARCHIVOS}, de máximo 25 MB cada
            uno.
          </span>
          <input
            type="file"
            multiple
            accept={ACEPTA}
            className="sr-only"
            onChange={(e) => {
              agregar(Array.from(e.target.files ?? []));
              e.target.value = "";
            }}
          />
        </label>
        {archivos.length > 0 && (
          <ul className="flex flex-col gap-2 text-sm">
            {archivos.map((a, i) => (
              <li
                key={`${i}-${a.name}`}
                className="flex items-center gap-2 rounded-md border px-3 py-2"
              >
                <FileText className="size-4 shrink-0 text-primary" />
                <span className="min-w-0 flex-1 break-all">{a.name}</span>
                <span className="text-muted-foreground tabular-nums">
                  {(a.size / 1024 / 1024).toLocaleString("es-CO", {
                    maximumFractionDigits: 1,
                    minimumFractionDigits: 1,
                  })}{" "}
                  MB
                </span>
                <button
                  type="button"
                  aria-label={`Quitar ${a.name}`}
                  onClick={() => {
                    subido.current = null;
                    setArchivos(archivos.filter((_, j) => j !== i));
                  }}
                  className="rounded p-1 hover:bg-muted"
                >
                  <X className="size-4" />
                </button>
              </li>
            ))}
          </ul>
        )}
      </fieldset>

      <label className="flex items-start gap-3 text-sm">
        <input
          type="checkbox"
          name="autoriza"
          value="si"
          required
          disabled={enviando}
          className="mt-0.5 size-4 shrink-0 accent-primary"
        />
        <span>
          Autorizo a Cotecnova a tratar mis datos personales para tramitar y
          responder esta comunicación, según su{" "}
          <a
            href={POLITICA_PRIVACIDAD}
            target="_blank"
            rel="noreferrer"
            className="font-medium text-primary underline"
          >
            Política de Privacidad
          </a>
          .
        </span>
      </label>

      {error && (
        <p
          role="alert"
          className="rounded-md bg-destructive/10 px-4 py-3 text-sm text-destructive"
        >
          {error}
        </p>
      )}
      <Button
        type="submit"
        disabled={enviando}
        className="h-12 rounded-full text-base font-semibold"
      >
        {!enviando
          ? "Radicar"
          : progreso === 100
            ? "Asignando el radicado…"
            : `Subiendo archivos… ${progreso} %`}
      </Button>
    </form>
  );
}

function ComprobanteRadicado({
  comprobante: { radicado, radicadoEn },
  correoEnviado,
  remitente,
  correo,
  asunto,
  archivos,
  otra,
}: Hecho & { otra: () => void }) {
  return (
    <div className="flex flex-col gap-5" role="status">
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img
        src={LOGO_INSTITUCION}
        alt=""
        className="mx-auto hidden h-16 print:block"
      />
      <p className="hidden text-center font-bold print:block">
        Corporación de Estudios Tecnológicos del Norte del Valle — Cotecnova
        <span className="block font-normal">
          Comprobante de radicación en la ventanilla virtual
        </span>
      </p>
      <div className="rounded-xl bg-accent p-6 text-center">
        <CheckCircle2 className="mx-auto mb-2 size-8 text-primary" />
        <p>Recibimos tu comunicación. Tu número de radicado es</p>
        <p className="my-2 font-mono text-xl font-bold break-words text-primary sm:text-2xl">
          {radicado}
        </p>
        <div className="print:hidden">
          <CopiarRadicado radicado={radicado} />
        </div>
      </div>
      <dl className="grid gap-3 text-sm sm:grid-cols-2">
        {[
          [
            "Fecha",
            fechaHora(radicadoEn, { dateStyle: "long", timeStyle: "short" }),
          ],
          ["Radicó", remitente],
          ["Asunto", asunto],
          ["Archivos", archivos.join(", ")],
        ].map(([k, v]) => (
          <div key={k} className="min-w-0">
            <dt className="text-muted-foreground">{k}</dt>
            <dd className="break-words">{v}</dd>
          </div>
        ))}
      </dl>
      <p className="text-sm">
        {correoEnviado
          ? `Enviamos el comprobante a ${correo}. Si no lo ves, revisa el correo no deseado.`
          : "Guarda este comprobante: necesitas el número completo para consultar tu trámite."}
      </p>
      <div className="flex flex-wrap gap-3 print:hidden">
        <Button
          type="button"
          onClick={() => window.print()}
          className="h-11 rounded-full px-6"
        >
          Imprimir o guardar en PDF
        </Button>
        <Button
          type="button"
          variant="outline"
          onClick={otra}
          className="h-11 rounded-full px-6"
        >
          Radicar otro documento
        </Button>
      </div>
    </div>
  );
}

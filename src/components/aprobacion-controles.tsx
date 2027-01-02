"use client";

import { useState, useTransition } from "react";
import { useRouter } from "next/navigation";
import {
  ArrowUp,
  Plus,
  Send,
  X,
  CheckCircle2,
  AlertCircle,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import {
  decidirAprobacion,
  enviarAAprobacion,
  type ResultadoFlujo,
} from "@/app/(app)/documentos/aprobacion-actions";

const INICIAL: ResultadoFlujo = { ok: false, mensaje: "" };
const SELECT = "h-8 rounded-md border border-input bg-background px-2 text-sm";

function Mensaje({ estado }: { estado: ResultadoFlujo }) {
  if (!estado.mensaje) return null;
  return (
    <span
      className={`flex items-center gap-1.5 text-xs ${
        estado.ok ? "text-primary" : "text-destructive"
      }`}
    >
      {estado.ok ? (
        <CheckCircle2 className="size-3.5" />
      ) : (
        <AlertCircle className="size-3.5" />
      )}
      {estado.mensaje}
    </span>
  );
}

/** Envío por defecto: un registro del módulo Documentos. */
function enviarRegistro(registroId: string, aprobadores: string[]) {
  const datos = new FormData();
  datos.set("registro_id", registroId);
  datos.set("aprobadores", JSON.stringify(aprobadores));
  return enviarAAprobacion(INICIAL, datos);
}

/**
 * Elige aprobadores en orden y envía a aprobación. `id` es un registro, salvo
 * que se indique otra acción en `enviar` (p. ej. correspondencia).
 */
export function EnviarAprobacion({
  registroId: id,
  usuarios,
  enviar = enviarRegistro,
}: {
  registroId: string;
  usuarios: { id: string; nombre: string }[];
  enviar?: (id: string, aprobadores: string[]) => Promise<ResultadoFlujo>;
}) {
  const router = useRouter();
  const [abierto, setAbierto] = useState(false);
  const [elegidos, setElegidos] = useState<string[]>([]);
  const [candidato, setCandidato] = useState("");
  const [estado, setEstado] = useState(INICIAL);
  const [pending, iniciar] = useTransition();
  const nombre = (id: string) =>
    usuarios.find((u) => u.id === id)?.nombre ?? id;
  const disponibles = usuarios.filter((u) => !elegidos.includes(u.id));

  if (!abierto) {
    return (
      <Button
        type="button"
        size="sm"
        variant="outline"
        onClick={() => setAbierto(true)}
      >
        <Send className="size-4" />
        Enviar a aprobación
      </Button>
    );
  }

  return (
    <div className="flex flex-col gap-2 rounded-md border bg-muted/30 p-3">
      <span className="text-xs font-medium">Aprobadores, en orden</span>
      {elegidos.length > 0 && (
        <ol className="flex flex-col gap-1 text-sm">
          {elegidos.map((id, i) => (
            <li key={id} className="flex items-center gap-2">
              <span className="w-5 text-muted-foreground">{i + 1}.</span>
              <span className="flex-1">{nombre(id)}</span>
              <Button
                type="button"
                variant="ghost"
                size="sm"
                aria-label="Subir"
                disabled={i === 0}
                onClick={() =>
                  setElegidos((l) => {
                    const c = [...l];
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
                aria-label="Quitar"
                onClick={() => setElegidos((l) => l.filter((x) => x !== id))}
              >
                <X className="size-4" />
              </Button>
            </li>
          ))}
        </ol>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <select
          aria-label="Aprobador"
          className={SELECT}
          value={candidato}
          onChange={(e) => setCandidato(e.target.value)}
        >
          <option value="">Elegir aprobador…</option>
          {disponibles.map((u) => (
            <option key={u.id} value={u.id}>
              {u.nombre}
            </option>
          ))}
        </select>
        <Button
          type="button"
          size="sm"
          variant="outline"
          disabled={!candidato}
          onClick={() => {
            setElegidos((l) => [...l, candidato]);
            setCandidato("");
          }}
        >
          <Plus className="size-4" />
          Agregar
        </Button>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <Button
          type="button"
          size="sm"
          disabled={pending || elegidos.length === 0}
          onClick={() =>
            iniciar(async () => {
              const r = await enviar(id, elegidos);
              setEstado(r);
              if (r.ok) router.refresh();
            })
          }
        >
          {pending ? "Enviando…" : "Enviar"}
        </Button>
        <Button
          type="button"
          size="sm"
          variant="ghost"
          onClick={() => setAbierto(false)}
        >
          Cancelar
        </Button>
        <Mensaje estado={estado} />
      </div>
    </div>
  );
}

/** Aprobar (con firma electrónica simple, salvo `firma={false}`) o rechazar con motivo. */
export function DecidirAprobacion({
  solicitudId,
  accion = decidirAprobacion,
  firma = true,
}: {
  solicitudId: string;
  accion?: typeof decidirAprobacion;
  /** Correspondencia solo registra la aprobación, sin firma electrónica. */
  firma?: boolean;
}) {
  const router = useRouter();
  const [comentario, setComentario] = useState("");
  const [estado, setEstado] = useState(INICIAL);
  const [pending, iniciar] = useTransition();

  const decidir = (decision: "aprobar" | "rechazar") =>
    iniciar(async () => {
      const datos = new FormData();
      datos.set("solicitud_id", solicitudId);
      datos.set("decision", decision);
      datos.set("comentario", comentario);
      const r = await accion(INICIAL, datos);
      setEstado(r);
      if (r.ok) router.refresh();
    });

  return (
    <div className="flex flex-col gap-2">
      <textarea
        aria-label="Comentario"
        placeholder="Comentario (obligatorio para rechazar)"
        rows={2}
        className="rounded-md border border-input bg-background px-2 py-1.5 text-sm"
        value={comentario}
        onChange={(e) => setComentario(e.target.value)}
      />
      <div className="flex flex-wrap items-center gap-2">
        <Button
          type="button"
          size="sm"
          disabled={pending}
          onClick={() => decidir("aprobar")}
        >
          {firma ? "Aprobar y firmar" : "Aprobar"}
        </Button>
        <Button
          type="button"
          size="sm"
          variant="outline"
          disabled={pending}
          onClick={() => decidir("rechazar")}
        >
          Rechazar
        </Button>
        <Mensaje estado={estado} />
      </div>
      <p className="text-xs text-muted-foreground">
        {firma
          ? "Al aprobar firmas electrónicamente (Ley 527 de 1999): quedan tu nombre, rol, fecha y hora, IP y el hash SHA-256 del contenido."
          : "Queda registrado quién aprobó y cuándo."}
      </p>
    </div>
  );
}

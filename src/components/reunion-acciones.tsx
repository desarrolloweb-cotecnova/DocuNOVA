"use client";

import { useState, useTransition } from "react";
import { unstable_rethrow, useRouter } from "next/navigation";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useToast } from "@/components/ui/toast";
import {
  aprobarActa,
  cancelarReunion,
  enviarActa,
  guardarTipoReunion,
  observarActa,
  recordarReunion,
  registrarAsistencia,
  resolverObservacion,
  responderReunion,
  retomarActa,
  sincronizarReunion,
  type ResultadoReunion,
} from "@/app/(app)/reuniones/actions";
import type { Participante, RespuestaReunion } from "@/lib/reuniones";

const AREA =
  "min-h-20 w-full rounded-md border border-input bg-background px-3 py-2 text-sm";

/** Ejecuta una acción del servidor, avisa el resultado y refresca la página. */
export function useAccionReunion() {
  const router = useRouter();
  const { mostrar } = useToast();
  const [pendiente, iniciar] = useTransition();

  function ejecutar(
    accion: () => Promise<ResultadoReunion>,
    alTerminar?: (r: ResultadoReunion) => void,
  ) {
    iniciar(async () => {
      try {
        const r = await accion();
        mostrar(r.mensaje, r.ok ? "exito" : "error");
        if (r.ok) alTerminar?.(r);
        router.refresh();
      } catch (e) {
        unstable_rethrow(e);
        mostrar(
          "Se perdió la conexión. Actualiza la página antes de repetir.",
          "error",
        );
      }
    });
  }
  return { pendiente, ejecutar };
}

const SIMPLES = {
  recordar: recordarReunion,
  sincronizar: sincronizarReunion,
  enviar: enviarActa,
  retomar: retomarActa,
};

/** Botón de una acción sin más datos que la reunión. */
export function BotonReunion({
  id,
  accion,
  confirmar,
  variante = "outline",
  children,
}: {
  id: string;
  accion: keyof typeof SIMPLES;
  confirmar?: string;
  variante?: "default" | "outline";
  children: React.ReactNode;
}) {
  const { pendiente, ejecutar } = useAccionReunion();
  return (
    <Button
      type="button"
      size="sm"
      variant={variante}
      disabled={pendiente}
      onClick={() => {
        if (confirmar && !window.confirm(confirmar)) return;
        ejecutar(() => SIMPLES[accion](id));
      }}
    >
      {children}
    </Button>
  );
}

export function CancelarReunion({
  id,
  enSerie,
}: {
  id: string;
  enSerie: boolean;
}) {
  const { pendiente, ejecutar } = useAccionReunion();
  const [motivo, setMotivo] = useState("");
  const [siguientes, setSiguientes] = useState(false);
  return (
    <details className="text-sm">
      <summary className="cursor-pointer text-destructive">
        Cancelar la reunión
      </summary>
      <form
        className="mt-3 flex flex-col gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          ejecutar(() => cancelarReunion(id, motivo, siguientes));
        }}
      >
        <Label htmlFor="motivo_cancelacion">Motivo</Label>
        <Input
          id="motivo_cancelacion"
          required
          value={motivo}
          onChange={(e) => setMotivo(e.target.value)}
        />
        {enSerie && (
          <label className="flex items-center gap-2">
            <input
              type="checkbox"
              checked={siguientes}
              onChange={(e) => setSiguientes(e.target.checked)}
            />
            Cancelar también las siguientes de la serie
          </label>
        )}
        <div>
          <Button
            type="submit"
            size="sm"
            variant="destructive"
            disabled={pendiente}
          >
            Cancelar y avisar
          </Button>
        </div>
      </form>
    </details>
  );
}

export function ResponderReunion({
  id,
  respuesta,
  motivoObligatorio,
  motivoInicial,
  puedeConfirmar,
}: {
  id: string;
  respuesta: RespuestaReunion;
  motivoObligatorio: boolean;
  motivoInicial: string;
  puedeConfirmar: boolean;
}) {
  const { pendiente, ejecutar } = useAccionReunion();
  const [excusa, setExcusa] = useState(false);
  const [motivo, setMotivo] = useState(motivoInicial);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-wrap gap-2">
        {puedeConfirmar && (
          <Button
            type="button"
            size="sm"
            variant={respuesta === "confirmada" ? "outline" : "default"}
            disabled={pendiente || respuesta === "confirmada"}
            onClick={() =>
              ejecutar(
                () => responderReunion(id, true),
                () => setExcusa(false),
              )
            }
          >
            {respuesta === "confirmada"
              ? "Asistencia confirmada"
              : "Confirmar asistencia"}
          </Button>
        )}
        {!excusa && (
          <Button
            type="button"
            size="sm"
            variant="outline"
            disabled={pendiente}
            onClick={() => setExcusa(true)}
          >
            {respuesta === "excusa" ? "Cambiar mi excusa" : "No puedo asistir"}
          </Button>
        )}
      </div>
      {excusa && (
        <form
          className="flex flex-col gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            ejecutar(
              () => responderReunion(id, false, motivo),
              () => setExcusa(false),
            );
          }}
        >
          <Label htmlFor="motivo_excusa">
            Motivo de la excusa{motivoObligatorio ? "" : " (opcional)"}
          </Label>
          <textarea
            id="motivo_excusa"
            className={AREA}
            maxLength={1000}
            required={motivoObligatorio}
            value={motivo}
            onChange={(e) => setMotivo(e.target.value)}
          />
          <p className="text-xs text-muted-foreground">
            Solo lo leen quien convoca, el encargado del acta y los
            administradores.
          </p>
          <div className="flex gap-2">
            <Button type="submit" size="sm" disabled={pendiente}>
              Enviar excusa
            </Button>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() => setExcusa(false)}
            >
              Volver
            </Button>
          </div>
        </form>
      )}
    </div>
  );
}

export function RegistrarAsistencia({
  id,
  participantes,
  yaRegistrada,
}: {
  id: string;
  participantes: Participante[];
  yaRegistrada: boolean;
}) {
  const { pendiente, ejecutar } = useAccionReunion();
  const [presentes, setPresentes] = useState(
    () =>
      new Set(
        participantes
          .filter((p) => p.asistio ?? p.respuesta === "confirmada")
          .map((p) => p.id),
      ),
  );
  return (
    <form
      className="flex flex-col gap-3"
      onSubmit={(e) => {
        e.preventDefault();
        ejecutar(() => registrarAsistencia(id, [...presentes]));
      }}
    >
      <fieldset className="grid gap-x-6 gap-y-1 sm:grid-cols-2">
        <legend className="sr-only">Quiénes asistieron</legend>
        {participantes.map((p) => (
          <label key={p.id} className="flex items-center gap-2 py-1 text-sm">
            <input
              type="checkbox"
              checked={presentes.has(p.id)}
              onChange={(e) => {
                const s = new Set(presentes);
                if (e.target.checked) s.add(p.id);
                else s.delete(p.id);
                setPresentes(s);
              }}
            />
            <span>
              {p.nombre}
              {p.clase === "invitado" && (
                <span className="text-muted-foreground"> (invitado)</span>
              )}
            </span>
          </label>
        ))}
      </fieldset>
      <div>
        <Button
          type="submit"
          size="sm"
          variant={yaRegistrada ? "outline" : "default"}
          disabled={pendiente}
        >
          {yaRegistrada
            ? "Actualizar asistencia"
            : "Registrar asistencia y abrir el acta"}
        </Button>
      </div>
    </form>
  );
}

export function RevisarActa({
  id,
  sha256,
  puedeAprobar,
}: {
  id: string;
  sha256: string;
  puedeAprobar: boolean;
}) {
  const { pendiente, ejecutar } = useAccionReunion();
  const [texto, setTexto] = useState("");
  return (
    <div className="flex flex-col gap-4">
      {puedeAprobar && (
        <div className="flex flex-wrap items-center gap-3">
          <Button
            type="button"
            disabled={pendiente}
            onClick={() => {
              if (
                window.confirm(
                  "¿Apruebas el acta tal como está? Queda registrado con tu nombre, fecha y hora.",
                )
              )
                ejecutar(() => aprobarActa(id, sha256));
            }}
          >
            Aprobar el acta
          </Button>
          <span className="text-sm text-muted-foreground">
            Queda registrado con tu nombre, fecha y hora.
          </span>
        </div>
      )}
      <form
        className="flex flex-col gap-2"
        onSubmit={(e) => {
          e.preventDefault();
          ejecutar(
            () => observarActa(id, texto),
            () => setTexto(""),
          );
        }}
      >
        <Label htmlFor="cambio">Proponer un cambio</Label>
        <textarea
          id="cambio"
          className={AREA}
          required
          maxLength={4000}
          value={texto}
          onChange={(e) => setTexto(e.target.value)}
          placeholder="Indica el punto y cómo debería quedar."
        />
        <div>
          <Button
            type="submit"
            size="sm"
            variant="outline"
            disabled={pendiente}
          >
            Enviar propuesta
          </Button>
        </div>
      </form>
    </div>
  );
}

export function ResponderCambio({ observacion }: { observacion: string }) {
  const { pendiente, ejecutar } = useAccionReunion();
  const [respuesta, setRespuesta] = useState("");
  const responder = (aceptada: boolean) =>
    ejecutar(() => resolverObservacion(observacion, aceptada, respuesta));
  return (
    <div className="mt-2 flex flex-wrap gap-2">
      <Input
        aria-label="Respuesta al cambio"
        placeholder="Respuesta (obligatoria si no se acepta)"
        value={respuesta}
        onChange={(e) => setRespuesta(e.target.value)}
        className="min-w-48 flex-1"
      />
      <Button
        type="button"
        size="sm"
        disabled={pendiente}
        onClick={() => responder(true)}
      >
        Aceptar
      </Button>
      <Button
        type="button"
        size="sm"
        variant="outline"
        disabled={pendiente}
        onClick={() => responder(false)}
      >
        No aceptar
      </Button>
    </div>
  );
}

export function FormTipoReunion({
  tipo,
}: {
  tipo?: { id: string; nombre: string; activo: boolean };
}) {
  const { pendiente, ejecutar } = useAccionReunion();
  const [nombre, setNombre] = useState(tipo?.nombre ?? "");
  const [activo, setActivo] = useState(tipo?.activo ?? true);
  return (
    <form
      className="flex flex-wrap items-center gap-3"
      onSubmit={(e) => {
        e.preventDefault();
        ejecutar(
          () => guardarTipoReunion(tipo?.id ?? null, nombre, activo),
          () => {
            if (!tipo) setNombre("");
          },
        );
      }}
    >
      <Input
        aria-label="Nombre del tipo de reunión"
        required
        value={nombre}
        onChange={(e) => setNombre(e.target.value)}
        placeholder="Nuevo tipo de reunión"
        className="min-w-48 flex-1"
      />
      {tipo && (
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={activo}
            onChange={(e) => setActivo(e.target.checked)}
          />
          Activo
        </label>
      )}
      <Button type="submit" size="sm" variant="outline" disabled={pendiente}>
        {tipo ? "Guardar" : "Agregar"}
      </Button>
    </form>
  );
}

"use client";

import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { ArrowDown, ArrowUp, Plus, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useAccionReunion } from "@/components/reunion-acciones";
import { guardarReunion } from "@/app/(app)/reuniones/actions";
import {
  MAX_REPETICIONES,
  MODALIDAD_LABELS,
  fechasSerie,
  type DatosReunion,
  type Frecuencia,
  type ModalidadReunion,
  type PersonaDirectorio,
} from "@/lib/reuniones";

const SELECT =
  "h-9 w-full rounded-md border border-input bg-background px-2 text-sm";

type Opcion = { id: string; nombre: string };
type Externo = { nombre: string; cargo: string; email: string };

export type ValoresReunion = Omit<
  DatosReunion,
  "invitados" | "fechas" | "convocados"
> & {
  fecha: string;
  convocados: string[];
  invitados: string[];
  externos: Externo[];
};

function Campo({
  etiqueta,
  nota,
  children,
}: {
  etiqueta: string;
  nota?: string;
  children: (id: string) => React.ReactNode;
}) {
  const id = useId();
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <Label htmlFor={id}>{etiqueta}</Label>
      {children(id)}
      {nota && <p className="text-xs text-muted-foreground">{nota}</p>}
    </div>
  );
}

/** Lista de personas del directorio con buscador. */
function Personas({
  etiqueta,
  nota,
  directorio,
  elegidas,
  excluidas,
  onCambio,
}: {
  etiqueta: string;
  nota: string;
  directorio: PersonaDirectorio[];
  elegidas: string[];
  excluidas: string[];
  onCambio: (ids: string[]) => void;
}) {
  const [q, setQ] = useState("");
  const normal = (s: string) =>
    s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
  const fuera = new Set([...elegidas, ...excluidas]);
  const resultados = q.trim()
    ? directorio
        .filter(
          (p) =>
            !fuera.has(p.usuario_id) &&
            normal(`${p.nombre} ${p.cargo ?? ""}`).includes(normal(q.trim())),
        )
        .slice(0, 8)
    : [];
  const porId = new Map(directorio.map((p) => [p.usuario_id, p]));
  const agregar = (id: string) => {
    onCambio([...elegidas, id]);
    setQ("");
  };

  return (
    <Campo etiqueta={etiqueta} nota={nota}>
      {(id) => (
        <>
          {elegidas.length > 0 && (
            <ul className="divide-y rounded-md border text-sm">
              {elegidas.map((u) => (
                <li key={u} className="flex items-center gap-2 px-3 py-1.5">
                  <span className="min-w-0 flex-1">
                    {porId.get(u)?.nombre ?? "Usuario inactivo"}
                    <span className="text-muted-foreground">
                      {porId.get(u)?.cargo && ` · ${porId.get(u)?.cargo}`}
                    </span>
                  </span>
                  <button
                    type="button"
                    aria-label={`Quitar a ${porId.get(u)?.nombre ?? "usuario"}`}
                    onClick={() => onCambio(elegidas.filter((x) => x !== u))}
                    className="text-muted-foreground hover:text-destructive"
                  >
                    <X className="size-4" />
                  </button>
                </li>
              ))}
            </ul>
          )}
          <Input
            id={id}
            type="search"
            autoComplete="off"
            placeholder="Buscar por nombre o cargo"
            value={q}
            onChange={(e) => setQ(e.target.value)}
            onKeyDown={(e) => {
              if (e.key !== "Enter") return;
              e.preventDefault();
              if (resultados[0]) agregar(resultados[0].usuario_id);
            }}
          />
          {q.trim() && (
            <ul className="rounded-md border text-sm shadow-sm">
              {resultados.map((p) => (
                <li key={p.usuario_id}>
                  <button
                    type="button"
                    onClick={() => agregar(p.usuario_id)}
                    className="w-full px-3 py-1.5 text-left hover:bg-accent"
                  >
                    {p.nombre}
                    {p.cargo && (
                      <span className="text-muted-foreground">
                        {" "}
                        · {p.cargo}
                      </span>
                    )}
                  </button>
                </li>
              ))}
              {resultados.length === 0 && (
                <li className="px-3 py-1.5 text-muted-foreground">
                  Nadie coincide con la búsqueda.
                </li>
              )}
            </ul>
          )}
        </>
      )}
    </Campo>
  );
}

function fechaLarga(dia: string): string {
  return new Date(`${dia}T00:00:00Z`).toLocaleDateString("es-CO", {
    timeZone: "UTC",
    weekday: "long",
    day: "numeric",
    month: "long",
    year: "numeric",
  });
}

export function ReunionFormulario({
  id,
  valores,
  tipos,
  procesos,
  directorio,
  festivos,
  convocanteId,
  calendar,
}: {
  /** Reunión que se modifica; sin él, se programa una nueva. */
  id?: string;
  valores: ValoresReunion;
  tipos: Opcion[];
  procesos: Opcion[];
  directorio: PersonaDirectorio[];
  festivos: string[];
  convocanteId: string;
  /** Google Calendar está conectado. */
  calendar: boolean;
}) {
  const router = useRouter();
  const { pendiente, ejecutar } = useAccionReunion();
  const [guardada, setGuardada] = useState(false);
  const [v, setV] = useState(valores);
  const [frecuencia, setFrecuencia] = useState<Frecuencia | "">("");
  const [hasta, setHasta] = useState("");
  // Fechas de la serie que la persona cambió respecto a lo propuesto.
  const [cambiadas, setCambiadas] = useState<Record<string, boolean>>({});

  const poner = <K extends keyof ValoresReunion>(k: K, x: ValoresReunion[K]) =>
    setV((p) => ({ ...p, [k]: x }));
  const festivo = new Set(festivos);
  const serie = frecuencia ? fechasSerie(v.fecha, frecuencia, hasta) : [];
  const incluida = (d: string) => cambiadas[d] ?? !festivo.has(d);
  const fechas = frecuencia ? serie.filter(incluida) : [v.fecha];
  const fijos = [convocanteId, v.encargado_id].filter(Boolean);
  const nombres = new Map(directorio.map((p) => [p.usuario_id, p.nombre]));

  const moverPunto = (i: number, j: number) => {
    const o = [...v.orden_dia];
    [o[i], o[j]] = [o[j], o[i]];
    poner("orden_dia", o);
  };
  const ponerExterno = (i: number, cambio: Partial<Externo>) =>
    poner(
      "externos",
      v.externos.map((e, n) => (n === i ? { ...e, ...cambio } : e)),
    );

  return (
    <form
      className="flex flex-col gap-6"
      onSubmit={(e) => {
        e.preventDefault();
        const { fecha: _fecha, externos, invitados, convocados, ...resto } = v;
        void _fecha;
        ejecutar(
          () =>
            guardarReunion(id ?? null, {
              ...resto,
              fechas,
              convocados: convocados.filter((u) => !fijos.includes(u)),
              invitados: [
                ...invitados
                  .filter((u) => !fijos.includes(u))
                  .map((usuario_id) => ({ usuario_id })),
                ...externos.filter((x) => x.nombre.trim()),
              ],
            }),
          (r) => {
            setGuardada(true);
            router.push(
              fechas.length > 1 ? "/reuniones" : `/reuniones/${r.id}`,
            );
          },
        );
      }}
    >
      <div className="grid gap-4 sm:grid-cols-2">
        <Campo etiqueta="Tipo de reunión">
          {(x) => (
            <select
              id={x}
              required
              className={SELECT}
              value={v.tipo_id}
              onChange={(e) => poner("tipo_id", e.target.value)}
            >
              <option value="">Elegir…</option>
              {tipos.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.nombre}
                </option>
              ))}
            </select>
          )}
        </Campo>
        <Campo etiqueta="Proceso que convoca">
          {(x) => (
            <select
              id={x}
              required
              className={SELECT}
              value={v.unidad_id}
              onChange={(e) => poner("unidad_id", e.target.value)}
            >
              <option value="">Elegir…</option>
              {procesos.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.nombre}
                </option>
              ))}
            </select>
          )}
        </Campo>
        <div className="sm:col-span-2">
          <Campo
            etiqueta="Asunto"
            nota="Lo ve toda la institución en la programación."
          >
            {(x) => (
              <Input
                id={x}
                required
                maxLength={300}
                value={v.asunto}
                onChange={(e) => poner("asunto", e.target.value)}
              />
            )}
          </Campo>
        </div>
      </div>

      <div className="grid gap-4 sm:grid-cols-3">
        <Campo etiqueta="Fecha">
          {(x) => (
            <Input
              id={x}
              type="date"
              required
              value={v.fecha}
              onChange={(e) => poner("fecha", e.target.value)}
            />
          )}
        </Campo>
        <Campo etiqueta="Hora de inicio">
          {(x) => (
            <Input
              id={x}
              type="time"
              required
              value={v.hora_inicio}
              onChange={(e) => poner("hora_inicio", e.target.value)}
            />
          )}
        </Campo>
        <Campo etiqueta="Hora de finalización">
          {(x) => (
            <Input
              id={x}
              type="time"
              required
              min={v.hora_inicio}
              value={v.hora_fin}
              onChange={(e) => poner("hora_fin", e.target.value)}
            />
          )}
        </Campo>
        {!id && (
          <Campo etiqueta="Repetición">
            {(x) => (
              <select
                id={x}
                className={SELECT}
                value={frecuencia}
                onChange={(e) =>
                  setFrecuencia(e.target.value as Frecuencia | "")
                }
              >
                <option value="">No se repite</option>
                <option value="semanal">Cada semana</option>
                <option value="quincenal">Cada dos semanas</option>
                <option value="mensual">
                  Cada mes, el mismo día de la semana
                </option>
              </select>
            )}
          </Campo>
        )}
        {frecuencia && (
          <Campo etiqueta="Repetir hasta">
            {(x) => (
              <Input
                id={x}
                type="date"
                required
                min={v.fecha}
                value={hasta}
                onChange={(e) => setHasta(e.target.value)}
              />
            )}
          </Campo>
        )}
      </div>
      {serie.length > 0 && (
        <fieldset className="rounded-md border p-3">
          <legend className="px-1 text-sm font-medium">
            Se programarán {fechas.length} reuniones
          </legend>
          <div className="grid gap-1 text-sm sm:grid-cols-2">
            {serie.map((d) => (
              <label key={d} className="flex items-center gap-2">
                <input
                  type="checkbox"
                  checked={incluida(d)}
                  onChange={(e) =>
                    setCambiadas({ ...cambiadas, [d]: e.target.checked })
                  }
                />
                <span>
                  {fechaLarga(d)}
                  {festivo.has(d) && (
                    <strong className="text-destructive"> · festivo</strong>
                  )}
                </span>
              </label>
            ))}
          </div>
          {serie.length === MAX_REPETICIONES && (
            <p className="mt-2 text-xs text-muted-foreground">
              Máximo {MAX_REPETICIONES} fechas por serie.
            </p>
          )}
        </fieldset>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        <Campo etiqueta="Modalidad">
          {(x) => (
            <select
              id={x}
              className={SELECT}
              value={v.modalidad}
              onChange={(e) =>
                poner("modalidad", e.target.value as ModalidadReunion)
              }
            >
              {Object.entries(MODALIDAD_LABELS).map(([k, n]) => (
                <option key={k} value={k}>
                  {n}
                </option>
              ))}
            </select>
          )}
        </Campo>
        {v.modalidad !== "virtual" && (
          <Campo etiqueta="Lugar">
            {(x) => (
              <Input
                id={x}
                required
                value={v.lugar}
                onChange={(e) => poner("lugar", e.target.value)}
              />
            )}
          </Campo>
        )}
        {v.modalidad !== "presencial" && (
          <Campo
            etiqueta="Enlace para conectarse"
            nota={
              calendar
                ? "Déjalo vacío para crear uno de Meet automáticamente."
                : "Google Calendar aún no está conectado: pega aquí el enlace de Meet."
            }
          >
            {(x) => (
              <Input
                id={x}
                type="url"
                placeholder="https://meet.google.com/…"
                value={v.enlace}
                onChange={(e) => poner("enlace", e.target.value)}
              />
            )}
          </Campo>
        )}
      </div>

      <div className="grid items-start gap-4 sm:grid-cols-2">
        <div className="sm:col-span-2">
          <Campo etiqueta="Encargado del acta">
            {(x) => (
              <select
                id={x}
                required
                className={SELECT}
                value={v.encargado_id}
                onChange={(e) => poner("encargado_id", e.target.value)}
              >
                <option value="">Elegir…</option>
                {directorio
                  .filter(
                    (p) => p.puede_redactar || p.usuario_id === v.encargado_id,
                  )
                  .map((p) => (
                    <option key={p.usuario_id} value={p.usuario_id}>
                      {p.nombre}
                    </option>
                  ))}
              </select>
            )}
          </Campo>
        </div>
        <Personas
          etiqueta="Convocados"
          nota={`Deben estar en la reunión y aprueban el acta. Siempre se incluye a ${[
            ...new Set(fijos),
          ]
            .map((u) => nombres.get(u) ?? "quien convoca")
            .join(" y a ")}.`}
          directorio={directorio}
          elegidas={v.convocados.filter((u) => !fijos.includes(u))}
          excluidas={[...fijos, ...v.invitados]}
          onCambio={(x) => poner("convocados", x)}
        />
        <div className="flex flex-col gap-3">
          <Personas
            etiqueta="Invitados"
            nota="Pueden faltar y no aprueban el acta."
            directorio={directorio}
            elegidas={v.invitados.filter((u) => !fijos.includes(u))}
            excluidas={[...fijos, ...v.convocados]}
            onCambio={(x) => poner("invitados", x)}
          />
          {v.externos.map((x, i) => (
            <div
              key={i}
              className="grid grid-cols-[1fr_auto] gap-2 rounded-md border p-2"
            >
              <Input
                aria-label="Nombre del invitado externo"
                placeholder="Nombre"
                required
                value={x.nombre}
                onChange={(e) => ponerExterno(i, { nombre: e.target.value })}
              />
              <Button
                type="button"
                size="icon"
                variant="ghost"
                aria-label="Quitar invitado externo"
                onClick={() =>
                  poner(
                    "externos",
                    v.externos.filter((_, n) => n !== i),
                  )
                }
              >
                <X className="size-4" />
              </Button>
              <Input
                aria-label="Cargo o entidad del invitado externo"
                placeholder="Cargo o entidad"
                value={x.cargo}
                onChange={(e) => ponerExterno(i, { cargo: e.target.value })}
              />
              <Input
                aria-label="Correo del invitado externo"
                type="email"
                placeholder="Correo"
                className="col-span-2"
                value={x.email}
                onChange={(e) => ponerExterno(i, { email: e.target.value })}
              />
            </div>
          ))}
          <div>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() =>
                poner("externos", [
                  ...v.externos,
                  { nombre: "", cargo: "", email: "" },
                ])
              }
            >
              <Plus className="size-4" />
              Invitado externo
            </Button>
          </div>
        </div>
      </div>

      <fieldset className="flex flex-col gap-2">
        <legend className="mb-1 text-sm font-medium">Orden del día</legend>
        <p className="text-xs text-muted-foreground">
          El llamado a lista y las proposiciones y varios se agregan solos.
        </p>
        {v.orden_dia.map((p, i) => (
          <div key={i} className="flex items-center gap-1">
            <Input
              aria-label={`Punto ${i + 1}`}
              required={i === 0}
              maxLength={500}
              value={p}
              onChange={(e) =>
                poner(
                  "orden_dia",
                  v.orden_dia.map((x, n) => (n === i ? e.target.value : x)),
                )
              }
            />
            <Button
              type="button"
              size="icon"
              variant="ghost"
              aria-label={`Subir el punto ${i + 1}`}
              disabled={i === 0}
              onClick={() => moverPunto(i, i - 1)}
            >
              <ArrowUp className="size-4" />
            </Button>
            <Button
              type="button"
              size="icon"
              variant="ghost"
              aria-label={`Bajar el punto ${i + 1}`}
              disabled={i === v.orden_dia.length - 1}
              onClick={() => moverPunto(i, i + 1)}
            >
              <ArrowDown className="size-4" />
            </Button>
            <Button
              type="button"
              size="icon"
              variant="ghost"
              aria-label={`Quitar el punto ${i + 1}`}
              disabled={v.orden_dia.length === 1}
              onClick={() =>
                poner(
                  "orden_dia",
                  v.orden_dia.filter((_, n) => n !== i),
                )
              }
            >
              <X className="size-4" />
            </Button>
          </div>
        ))}
        <div>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            onClick={() => poner("orden_dia", [...v.orden_dia, ""])}
          >
            <Plus className="size-4" />
            Agregar punto
          </Button>
        </div>
      </fieldset>

      <div>
        {/* Guardada, sigue inactivo: un segundo clic la duplicaría. */}
        <Button
          type="submit"
          disabled={pendiente || guardada || fechas.length === 0}
        >
          {pendiente
            ? "Guardando…"
            : id
              ? "Guardar cambios"
              : "Programar y convocar"}
        </Button>
      </div>
    </form>
  );
}

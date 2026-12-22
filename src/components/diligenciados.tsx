import { ExternalLink, PenLine } from "lucide-react";
import {
  ESTADO_REGISTRO_LABELS,
  ESTADO_SOLICITUD_LABELS,
  labelDe,
  type CampoFormulario,
} from "@/lib/tipos";
import type { RegistroDeDocumento } from "@/services/registros";
import type { FlujoRegistro } from "@/services/aprobaciones-registros";
import {
  DecidirAprobacion,
  EnviarAprobacion,
} from "@/components/aprobacion-controles";

const fecha = (iso: string) =>
  new Date(iso).toLocaleString("es-CO", {
    dateStyle: "medium",
    timeStyle: "short",
  });

/** Estado del flujo, pasos y firmas de un registro (spec 009). */
function Flujo({ flujo, miId }: { flujo: FlujoRegistro; miId: string | null }) {
  const enTurno = flujo.pasos.find((p) => p.orden === flujo.paso_actual);
  return (
    <div className="flex flex-col gap-2 rounded-md border p-3">
      <span className="text-xs font-medium">
        Aprobación: {ESTADO_SOLICITUD_LABELS[flujo.estado]}
      </span>
      <ol className="flex flex-col gap-1 text-xs">
        {flujo.pasos.map((p) => {
          const firma = flujo.firmas.find((f) => f.paso_id === p.id);
          return (
            <li key={p.id} className="flex flex-col">
              <span>
                {p.orden}. {p.aprobador} —{" "}
                {p.estado === "aprobado"
                  ? "aprobó"
                  : p.estado === "rechazado"
                    ? "rechazó"
                    : flujo.estado === "en_curso" &&
                        p.orden === flujo.paso_actual
                      ? "en turno"
                      : "pendiente"}
                {p.decidido_en && ` · ${fecha(p.decidido_en)}`}
                {p.comentario && ` · «${p.comentario}»`}
              </span>
              {firma && (
                <span className="flex items-center gap-1 text-muted-foreground">
                  <PenLine className="size-3" />
                  Firma {firma.tipo_firma} · {firma.firmante_nombre} (
                  {firma.rol}){firma.ip && ` · IP ${firma.ip}`} · SHA-256{" "}
                  <code title={firma.hash_sha256}>
                    {firma.hash_sha256.slice(0, 12)}…
                  </code>
                </span>
              )}
            </li>
          );
        })}
      </ol>
      {flujo.estado === "en_curso" && enTurno && miId && (
        <MiTurno flujo={flujo} miId={miId} />
      )}
    </div>
  );
}

function MiTurno({ flujo, miId }: { flujo: FlujoRegistro; miId: string }) {
  const paso = flujo.pasos.find((p) => p.orden === flujo.paso_actual);
  if (!paso || paso.aprobador_id !== miId) return null;
  return <DecidirAprobacion solicitudId={flujo.id} />;
}

function valorLegible(v: unknown): string {
  if (v === null || v === undefined || v === "") return "—";
  if (typeof v === "boolean") return v ? "Sí" : "No";
  return String(v);
}

/** Lo diligenciado o adjuntado en un documento: quién, cuándo y qué. */
export function Diligenciados({
  registros,
  campos,
  flujos,
  usuarios,
  miId,
  esAdmin,
}: {
  registros: RegistroDeDocumento[];
  campos: CampoFormulario[];
  flujos: Map<string, FlujoRegistro>;
  usuarios: { id: string; nombre: string }[];
  miId: string | null;
  esAdmin: boolean;
}) {
  if (registros.length === 0) {
    return (
      <p className="text-sm text-muted-foreground">
        Todavía nadie ha diligenciado este documento.
      </p>
    );
  }

  return (
    <ul className="divide-y">
      {registros.map((r) => (
        <li key={r.id} className="flex flex-col gap-2 py-3 text-sm">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <span>
              <span className="font-medium">
                {r.cargado_por_nombre ?? "Usuario"}
              </span>
              <span className="text-muted-foreground">
                {" · "}
                {new Date(r.creado_en).toLocaleString("es-CO", {
                  dateStyle: "medium",
                  timeStyle: "short",
                })}
              </span>
            </span>
            <span className="rounded-full bg-muted px-2 py-0.5 text-xs font-medium text-muted-foreground">
              {labelDe(ESTADO_REGISTRO_LABELS, r.estado)}
            </span>
          </div>

          {r.drive_enlace ? (
            <a
              href={`/registros/archivo/${r.id}`}
              target="_blank"
              rel="noreferrer"
              className="flex items-center gap-1 text-primary hover:underline"
            >
              <ExternalLink className="size-4" />
              {r.archivo_nombre ?? "Ver archivo"}
            </a>
          ) : campos.length > 0 ? (
            <details>
              <summary className="cursor-pointer text-primary">
                Ver respuestas
              </summary>
              <dl className="mt-2 grid gap-x-4 gap-y-1 sm:grid-cols-[12rem_1fr]">
                {campos.map((c) => (
                  <div key={c.id} className="contents">
                    <dt className="text-muted-foreground">{c.etiqueta}</dt>
                    <dd>{valorLegible(r.datos_formulario[c.id])}</dd>
                  </div>
                ))}
              </dl>
            </details>
          ) : null}

          {(() => {
            const flujo = flujos.get(r.id);
            const puedeEnviar =
              (r.usuario_id === miId || esAdmin) &&
              r.estado !== "anulado" &&
              (!flujo || flujo.estado === "rechazada");
            return (
              <>
                {flujo && <Flujo flujo={flujo} miId={miId} />}
                {puedeEnviar && (
                  <div>
                    <EnviarAprobacion
                      registroId={r.id}
                      usuarios={usuarios.filter((u) => u.id !== r.usuario_id)}
                    />
                  </div>
                )}
              </>
            );
          })()}
        </li>
      ))}
    </ul>
  );
}

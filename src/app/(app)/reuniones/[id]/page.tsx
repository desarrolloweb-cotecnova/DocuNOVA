import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import {
  AlertTriangle,
  CheckCircle2,
  PenLine,
  Printer,
  Video,
} from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { calendarConfigurado } from "@/lib/calendar";
import { diaISO, fechaHora } from "@/lib/fechas";
import { createClient } from "@/lib/supabase/server";
import {
  ESTADO_REUNION_LABELS,
  MODALIDAD_LABELS,
  asistenciaTexto,
  debeAprobar,
  hora12,
  horaCorta,
  numeroActa,
} from "@/lib/reuniones";
import {
  getAprobaciones,
  getReunion,
  getSeguimiento,
  puedeGestionarReunion,
} from "@/services/reuniones";
import { ActaDocumento } from "@/components/acta-documento";
import {
  BotonReunion,
  CancelarReunion,
  RegistrarAsistencia,
  ResponderCambio,
  ResponderReunion,
  RevisarActa,
} from "@/components/reunion-acciones";
import { Volver } from "@/components/volver";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

export const metadata: Metadata = { title: `Reunión — ${APP_NAME}` };

function Seccion({
  titulo,
  children,
}: {
  titulo: string;
  children: React.ReactNode;
}) {
  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">{titulo}</CardTitle>
      </CardHeader>
      <CardContent>{children}</CardContent>
    </Card>
  );
}

function Dato({ k, children }: { k: string; children: React.ReactNode }) {
  return (
    <div>
      <dt className="text-xs text-muted-foreground">{k}</dt>
      <dd>{children}</dd>
    </div>
  );
}

export default async function ReunionPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const supabase = await createClient();
  const [
    d,
    gestiona,
    seguimiento,
    {
      data: { user },
    },
  ] = await Promise.all([
    getReunion(id),
    puedeGestionarReunion(id),
    getSeguimiento(id),
    supabase.auth.getUser(),
  ]);
  if (!d) notFound();
  const { r, acta, participantes } = d;
  const aprobaciones = acta ? await getAprobaciones(id, acta.ronda) : [];
  const yo = participantes.find((p) => p.usuario_id === user?.id);
  const aprobo = new Set(aprobaciones.map((a) => a.usuario_id));
  const faltan = participantes.filter(
    (p) => debeAprobar(p) && !aprobo.has(p.usuario_id ?? ""),
  );
  const programada = r.estado === "programada";
  const esElDia = diaISO(new Date(r.inicio)) <= diaISO(new Date());
  const conActa = r.estado === "en_revision" || r.estado === "aprobada";
  const { excusas, observaciones, bitacora } = seguimiento;

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-4">
      <Volver href="/reuniones" />

      <Card>
        <CardHeader>
          <span className="text-xs font-medium text-primary">
            {ESTADO_REUNION_LABELS[r.estado]}
            {numeroActa(r) && ` · Acta ${numeroActa(r)}`}
          </span>
          <CardTitle className="text-xl leading-tight">{r.asunto}</CardTitle>
          <p className="text-sm text-muted-foreground">
            {r.tipo_nombre} · {r.unidad_nombre}
          </p>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          {r.estado === "cancelada" && (
            <p className="text-sm text-destructive">
              Cancelada: {r.cancelacion_motivo}
            </p>
          )}
          <dl className="grid gap-3 text-sm sm:grid-cols-2">
            <Dato k="Fecha">{fechaHora(r.inicio, { dateStyle: "full" })}</Dato>
            <Dato k="Hora">
              {hora12(horaCorta(r.inicio))} a {hora12(horaCorta(r.fin))}
            </Dato>
            <Dato k="Modalidad">{MODALIDAD_LABELS[r.modalidad]}</Dato>
            {r.lugar && <Dato k="Lugar">{r.lugar}</Dato>}
            <Dato k="Convoca">{r.convocante_nombre}</Dato>
            <Dato k="Encargado del acta">{r.encargado_nombre}</Dato>
          </dl>
          {programada && acta?.enlace_virtual && (
            <div>
              <Button asChild size="sm">
                <a
                  href={acta.enlace_virtual}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <Video className="size-4" />
                  {acta.enlace_virtual.startsWith("https://meet.google.com/")
                    ? "Entrar a Meet"
                    : "Entrar a la reunión"}
                </a>
              </Button>
            </div>
          )}

          {gestiona && (programada || r.calendar_error) && (
            <div className="flex flex-col gap-3 border-t pt-4">
              <div className="flex flex-wrap gap-2">
                {programada && (
                  <>
                    <Button asChild size="sm" variant="outline">
                      <Link href={`/reuniones/${id}/editar`}>Modificar</Link>
                    </Button>
                    <BotonReunion id={id} accion="recordar">
                      Enviar recordatorio
                    </BotonReunion>
                  </>
                )}
                {calendarConfigurado() && (
                  <BotonReunion id={id} accion="sincronizar">
                    {r.estado === "cancelada"
                      ? "Retirar de Calendar"
                      : "Sincronizar con Calendar"}
                  </BotonReunion>
                )}
              </div>
              {r.calendar_error ? (
                <p className="flex items-start gap-1.5 text-sm text-destructive">
                  <AlertTriangle className="mt-0.5 size-4 shrink-0" />
                  Google Calendar respondió: {r.calendar_error}
                </p>
              ) : r.calendar_en ? (
                <p className="flex items-center gap-1.5 text-sm text-muted-foreground">
                  <CheckCircle2 className="size-4 text-primary" />
                  Sincronizada con Google Calendar el{" "}
                  {fechaHora(r.calendar_en, {
                    dateStyle: "short",
                    timeStyle: "short",
                  })}
                </p>
              ) : (
                <p className="text-sm text-muted-foreground">
                  {calendarConfigurado()
                    ? "Aún no está en Google Calendar."
                    : "Google Calendar no está conectado: la reunión solo se ve en DocuNOVA."}
                </p>
              )}
              {programada && (
                <CancelarReunion id={id} enSerie={!!r.repeticion_id} />
              )}
            </div>
          )}
        </CardContent>
      </Card>

      {!acta && (
        <p className="text-sm text-muted-foreground">
          El orden del día, los participantes y el acta solo los ven quienes
          participan en la reunión.
        </p>
      )}

      {yo &&
        (programada || (r.estado === "en_acta" && yo.asistio === false)) && (
          <Seccion titulo="Mi asistencia">
            <ResponderReunion
              id={id}
              respuesta={yo.respuesta}
              motivoObligatorio={yo.clase === "convocado"}
              motivoInicial={excusas[yo.usuario_id!] ?? ""}
              puedeConfirmar={programada}
            />
          </Seccion>
        )}

      {acta && !conActa && (
        <Seccion titulo="Orden del día">
          <ol className="list-decimal pl-5 text-sm">
            <li>Llamado a lista y verificación del quorum</li>
            <li>
              Desarrollo de la reunión
              <ol className="list-[lower-alpha] pl-5">
                {acta.orden_dia.map((p, i) => (
                  <li key={i}>{p}</li>
                ))}
              </ol>
            </li>
            <li>Proposiciones y varios</li>
          </ol>
        </Seccion>
      )}

      {acta && (
        <Seccion titulo={`Participantes (${participantes.length})`}>
          <ul className="divide-y text-sm">
            {participantes.map((p) => (
              <li key={p.id} className="flex flex-wrap gap-x-4 py-2">
                <span className="min-w-0 flex-1">
                  {p.nombre}
                  <span className="text-muted-foreground">
                    {p.cargo && ` · ${p.cargo}`}
                    {p.clase === "invitado" && " · Invitado"}
                  </span>
                </span>
                <span className="text-muted-foreground">
                  {asistenciaTexto(p)}
                </span>
                {p.usuario_id && excusas[p.usuario_id] && (
                  <span className="w-full text-xs text-muted-foreground">
                    Motivo: {excusas[p.usuario_id]}
                  </span>
                )}
              </li>
            ))}
          </ul>
        </Seccion>
      )}

      {gestiona &&
        acta &&
        (programada || r.estado === "en_acta") &&
        esElDia && (
          <Seccion titulo="Asistencia">
            {programada && (
              <p className="mb-3 text-sm text-muted-foreground">
                Si falta alguien en la lista, agrégalo con «Modificar» antes de
                registrar la asistencia.
              </p>
            )}
            <RegistrarAsistencia
              id={id}
              participantes={participantes}
              yaRegistrada={!programada}
            />
          </Seccion>
        )}

      {acta && r.estado === "en_acta" && (
        <Seccion titulo="Acta">
          {gestiona ? (
            <div className="flex flex-wrap gap-2">
              <Button asChild size="sm">
                <Link href={`/reuniones/${id}/acta`}>
                  <PenLine className="size-4" />
                  {acta.guardada ? "Continuar el acta" : "Redactar el acta"}
                </Link>
              </Button>
              {acta.guardada && (
                <Button asChild size="sm" variant="outline">
                  <a href={`/reuniones/imprimir/${id}`} target="_blank">
                    Ver borrador
                  </a>
                </Button>
              )}
            </div>
          ) : (
            <p className="text-sm text-muted-foreground">
              {r.encargado_nombre} está redactando el acta. Te avisaremos cuando
              esté lista para revisión.
            </p>
          )}
        </Seccion>
      )}

      {acta && conActa && (
        <>
          <div className="flex flex-wrap items-center gap-2">
            <Button asChild size="sm" variant="outline">
              <a href={`/reuniones/imprimir/${id}`} target="_blank">
                <Printer className="size-4" />
                Imprimir o guardar como PDF
              </a>
            </Button>
            {gestiona && r.estado === "en_revision" && (
              <>
                <BotonReunion id={id} accion="recordar">
                  Recordar a quienes faltan ({faltan.length})
                </BotonReunion>
                <BotonReunion
                  id={id}
                  accion="retomar"
                  confirmar="¿Retomar el acta para corregirla? Todos tendrán que aprobarla de nuevo."
                >
                  Retomar para corregir
                </BotonReunion>
              </>
            )}
          </div>
          <div className="overflow-x-auto rounded-xl border bg-white p-4 sm:p-8">
            <ActaDocumento
              r={r}
              acta={acta.contenido}
              participantes={participantes}
              aprobaciones={aprobaciones}
              sha256={acta.sha256}
            />
          </div>
        </>
      )}

      {r.estado === "en_revision" && yo && acta?.sha256 && (
        <Seccion titulo="Mi revisión">
          {aprobo.has(yo.usuario_id!) && (
            <p className="mb-3 flex items-center gap-1.5 text-sm text-primary">
              <CheckCircle2 className="size-4" />
              Ya aprobaste esta acta.
            </p>
          )}
          <RevisarActa
            id={id}
            sha256={acta.sha256}
            puedeAprobar={debeAprobar(yo) && !aprobo.has(yo.usuario_id!)}
          />
        </Seccion>
      )}

      {observaciones.length > 0 && (
        <Seccion titulo={`Cambios propuestos (${observaciones.length})`}>
          <ul className="divide-y text-sm">
            {observaciones.map((o) => (
              <li key={o.id} className="py-3">
                <p>
                  <strong>{o.autor_nombre}</strong>{" "}
                  <span className="text-xs text-muted-foreground">
                    {fechaHora(o.creado_en, {
                      dateStyle: "short",
                      timeStyle: "short",
                    })}{" "}
                    · revisión {o.ronda}
                  </span>
                </p>
                <p className="whitespace-pre-wrap">{o.texto}</p>
                {o.aceptada !== null ? (
                  <p className="mt-1 text-muted-foreground">
                    {o.aceptada ? "Aceptado" : "No aceptado"}
                    {o.respuesta && `: ${o.respuesta}`}
                  </p>
                ) : gestiona && r.estado !== "aprobada" ? (
                  <ResponderCambio observacion={o.id} />
                ) : (
                  <p className="mt-1 text-muted-foreground">Sin responder</p>
                )}
              </li>
            ))}
          </ul>
        </Seccion>
      )}

      {bitacora.length > 0 && (
        <details className="rounded-xl border bg-card px-6 py-4 text-sm">
          <summary className="cursor-pointer font-semibold">Historial</summary>
          <ul className="mt-3 divide-y">
            {bitacora.map((b) => (
              <li key={b.id} className="flex flex-wrap gap-x-3 py-2">
                <span className="min-w-0 flex-1">
                  {b.actor_nombre}: {b.accion}
                  {b.detalle && (
                    <span className="text-muted-foreground">
                      {" "}
                      — {b.detalle}
                    </span>
                  )}
                </span>
                <span className="text-xs text-muted-foreground">
                  {fechaHora(b.creado_en, {
                    dateStyle: "short",
                    timeStyle: "short",
                  })}
                </span>
              </li>
            ))}
          </ul>
        </details>
      )}
    </div>
  );
}

import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ArrowLeft, FileText, Reply } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { diaISO, fechaHora } from "@/lib/fechas";
import {
  ACCION_LABELS,
  ESTADO_CORRESPONDENCIA_LABELS,
  FORMATO_LABELS,
  MEDIO_LABELS,
  SENTIDO_LABELS,
  TEXTO_CITA,
  TIPO_CORRESPONDENCIA_LABELS,
  TIPO_PARTICIPANTE_LABELS,
  estadoEntrega,
  fechaDia,
  situacionPlazo,
  type TipoParticipante,
} from "@/lib/correspondencia";
import {
  esVentanilla,
  getCorrespondencia,
  getLimitesPlazo,
  listAprobadoresCorrespondencia,
  listPlazos,
  listResponsablesIds,
  puedeGestionar,
  recibeCorrespondencia,
  type Vinculada,
} from "@/services/correspondencia";
import { listAprobadores } from "@/services/aprobaciones-registros";
import { getPerfilActual } from "@/services/perfiles";
import { listOficinas } from "@/services/oficinas";
import { listSeriesPorOficina } from "@/services/series";
import {
  DecidirAprobacion,
  EnviarAprobacion,
} from "@/components/aprobacion-controles";
import {
  Campo,
  CampoMedio,
  CampoSelect,
  CampoSerie,
  CampoTexto,
  CampoTipo,
  CamposProyecto,
  CamposRecibida,
} from "@/components/correspondencia-campos";
import {
  CamposReparto,
  FormAccion,
} from "@/components/correspondencia-formularios";
import { CopiarRadicado } from "@/components/copiar-radicado";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import {
  anular,
  cerrar,
  clasificar,
  corregir,
  decidirCorrespondencia,
  enviarCorrespondencia,
  enviarSalida,
  guardarProyecto,
  marcarRecibido,
  repartir,
} from "../actions";

export const metadata: Metadata = {
  title: `Comunicación — ${APP_NAME}`,
};

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

export default async function ComunicacionPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const datos = UUID.test(id) ? await getCorrespondencia(id) : null;
  if (!datos) notFound();
  const {
    c,
    pasos,
    bitacora,
    origen,
    respuesta,
    cita,
    citadaPor,
    adjuntos,
    destino,
    envia,
  } = datos;

  const [ventanilla, recibe, gestiona, perfil, limites] = await Promise.all([
    esVentanilla(),
    recibeCorrespondencia(id),
    puedeGestionar(id),
    getPerfilActual(),
    getLimitesPlazo(),
  ]);

  const abierta = c.estado === "radicada" || c.estado === "en_tramite";
  const editable =
    gestiona && (c.estado === "proyectada" || c.estado === "devuelta");
  const puedeEnviar =
    gestiona && (c.estado === "proyectada" || c.estado === "aprobada");
  const puedeRepartir =
    c.estado === "radicada" ? recibe : c.estado === "en_tramite" && gestiona;
  const puedeAnular =
    (c.es_proyecto ? gestiona : ventanilla) &&
    !["cerrada", "enviada", "anulada"].includes(c.estado) &&
    !respuesta;
  const puedeCorregir = recibe && abierta && !c.es_proyecto;
  const miTurno =
    c.estado === "en_aprobacion" &&
    pasos.some(
      (p) =>
        p.ronda === c.ronda &&
        p.orden === c.paso_actual &&
        p.aprobador_id === perfil?.usuario_id,
    );

  const [oficinas, responsables, usuarios, aprobadores, plazos, series] =
    await Promise.all([
      puedeRepartir || puedeCorregir ? listOficinas() : [],
      puedeRepartir ? listResponsablesIds() : ({} as Record<string, string[]>),
      puedeRepartir ? listAprobadores() : [],
      editable ? listAprobadoresCorrespondencia() : [],
      ventanilla && abierta ? listPlazos() : [],
      c.oficina_id && ((ventanilla && abierta) || editable)
        ? listSeriesPorOficina(c.oficina_id)
        : [],
    ]);

  // Sin repartir se propone la dependencia a la que viene dirigida.
  const oficinaPropuesta = c.oficina_id ?? c.destino_oficina_id ?? "";
  const responsablePropuesto =
    c.responsable_id ??
    responsables[oficinaPropuesta]?.find((r) =>
      usuarios.some((u) => u.id === r),
    ) ??
    "";

  const plazo = situacionPlazo(c, limites.hoy, limites.limite);
  const idOculto = <input type="hidden" name="id" value={c.id} />;

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-6">
      <Link
        href="/correspondencia"
        className="flex items-center gap-1.5 text-sm text-muted-foreground hover:text-foreground"
      >
        <ArrowLeft className="size-4" />
        Volver a la bandeja
      </Link>

      <Card>
        <CardHeader>
          <p className="text-sm text-muted-foreground">
            {SENTIDO_LABELS[c.sentido]} ·{" "}
            {ESTADO_CORRESPONDENCIA_LABELS[c.estado]}
          </p>
          <CardTitle className="text-xl">
            {c.radicado ?? "Sin radicar"}
          </CardTitle>
          <p>{c.asunto}</p>
          {c.radicado && (
            <div className="flex flex-wrap gap-2 pt-2">
              <CopiarRadicado radicado={c.radicado} />
            </div>
          )}
          {c.sentido === "salida" && c.radicado && editable && (
            <p className="text-sm text-muted-foreground">
              Inclúyelo en tu documento o correo junto con el texto: «
              {TEXTO_CITA}».
            </p>
          )}
        </CardHeader>
        <CardContent className="flex flex-col gap-5">
          <dl className="grid gap-x-6 gap-y-3 text-sm sm:grid-cols-2">
            <Dato etiqueta="Remitente">
              {c.remitente}
              <Identidad
                tipo={c.remitente_tipo}
                documento={c.remitente_documento}
              />
            </Dato>
            <Dato etiqueta="Destinatario">
              {c.destinatario}
              <Identidad
                tipo={c.destinatario_tipo}
                documento={c.destinatario_documento}
              />
            </Dato>
            {envia && <Dato etiqueta="Oficina que envía">{envia}</Dato>}
            {destino && (
              <Dato etiqueta="Dependencia destinataria">{destino}</Dato>
            )}
            {c.contacto && <Dato etiqueta="Contacto">{c.contacto}</Dato>}
            {c.contacto_correo && (
              <Dato etiqueta="Correo">{c.contacto_correo}</Dato>
            )}
            {c.contacto_telefono && (
              <Dato etiqueta="Teléfono">{c.contacto_telefono}</Dato>
            )}
            {c.contacto_direccion && (
              <Dato etiqueta="Dirección">{c.contacto_direccion}</Dato>
            )}
            {c.recepcion_fecha && (
              <Dato etiqueta="Recibida el">
                {fechaDia(c.recepcion_fecha)} · {c.recepcion_nombre}
              </Dato>
            )}
            <Dato etiqueta="Tipo">{TIPO_CORRESPONDENCIA_LABELS[c.tipo]}</Dato>
            {c.radicado_en && (
              <Dato etiqueta="Radicada el">
                {fechaHora(c.radicado_en, {
                  dateStyle: "long",
                  timeStyle: "medium",
                })}
              </Dato>
            )}
            {c.estado === "enviada" && c.cerrado_en && (
              <Dato etiqueta="Enviada el">
                {fechaHora(c.cerrado_en, {
                  dateStyle: "long",
                  timeStyle: "short",
                })}
              </Dato>
            )}
            {c.medio && (
              <Dato
                etiqueta={
                  c.es_proyecto ? "Medio de envío" : "Medio de recepción"
                }
              >
                {MEDIO_LABELS[c.medio]}
              </Dato>
            )}
            {c.referencia && <Dato etiqueta="Referencia">{c.referencia}</Dato>}
            {c.formato && (
              <Dato etiqueta="Formato">{FORMATO_LABELS[c.formato]}</Dato>
            )}
            {adjuntos.length === 0 && <Dato etiqueta="Folios">{c.folios}</Dato>}
            {c.anexos && <Dato etiqueta="Anexos">{c.anexos}</Dato>}
            {c.oficinas && (
              <Dato etiqueta="Oficina y responsable">
                {c.oficinas.nombre} — {c.responsable_nombre}
              </Dato>
            )}
            {c.vence_en && (
              <Dato etiqueta="Vence">
                <span
                  className={
                    plazo === "vencida" ? "font-medium text-destructive" : ""
                  }
                >
                  {fechaDia(c.vence_en)}
                  {plazo === "vencida" && " (vencida)"}
                  {plazo === "por_vencer" && " (por vencer)"}
                </span>
                {c.correspondencia_plazos &&
                  ` · ${c.correspondencia_plazos.nombre}`}
              </Dato>
            )}
            {c.series && (
              <Dato etiqueta="Serie TRD">
                {c.series.codigo} · {c.series.nombre}
              </Dato>
            )}
            <Dato etiqueta="Radicada por">{c.creado_por_nombre}</Dato>
            {c.cierre_motivo && (
              <Dato
                etiqueta={
                  c.estado === "anulada" ? "Motivo de anulación" : "Cierre"
                }
              >
                {c.cierre_motivo}
              </Dato>
            )}
          </dl>
          {c.descripcion && (
            <p className="text-sm whitespace-pre-line">{c.descripcion}</p>
          )}
          {origen && <Vinculo titulo="Responde a" v={origen} />}
          {respuesta && <Vinculo titulo="Respuesta" v={respuesta} />}
          {cita ? (
            <Vinculo titulo="Responde a nuestro radicado" v={cita} />
          ) : (
            c.cita_radicado && (
              <p className="text-sm">
                Responde a nuestro radicado{" "}
                <span className="font-medium">{c.cita_radicado}</span>
              </p>
            )
          )}
          {citadaPor.map((v) => (
            <Vinculo key={v.id} titulo="Nos respondieron con" v={v} />
          ))}

          {adjuntos.length > 0 && (
            <div className="flex flex-col gap-2 border-t pt-4">
              <p className="text-xs text-muted-foreground">
                Archivos adjuntos. Los envió una persona externa: desconfía de
                enlaces o solicitudes de datos dentro de ellos.
              </p>
              <ul className="flex flex-col gap-1 text-sm">
                {adjuntos.map((a) => (
                  <li key={a.id}>
                    <a
                      href={`/correspondencia/${c.id}/adjuntos/${a.id}`}
                      target="_blank"
                      rel="noreferrer"
                      className="inline-flex items-center gap-1.5 break-all text-primary hover:underline"
                    >
                      <FileText className="size-4 shrink-0" />
                      {a.nombre}
                    </a>
                  </li>
                ))}
              </ul>
            </div>
          )}

          {c.drive_file_id && (
            <div className="border-t pt-4">
              <Button asChild size="sm" variant="outline">
                <a
                  href={`/correspondencia/${c.id}/soporte`}
                  target="_blank"
                  rel="noreferrer"
                >
                  <FileText className="size-4" />
                  Ver el PDF
                </a>
              </Button>
            </div>
          )}
        </CardContent>
      </Card>

      {miTurno && (
        <Seccion titulo="Tu decisión">
          <DecidirAprobacion
            solicitudId={c.id}
            accion={decidirCorrespondencia}
            firma={false}
          />
        </Seccion>
      )}

      {c.estado === "en_tramite" && gestiona && !respuesta && (
        <Seccion titulo="Respuesta">
          {/* Las internas de antes se responden por correo. */}
          {c.sentido === "entrada" && (
            <div>
              <Button asChild size="sm">
                <Link href={`/correspondencia/nueva?respuesta_a=${c.id}`}>
                  <Reply className="size-4" />
                  Radicar respuesta
                </Link>
              </Button>
            </div>
          )}
          <Desplegable titulo="No requiere respuesta">
            <FormAccion
              accion={cerrar}
              boton="Cerrar sin respuesta"
              variante="outline"
            >
              {idOculto}
              <CampoTexto nombre="motivo" etiqueta="Justificación" required />
            </FormAccion>
          </Desplegable>
        </Seccion>
      )}

      {editable && (
        <Seccion titulo="Preparar el envío">
          <p className="text-sm text-muted-foreground">
            {c.estado === "devuelta"
              ? "Corrige el documento y pide de nuevo la aprobación."
              : "Si el documento necesita un visto bueno, pide la aprobación (opcional). Queda registrado quién aprobó y cuándo."}
          </p>
          <div>
            <EnviarAprobacion
              registroId={c.id}
              usuarios={aprobadores.filter(
                (u) => u.id !== c.creado_por && u.id !== perfil?.usuario_id,
              )}
              enviar={enviarCorrespondencia}
            />
          </div>
          <Desplegable titulo="Corregir los datos">
            <FormAccion accion={guardarProyecto} boton="Guardar cambios">
              {idOculto}
              <CamposProyecto c={c} />
              <CampoSerie series={series} valor={c.serie_id} />
            </FormAccion>
          </Desplegable>
        </Seccion>
      )}

      {puedeEnviar && (
        <Seccion titulo="Registrar el envío">
          <p className="text-sm text-muted-foreground">
            Hazlo cuando el documento salga: por correo o entregado en
            recepción. Revisa que lleve el radicado
            {c.radicado && ` ${c.radicado}`}.
          </p>
          <FormAccion
            accion={enviarSalida}
            boton="Marcar como enviada"
            confirmar="El envío no se puede deshacer. ¿Continuar?"
          >
            {idOculto}
            <CampoMedio etiqueta="Medio de envío" />
          </FormAccion>
        </Seccion>
      )}

      {puedeRepartir && (
        <Seccion titulo={c.estado === "radicada" ? "Repartir" : "Reasignar"}>
          <FormAccion
            accion={repartir}
            boton={c.estado === "radicada" ? "Repartir" : "Reasignar"}
            variante={c.estado === "radicada" ? "default" : "outline"}
            limpiar
          >
            {idOculto}
            <CamposReparto
              key={`${oficinaPropuesta}-${responsablePropuesto}`}
              oficinas={oficinas
                .filter((o) => o.activo)
                .map((o) => ({
                  id: o.id,
                  nombre: `${o.codigo} · ${o.nombre}`,
                }))}
              usuarios={usuarios}
              responsables={responsables}
              oficinaInicial={oficinaPropuesta}
              responsableInicial={responsablePropuesto}
            />
            <Campo
              nombre="motivo"
              etiqueta={
                c.estado === "radicada"
                  ? "Observación (opcional)"
                  : "Motivo de la reasignación"
              }
              required={c.estado !== "radicada"}
            />
          </FormAccion>
        </Seccion>
      )}

      {ventanilla && abierta && (
        <Seccion titulo="Clasificación">
          <FormAccion
            accion={clasificar}
            boton="Guardar clasificación"
            variante="outline"
          >
            {idOculto}
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <CampoTipo valor={c.tipo} />
              <CampoSelect
                nombre="plazo_id"
                etiqueta="Plazo de respuesta"
                vacio="Sin plazo legal"
                valor={c.plazo_id}
                opciones={plazos
                  .filter((p) => p.activo || p.id === c.plazo_id)
                  .map((p) => ({
                    id: p.id,
                    nombre: `${p.nombre} (${p.dias_habiles} días hábiles)`,
                  }))}
              />
            </div>
            {c.oficina_id ? (
              <CampoSerie series={series} valor={c.serie_id} />
            ) : (
              <p className="text-xs text-muted-foreground">
                La serie de la TRD se elige después de repartir, según la
                oficina.
              </p>
            )}
          </FormAccion>
          {c.estado === "radicada" && (
            <Desplegable titulo="No requiere respuesta">
              <FormAccion
                accion={cerrar}
                boton="Cerrar sin respuesta"
                variante="outline"
              >
                {idOculto}
                <CampoTexto nombre="motivo" etiqueta="Justificación" required />
              </FormAccion>
            </Desplegable>
          )}
        </Seccion>
      )}

      {(estadoEntrega(c) ||
        (ventanilla &&
          c.radicado &&
          c.estado !== "anulada" &&
          !c.es_proyecto)) && (
        <Seccion titulo="Entrega">
          <p className="text-sm">
            {estadoEntrega(c) ?? "No requiere firma de recibido"}
            {c.entregado_en &&
              ` el ${fechaDia(c.entregado_en)} · Recibió ${c.recibido_por}`}
            {c.correspondencia_planillas &&
              ` · Planilla ${c.correspondencia_planillas.numero}`}
          </p>
          <div className="flex flex-wrap gap-2">
            {c.correspondencia_planillas?.drive_file_id && (
              <Button asChild size="sm" variant="outline">
                <a
                  href={`/correspondencia/planillas/${c.planilla_id}/soporte`}
                  target="_blank"
                  rel="noreferrer"
                >
                  <FileText className="size-4" />
                  Ver la planilla firmada
                </a>
              </Button>
            )}
            {ventanilla && c.requiere_recibido && (
              <Button asChild size="sm" variant="outline">
                <Link
                  href={`/correspondencia/planillas${c.planilla_id ? `/${c.planilla_id}` : ""}`}
                >
                  {c.planilla_id ? "Abrir la planilla" : "Ir a entregas"}
                </Link>
              </Button>
            )}
          </div>
          {ventanilla && !c.planilla_id && (
            <FormAccion
              accion={marcarRecibido}
              boton={
                c.requiere_recibido
                  ? "Quitar la firma de recibido"
                  : "Requerir firma de recibido"
              }
              variante="outline"
            >
              {idOculto}
              <input
                type="hidden"
                name="requiere"
                value={c.requiere_recibido ? "no" : "si"}
              />
            </FormAccion>
          )}
        </Seccion>
      )}

      {puedeCorregir && (
        <Desplegable titulo="Corregir los datos de la radicación">
          <FormAccion
            accion={corregir}
            boton="Guardar corrección"
            variante="outline"
          >
            {idOculto}
            <CamposRecibida
              oficinas={oficinas}
              hoy={diaISO(new Date())}
              c={c}
            />
            <Campo
              nombre="motivo"
              etiqueta="Motivo de la corrección"
              required
            />
            <p className="text-xs text-muted-foreground">
              El radicado y la fecha de registro no cambian. Si corriges la
              fecha de recibido, el plazo se vuelve a calcular.
            </p>
          </FormAccion>
        </Desplegable>
      )}

      {pasos.length > 0 && (
        <Seccion titulo="Aprobación">
          <ol className="divide-y text-sm">
            {pasos.map((p) => (
              <li key={p.id} className="flex flex-col gap-1 py-3">
                <span className="flex flex-wrap justify-between gap-2">
                  <span className="font-medium">
                    {p.orden}. {p.aprobador_nombre}
                  </span>
                  <span className="text-muted-foreground">
                    {p.estado === "aprobado"
                      ? `Aprobó · ${fechaHora(p.decidido_en!)}`
                      : p.estado === "rechazado"
                        ? `Devolvió · ${fechaHora(p.decidido_en!)}`
                        : c.estado !== "en_aprobacion"
                          ? "Sin decidir"
                          : p.ronda === c.ronda && p.orden === c.paso_actual
                            ? "En turno"
                            : "Pendiente"}
                    {c.ronda > 1 && ` · envío ${p.ronda}`}
                  </span>
                </span>
                {p.comentario && <span>{p.comentario}</span>}
              </li>
            ))}
          </ol>
        </Seccion>
      )}

      <Seccion titulo="Bitácora">
        <ol className="divide-y text-sm">
          {bitacora.map((e) => (
            <li key={e.id} className="py-2">
              <span className="font-medium">
                {ACCION_LABELS[e.accion] ?? e.accion}
              </span>
              <span className="text-muted-foreground">
                {" "}
                · {e.actor_nombre} · {fechaHora(e.creado_en)}
              </span>
              {e.detalle && (
                <span className="block break-words text-muted-foreground">
                  {e.detalle}
                </span>
              )}
            </li>
          ))}
        </ol>
      </Seccion>

      {puedeAnular && (
        <Desplegable titulo="Anular esta comunicación">
          <FormAccion
            accion={anular}
            boton="Anular"
            variante="destructive"
            confirmar="La anulación no se puede deshacer. ¿Continuar?"
          >
            {idOculto}
            <CampoTexto
              nombre="motivo"
              etiqueta="Motivo de la anulación"
              required
            />
          </FormAccion>
        </Desplegable>
      )}
    </div>
  );
}

function Dato({
  etiqueta,
  children,
}: {
  etiqueta: string;
  children: React.ReactNode;
}) {
  return (
    <div className="min-w-0">
      <dt className="text-xs text-muted-foreground">{etiqueta}</dt>
      <dd className="break-words">{children}</dd>
    </div>
  );
}

function Identidad({
  tipo,
  documento,
}: {
  tipo: TipoParticipante | null;
  documento: string | null;
}) {
  if (!tipo && !documento) return null;
  return (
    <span className="block text-xs text-muted-foreground">
      {[tipo && TIPO_PARTICIPANTE_LABELS[tipo], documento]
        .filter(Boolean)
        .join(" · ")}
    </span>
  );
}

function Vinculo({ titulo, v }: { titulo: string; v: Vinculada }) {
  return (
    <p className="text-sm">
      {titulo}{" "}
      <Link
        href={`/correspondencia/${v.id}`}
        className="font-medium text-primary hover:underline"
      >
        {v.radicado ?? v.asunto}
      </Link>{" "}
      <span className="text-muted-foreground">
        ({ESTADO_CORRESPONDENCIA_LABELS[v.estado]})
      </span>
    </p>
  );
}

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
      <CardContent className="flex flex-col gap-4">{children}</CardContent>
    </Card>
  );
}

function Desplegable({
  titulo,
  children,
}: {
  titulo: string;
  children: React.ReactNode;
}) {
  return (
    <details className="rounded-md border px-4 py-3">
      <summary className="cursor-pointer text-sm font-medium">{titulo}</summary>
      <div className="pt-3">{children}</div>
    </details>
  );
}

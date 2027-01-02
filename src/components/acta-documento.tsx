import Image from "next/image";
import {
  MODALIDAD_LABELS,
  asistenciaTexto,
  debeAprobar,
  docVacio,
  hora12,
  letra,
  numeroActa,
  type ContenidoActa,
  type Participante,
  type Reunion,
} from "@/lib/reuniones";
import { fechaHora } from "@/lib/fechas";
import type { Aprobacion } from "@/services/reuniones";
import { TextoEnriquecido } from "@/components/texto-enriquecido";

/** Control del formato institucional (Gestión de Calidad). */
const FORMATO = { version: "3", fecha: "29-12-2026" };

function dia(iso: string): string {
  return iso ? iso.split("-").reverse().join("/") : "—";
}

function Dato({ k, children }: { k: string; children: React.ReactNode }) {
  return (
    <p>
      <strong>{k}: </strong>
      {children}
    </p>
  );
}

function Titulo({ children }: { children: React.ReactNode }) {
  return <h2 className="mt-6 mb-2 text-center font-bold">{children}</h2>;
}

function Lista({
  personas,
  asistencia,
}: {
  personas: Participante[];
  asistencia: boolean;
}) {
  return (
    <table className="acta-tabla">
      <thead>
        <tr>
          <th>NOMBRE</th>
          <th>CARGO</th>
          {asistencia && <th>ASISTENCIA</th>}
        </tr>
      </thead>
      <tbody>
        {personas.map((p) => (
          <tr key={p.id}>
            <td>{p.nombre}</td>
            <td>{p.cargo ?? "—"}</td>
            {asistencia && <td>{asistenciaTexto(p)}</td>}
          </tr>
        ))}
      </tbody>
    </table>
  );
}

/** Acta con el formato institucional. Igual en pantalla y al imprimir. */
export function ActaDocumento({
  r,
  acta,
  participantes,
  aprobaciones,
  sha256,
}: {
  r: Reunion;
  acta: ContenidoActa;
  participantes: Participante[];
  aprobaciones: Aprobacion[];
  sha256: string | null;
}) {
  const convocados = participantes.filter((p) => p.clase === "convocado");
  const invitados = participantes.filter((p) => p.clase === "invitado");
  const aprobo = new Map(aprobaciones.map((a) => [a.usuario_id, a]));
  const firmantes = convocados.filter(
    (p) => debeAprobar(p) || aprobo.has(p.usuario_id ?? ""),
  );

  return (
    <article className="acta bg-white text-sm text-black">
      <style>{`
        .acta { --primary: #00602f; --muted: #d9e2d5; }
        .acta-marco { width: 100%; border-collapse: collapse; }
        .acta-encabezado, .acta-tabla { width: 100%; border-collapse: collapse; }
        .acta-encabezado td { border: 1px solid #9db59a; padding: 3px 8px; text-align: center; }
        .acta-tabla th, .acta-tabla td { border: 1px solid #333; padding: 3px 8px; text-align: left; vertical-align: top; }
        .acta-tabla th { background: #d9e2d5; font-size: 0.8em; }
        .acta-tabla tr { break-inside: avoid; }
        .acta h2, .acta h3 { break-after: avoid; }
      `}</style>
      {/* El encabezado va en <thead> para que se repita en cada hoja. */}
      <table className="acta-marco">
        <thead>
          <tr>
            <td className="pb-4 font-normal">
              <table className="acta-encabezado">
                <tbody>
                  <tr>
                    <td rowSpan={2} style={{ width: "30%" }}>
                      <Image
                        src="/cotecnova-logo.png"
                        alt="Cotecnova"
                        width={148}
                        height={65}
                        className="mx-auto"
                        unoptimized
                        priority
                      />
                    </td>
                    <td
                      colSpan={2}
                      className="font-bold"
                      style={{ background: "#d9e2d5" }}
                    >
                      GESTIÓN DE CALIDAD
                    </td>
                  </tr>
                  <tr>
                    <td colSpan={2} className="font-bold">
                      ACTA DE REUNIONES
                    </td>
                  </tr>
                  <tr>
                    <td>
                      <strong>Versión:</strong> {FORMATO.version}
                    </td>
                    <td>
                      <strong>Fecha:</strong> {FORMATO.fecha}
                    </td>
                    <td>
                      <strong>Acta:</strong> {numeroActa(r) ?? "Borrador"}
                    </td>
                  </tr>
                </tbody>
              </table>
            </td>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>
              {r.estado !== "aprobada" && (
                <p className="mb-3 border border-[#ee7117] px-3 py-1 text-center font-bold text-[#a34a08]">
                  {r.estado === "en_revision"
                    ? "EN APROBACIÓN — todavía no está en firme"
                    : "BORRADOR"}
                </p>
              )}
              <div className="flex flex-col gap-1.5">
                <Dato k="Proceso">{r.unidad_nombre}</Dato>
                <Dato k="Tipo de reunión">{r.tipo_nombre}</Dato>
                <Dato k="Asunto">{r.asunto}</Dato>
                <Dato k="Consecutivo">{numeroActa(r) ?? "Sin asignar"}</Dato>
                <Dato k="Fecha">
                  {fechaHora(r.inicio, { dateStyle: "long" })}
                </Dato>
                <Dato k="Lugar">
                  {[
                    r.lugar,
                    r.modalidad !== "presencial" &&
                      MODALIDAD_LABELS[r.modalidad],
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </Dato>
                <Dato k="Hora de inicio">
                  {acta.hora_inicio && hora12(acta.hora_inicio)}
                </Dato>
                <Dato k="Hora de finalización">
                  {acta.hora_fin && hora12(acta.hora_fin)}
                </Dato>
                <Dato k="Encargado del acta">{r.encargado_nombre}</Dato>
              </div>

              <Titulo>CONVOCADOS</Titulo>
              <Lista personas={convocados} asistencia />
              {invitados.length > 0 && (
                <>
                  <Titulo>INVITADOS</Titulo>
                  <Lista personas={invitados} asistencia />
                </>
              )}

              <Titulo>ORDEN DEL DÍA</Titulo>
              <ol className="list-decimal pl-6 font-bold">
                <li>Llamado a lista y verificación del quorum.</li>
                <li>
                  Desarrollo de la reunión:
                  <ol className="list-[lower-alpha] pl-6">
                    {acta.puntos.map((p, i) => (
                      <li key={i}>{p.titulo}</li>
                    ))}
                  </ol>
                </li>
                <li>Proposiciones y varios.</li>
              </ol>

              <h3 className="mt-6 font-bold">
                1. LLAMADO A LISTA Y VERIFICACIÓN DE QUORUM
              </h3>
              <TextoEnriquecido doc={acta.llamado} />
              <h3 className="mt-4 font-bold">2. DESARROLLO DE LA REUNIÓN</h3>
              {acta.puntos.map((p, i) => (
                <section key={i} className="mt-3 pl-4">
                  <h3 className="font-bold">
                    {letra(i)}) {p.titulo.toLocaleUpperCase("es")}
                  </h3>
                  <TextoEnriquecido doc={p.contenido} />
                </section>
              ))}
              <h3 className="mt-4 font-bold">3. PROPOSICIONES Y VARIOS</h3>
              {docVacio(acta.proposiciones) ? (
                <p className="my-1.5">No se presentaron.</p>
              ) : (
                <TextoEnriquecido doc={acta.proposiciones} />
              )}
              {acta.hora_fin && (
                <p className="mt-3">
                  Siendo las {hora12(acta.hora_fin)}, se da por terminada la
                  reunión.
                </p>
              )}

              <Titulo>TAREAS PENDIENTES / COMPROMISOS / POLÍTICAS</Titulo>
              {acta.compromisos.length === 0 ? (
                <p>No se definieron compromisos.</p>
              ) : (
                <div className="overflow-x-auto">
                  <table className="acta-tabla">
                    <thead>
                      <tr>
                        <th>Descripción de la tarea</th>
                        <th>Responsable</th>
                        <th>Recursos</th>
                        <th>Responsable asignación recurso</th>
                        <th>Fecha de inicio</th>
                        <th>Fecha de entrega</th>
                      </tr>
                    </thead>
                    <tbody>
                      {acta.compromisos.map((c, i) => (
                        <tr key={i}>
                          <td>{c.tarea}</td>
                          <td>{c.responsable || "—"}</td>
                          <td>{c.recursos || "—"}</td>
                          <td>{c.responsable_recurso || "N/A"}</td>
                          <td>{dia(c.inicio)}</td>
                          <td>{dia(c.entrega)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}

              <p className="mt-4 text-center">
                <strong>FECHA PRÓXIMA REUNIÓN: </strong>
                {acta.proxima || "Por definir"}
              </p>

              {acta.anexos.length > 0 && (
                <>
                  <Titulo>ANEXOS</Titulo>
                  <ul>
                    {acta.anexos.map((a) => (
                      <li key={a.numero} className="mb-1">
                        <strong>Anexo {a.numero}.</strong> {a.titulo}{" "}
                        <a
                          href={a.url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="text-xs break-all text-[#00602f] underline"
                        >
                          {a.url}
                        </a>
                      </li>
                    ))}
                  </ul>
                </>
              )}

              <Titulo>APROBACIÓN</Titulo>
              <table className="acta-tabla">
                <thead>
                  <tr>
                    <th>NOMBRE</th>
                    <th>CARGO</th>
                    <th>APROBÓ</th>
                  </tr>
                </thead>
                <tbody>
                  {firmantes.map((p) => {
                    const a = aprobo.get(p.usuario_id ?? "");
                    return (
                      <tr key={p.id}>
                        <td>{p.nombre}</td>
                        <td>{p.cargo ?? "—"}</td>
                        <td>
                          {a
                            ? fechaHora(a.aprobado_en, {
                                dateStyle: "short",
                                timeStyle: "medium",
                              })
                            : "Pendiente"}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
              {sha256 && r.estado !== "en_acta" && (
                <p className="mt-3 text-[10px] break-all text-gray-600">
                  Aprobación registrada en DocuNOVA. Huella SHA-256 del acta:{" "}
                  {sha256}
                </p>
              )}
            </td>
          </tr>
        </tbody>
      </table>
    </article>
  );
}

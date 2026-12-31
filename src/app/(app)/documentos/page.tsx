import type { Metadata } from "next";
import Link from "next/link";
import { FilePen, FileStack, PenLine, Trash2, Upload } from "lucide-react";
import { Button } from "@/components/ui/button";
import { APP_NAME } from "@/lib/config";
import {
  apruebaTRD,
  creaRegistros,
  elabora,
  gestionaUsuarios,
} from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { listOficinas } from "@/services/oficinas";
import { listUnidades } from "@/services/unidades";
import { getPerfilActual } from "@/services/perfiles";
import { listDocumentosPorOficina } from "@/services/documentos";
import { listRegistrosPorOficina } from "@/services/registros";
import { CargaPlantilla } from "@/components/carga-plantilla";
import { DecidirAprobacion } from "@/components/aprobacion-controles";
import { listPendientesDeMiFirma } from "@/services/aprobaciones-registros";
import {
  estadoTrdOficina,
  listAprobaciones,
  listSeriesPorOficina,
} from "@/services/series";
import {
  TIPO_DOCUMENTO_LABELS,
  ESTADO_DOCUMENTO_LABELS,
  labelDe,
  type Unidad,
} from "@/lib/tipos";
import { FiltroDependencia } from "@/components/filtro-dependencia";
import { ImportadorExcel } from "@/components/importador-excel";
import { DocumentosArbol } from "@/components/documentos-arbol";
import { BotonEditarDocumento } from "@/components/modal-documento";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { SubmitButton, SubmitIcon } from "@/components/ui/submit-button";
import {
  setEstadoDocumento,
  eliminarDocumento,
  importarDocumentos,
} from "./actions";

export const metadata: Metadata = {
  title: `Documentos — ${APP_NAME}`,
};

export default async function DocumentosPage({
  searchParams,
}: {
  searchParams: Promise<{ oficina?: string }>;
}) {
  const { oficina } = await searchParams;
  const [rol, perfil, oficinas, unidades, pendientesFirma] = await Promise.all([
    rolDelUsuario(),
    getPerfilActual(),
    listOficinas(),
    listUnidades(),
    listPendientesDeMiFirma(),
  ]);
  const puedeElaborar = elabora(rol);
  const puedeAprobar = apruebaTRD(rol);
  const puedeRegistrar = creaRegistros(rol);

  // superadmin/rector/administrador ven todos los procesos; el resto queda
  // limitado a su propio proceso (perfil.unidad_id). Es un filtro de UI —
  // la RLS del backend sigue autorizando la escritura por rol.
  const puedeVerTodo = gestionaUsuarios(rol) || rol === "administrador";
  const procesoUsuario = perfil?.unidad_id ?? null;

  const oficinasVisibles = puedeVerTodo
    ? oficinas
    : procesoUsuario
      ? oficinas.filter((o) => o.unidad_id === procesoUsuario)
      : [];

  // Reducir el catálogo de unidades a la rama del proceso del usuario cuando no
  // ve todo (para que el filtro en cascada muestre solo su eje/macro/proceso).
  const unidadesVisibles: Unidad[] = (() => {
    if (puedeVerTodo || !procesoUsuario) return unidades;
    const porId = new Map(unidades.map((u) => [u.id, u] as const));
    const proceso = porId.get(procesoUsuario);
    const macro = proceso?.padre_id ? porId.get(proceso.padre_id) : undefined;
    const eje = macro?.padre_id ? porId.get(macro.padre_id) : undefined;
    return [eje, macro, proceso].filter((u): u is Unidad => Boolean(u));
  })();

  const oficinaId =
    oficina && oficinasVisibles.some((o) => o.id === oficina) ? oficina : null;

  const [documentos, series, aprobaciones, registros] = oficinaId
    ? await Promise.all([
        listDocumentosPorOficina(oficinaId),
        listSeriesPorOficina(oficinaId),
        listAprobaciones(oficinaId),
        listRegistrosPorOficina(oficinaId),
      ])
    : [[], [], [], []];

  // Cuántas veces se ha diligenciado/adjuntado cada documento.
  const diligenciados = new Map<string, number>();
  for (const r of registros) {
    diligenciados.set(
      r.documento_id,
      (diligenciados.get(r.documento_id) ?? 0) + 1,
    );
  }

  const trdAprobada = estadoTrdOficina(aprobaciones, series) === "aprobado";

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-6">
      {pendientesFirma.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-1.5 text-base">
              <PenLine className="size-4" />
              Pendientes de mi firma ({pendientesFirma.length})
            </CardTitle>
          </CardHeader>
          <CardContent>
            <ul className="divide-y">
              {pendientesFirma.map((p) => (
                <li
                  key={p.solicitud_id}
                  className="flex flex-col gap-2 py-3 text-sm"
                >
                  <span>
                    <span className="font-medium">{p.documento_nombre}</span>
                    <span className="text-muted-foreground">
                      {" · "}
                      {p.autor ?? "Usuario"} · paso {p.orden} de {p.total}{" "}
                      ·{" "}
                    </span>
                    <Link
                      href={`/documentos/diligenciar/${p.documento_id}#diligenciados`}
                      className="text-primary hover:underline"
                    >
                      Ver lo diligenciado
                    </Link>
                  </span>
                  <DecidirAprobacion solicitudId={p.solicitud_id} />
                </li>
              ))}
            </ul>
          </CardContent>
        </Card>
      )}
      {puedeAprobar && (
        <ImportadorExcel
          titulo="Carga masiva de documentos"
          descripcion="Descarga la plantilla (trae los documentos actuales), edítala y súbela. Solo se agregan los documentos nuevos; los que ya existen (mismo código o, sin código, mismo nombre y serie) se omiten."
          plantillaHref="/documentos/plantilla"
          accion={importarDocumentos}
        />
      )}

      <FiltroDependencia
        unidades={unidadesVisibles}
        oficinas={oficinasVisibles}
        oficinaActual={oficinaId}
        basePath="/documentos"
      />

      {!puedeVerTodo && !procesoUsuario ? (
        <p className="text-sm text-muted-foreground">
          Aún no tienes un proceso asignado. Solicita a un administrador que te
          asocie a un proceso para poder ver y crear documentos.
        </p>
      ) : !oficinaId ? (
        <p className="text-sm text-muted-foreground">
          Elige una dependencia para ver sus documentos.
        </p>
      ) : (
        <>
          <Card>
            <CardHeader>
              <CardTitle className="text-base">
                Documentos ({documentos.length})
              </CardTitle>
            </CardHeader>
            <CardContent className="overflow-x-auto">
              {documentos.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                  Esta dependencia no tiene documentos.
                </p>
              ) : (
                <table className="tabla-adaptable w-full text-sm">
                  <thead>
                    <tr className="border-b text-left text-xs text-muted-foreground">
                      <th className="pb-2">Documento</th>
                      <th className="pb-2">Tipo</th>
                      <th className="pb-2">Estado</th>
                      <th className="pb-2 text-right">Acciones</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {documentos.map((d) => (
                      <tr key={d.id} id={`documento-${d.id}`}>
                        <td className="py-3">
                          <p className="font-medium">{d.nombre}</p>
                          <p className="text-xs text-muted-foreground">
                            {d.codigo ? `${d.codigo} · ` : ""}
                            {d.serie_nombre ?? "Sin serie"}
                          </p>
                        </td>
                        <td data-label="Tipo" className="py-3">
                          {labelDe(TIPO_DOCUMENTO_LABELS, d.tipo)}
                        </td>
                        <td data-label="Estado" className="py-3">
                          <span
                            className={
                              d.estado === "activo"
                                ? "rounded-full bg-primary/10 px-2 py-0.5 text-xs font-medium text-primary"
                                : "rounded-full bg-muted px-2 py-0.5 text-xs font-medium text-muted-foreground"
                            }
                          >
                            {labelDe(ESTADO_DOCUMENTO_LABELS, d.estado)}
                          </span>
                        </td>
                        <td data-label="Acciones" className="py-3">
                          <div className="flex flex-wrap items-center justify-end gap-2">
                            <Link
                              href={`/documentos/diligenciar/${d.id}#diligenciados`}
                              className="flex items-center gap-1 text-sm text-primary hover:underline"
                            >
                              <FileStack className="size-4" />
                              Diligenciados ({diligenciados.get(d.id) ?? 0})
                            </Link>
                            {puedeElaborar && d.tipo === "formato" && (
                              <CargaPlantilla
                                documentoId={d.id}
                                tienePlantilla={Boolean(
                                  d.plantilla_drive_file_id,
                                )}
                              />
                            )}
                            {puedeRegistrar && d.estado === "activo" && (
                              <Button asChild size="sm">
                                <Link href={`/documentos/diligenciar/${d.id}`}>
                                  {d.tipo === "formulario_electronico" ? (
                                    <FilePen className="size-4" />
                                  ) : (
                                    <Upload className="size-4" />
                                  )}
                                  {d.tipo === "formulario_electronico"
                                    ? "Diligenciar"
                                    : "Adjuntar"}
                                </Link>
                              </Button>
                            )}
                            {puedeAprobar && d.estado !== "activo" && (
                              <form action={setEstadoDocumento}>
                                <input type="hidden" name="id" value={d.id} />
                                <input
                                  type="hidden"
                                  name="estado"
                                  value="activo"
                                />
                                <SubmitButton
                                  size="sm"
                                  textoPendiente="Activando…"
                                  exito="Documento activado."
                                >
                                  Activar
                                </SubmitButton>
                              </form>
                            )}
                            {puedeAprobar && d.estado === "activo" && (
                              <form action={setEstadoDocumento}>
                                <input type="hidden" name="id" value={d.id} />
                                <input
                                  type="hidden"
                                  name="estado"
                                  value="archivado"
                                />
                                <SubmitButton
                                  size="sm"
                                  variant="outline"
                                  textoPendiente="Archivando…"
                                  exito="Documento archivado."
                                >
                                  Archivar
                                </SubmitButton>
                              </form>
                            )}
                            {puedeElaborar && (
                              <BotonEditarDocumento
                                documento={{
                                  id: d.id,
                                  nombre: d.nombre,
                                  tipo: d.tipo,
                                  campos_formulario: d.campos_formulario,
                                }}
                                tieneRegistros={diligenciados.has(d.id)}
                              />
                            )}
                            {puedeAprobar && (
                              <form action={eliminarDocumento}>
                                <input type="hidden" name="id" value={d.id} />
                                <SubmitIcon
                                  aria-label="Eliminar documento"
                                  disabled={diligenciados.has(d.id)}
                                  title={
                                    diligenciados.has(d.id)
                                      ? "Tiene registros diligenciados: archívalo en lugar de eliminarlo."
                                      : undefined
                                  }
                                  confirmar={`¿Eliminar el documento "${d.nombre}"? Esta acción no se puede deshacer.`}
                                  exito="Documento eliminado."
                                  className="text-muted-foreground enabled:hover:text-destructive disabled:cursor-not-allowed disabled:opacity-40"
                                >
                                  <Trash2 className="size-4" />
                                </SubmitIcon>
                              </form>
                            )}
                          </div>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
            </CardContent>
          </Card>

          {puedeElaborar && (
            <Card>
              <CardHeader>
                <CardTitle className="text-base">
                  Crear documentos desde la TRD
                </CardTitle>
              </CardHeader>
              <CardContent>
                <DocumentosArbol
                  oficinaId={oficinaId}
                  series={series}
                  documentos={documentos}
                  trdAprobada={trdAprobada}
                  puedeElaborar={puedeElaborar}
                />
              </CardContent>
            </Card>
          )}
        </>
      )}
    </div>
  );
}

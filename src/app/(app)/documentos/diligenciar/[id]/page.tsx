import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ArrowLeft, Download } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { apruebaTRD, creaRegistros } from "@/lib/roles";
import { getPerfilActual } from "@/services/perfiles";
import {
  flujosPorRegistro,
  listAprobadores,
} from "@/services/aprobaciones-registros";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { getDocumento } from "@/services/documentos";
import { listRegistrosPorDocumento } from "@/services/registros";
import { Diligenciados } from "@/components/diligenciados";
import { TIPO_DOCUMENTO_LABELS } from "@/lib/tipos";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { CargaRegistro } from "@/components/carga-registro";
import { FormularioElectronico } from "@/components/formulario-electronico";

export const metadata: Metadata = {
  title: `Diligenciar documento — ${APP_NAME}`,
};

export default async function DiligenciarDocumentoPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const [rol, doc, registros, perfil, usuarios] = await Promise.all([
    rolDelUsuario(),
    getDocumento(id),
    listRegistrosPorDocumento(id),
    getPerfilActual(),
    listAprobadores(),
  ]);
  if (!doc) notFound();
  const puedeDiligenciar = doc.estado === "activo" && creaRegistros(rol);
  const flujos = await flujosPorRegistro(registros.map((r) => r.id));

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <Link
        href={`/documentos?oficina=${doc.oficina_id}`}
        className="flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground"
      >
        <ArrowLeft className="size-4" />
        Volver a documentos
      </Link>
      <Card>
        <CardHeader>
          <CardTitle className="text-base">{doc.nombre}</CardTitle>
          <p className="text-xs text-muted-foreground">
            {TIPO_DOCUMENTO_LABELS[doc.tipo]}
          </p>
        </CardHeader>
        <CardContent className="flex flex-col gap-4">
          {!puedeDiligenciar ? (
            <p className="text-sm text-muted-foreground">
              {doc.estado !== "activo"
                ? "El documento no está activo; no se puede diligenciar."
                : "Tu rol solo permite consultar lo diligenciado."}
            </p>
          ) : (
            <>
              {doc.tipo === "formato" && (
                <div className="flex flex-col gap-2 rounded-md bg-muted/50 p-3 text-sm">
                  <p>
                    1. Descarga el formato. 2. Diligéncialo. 3. Adjúntalo aquí.
                  </p>
                  {doc.plantilla_drive_file_id || doc.url_plantilla ? (
                    <div>
                      <Button asChild size="sm" variant="outline">
                        <a
                          href={
                            doc.plantilla_drive_file_id
                              ? `/documentos/descargar/${doc.id}`
                              : (doc.url_plantilla ?? "")
                          }
                          target="_blank"
                          rel="noreferrer"
                        >
                          <Download className="size-4" />
                          Descargar formato
                        </a>
                      </Button>
                    </div>
                  ) : (
                    <p className="text-destructive">
                      Este formato aún no tiene plantilla para descargar.
                    </p>
                  )}
                </div>
              )}
              {doc.tipo === "formulario_electronico" ? (
                doc.campos_formulario.length === 0 ? (
                  <p className="text-sm text-muted-foreground">
                    El formulario aún no tiene campos definidos.
                  </p>
                ) : (
                  <FormularioElectronico
                    documentoId={doc.id}
                    campos={doc.campos_formulario}
                  />
                )
              ) : (
                <CargaRegistro documentoId={doc.id} tipo={doc.tipo} />
              )}
            </>
          )}
        </CardContent>
      </Card>
      <Card id="diligenciados">
        <CardHeader>
          <CardTitle className="text-base">
            Diligenciados ({registros.length})
          </CardTitle>
        </CardHeader>
        <CardContent>
          <Diligenciados
            registros={registros}
            campos={doc.campos_formulario}
            flujos={flujos}
            usuarios={usuarios}
            miId={perfil?.usuario_id ?? null}
            esAdmin={apruebaTRD(rol)}
          />
        </CardContent>
      </Card>
    </div>
  );
}

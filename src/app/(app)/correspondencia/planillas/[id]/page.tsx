import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ArrowLeft, FileText, Printer } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { fechaDia } from "@/lib/correspondencia";
import { diaISO, fechaHora } from "@/lib/fechas";
import {
  esVentanilla,
  getPlanilla,
  listEntregas,
} from "@/services/correspondencia";
import { Campo, CampoSelect } from "@/components/correspondencia-campos";
import {
  AdjuntarSoporte,
  FormAccion,
} from "@/components/correspondencia-formularios";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import {
  prepararPlanilla,
  registrarEntregas,
  registrarPlanilla,
} from "../../actions";

export const metadata: Metadata = { title: `Planilla — ${APP_NAME}` };

export default async function PlanillaPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const [ventanilla, p] = await Promise.all([esVentanilla(), getPlanilla(id)]);
  if (!ventanilla || !p) notFound();
  const filas = await listEntregas(p.id);
  const hoy = diaISO(new Date());
  const pendientes = filas.filter((c) => !c.entregado_en).length;

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-6">
      <Link
        href="/correspondencia/planillas"
        className="flex items-center gap-1.5 text-sm text-muted-foreground hover:text-foreground"
      >
        <ArrowLeft className="size-4" />
        Volver a entregas
      </Link>

      <Card>
        <CardHeader>
          <p className="text-sm text-muted-foreground">
            Planilla de entrega · {p.cerrada_en ? "Cerrada" : "Abierta"}
          </p>
          <CardTitle className="text-xl">{p.numero}</CardTitle>
          <p className="text-sm text-muted-foreground">
            Generada por {p.creado_por_nombre} el {fechaHora(p.creado_en)}
            {p.cerrada_en && ` · Cerrada el ${fechaHora(p.cerrada_en)}`}
          </p>
        </CardHeader>
        <CardContent className="flex flex-wrap gap-2">
          {p.cerrada_en ? (
            <Button asChild size="sm">
              <a
                href={`/correspondencia/planillas/${p.id}/soporte`}
                target="_blank"
                rel="noreferrer"
              >
                <FileText className="size-4" />
                Ver la planilla firmada
              </a>
            </Button>
          ) : (
            filas.length > 0 && (
              <Button asChild size="sm">
                <a
                  href={`/correspondencia/planilla/${p.id}`}
                  target="_blank"
                  rel="noreferrer"
                >
                  <Printer className="size-4" />
                  Imprimir para firmas
                </a>
              </Button>
            )
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">
            Comunicaciones ({filas.length})
          </CardTitle>
        </CardHeader>
        <CardContent>
          {filas.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              Ninguna se entregó: todas volvieron a quedar pendientes.
            </p>
          ) : p.cerrada_en ? (
            <ul className="divide-y text-sm">
              {filas.map((c) => (
                <li key={c.id} className="py-2">
                  <Encabezado c={c} />
                  <span className="block">
                    Recibió {c.recibido_por} el {fechaDia(c.entregado_en!)}
                  </span>
                </li>
              ))}
            </ul>
          ) : (
            <FormAccion accion={registrarEntregas} boton="Guardar entregas">
              <input type="hidden" name="id" value={p.id} />
              <ul className="divide-y text-sm">
                {filas.map((c) => (
                  <li key={c.id} className="flex flex-col gap-3 py-3">
                    <Encabezado c={c} />
                    <input type="hidden" name="ids" value={c.id} />
                    <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
                      <CampoSelect
                        nombre={`resultado_${c.id}`}
                        etiqueta="Resultado"
                        vacio="Pendiente"
                        valor={c.entregado_en ? "entregada" : ""}
                        opciones={[
                          { id: "entregada", nombre: "Entregada" },
                          { id: "no_entregada", nombre: "No se entregó" },
                        ]}
                      />
                      <Campo
                        nombre={`recibido_${c.id}`}
                        etiqueta="Quién recibió"
                        maxLength={200}
                        defaultValue={c.recibido_por ?? c.destinatario}
                      />
                      <Campo
                        nombre={`fecha_${c.id}`}
                        etiqueta="Fecha de recibido"
                        type="date"
                        max={hoy}
                        defaultValue={c.entregado_en ?? hoy}
                      />
                    </div>
                  </li>
                ))}
              </ul>
              <p className="text-xs text-muted-foreground">
                Copia el nombre y la fecha que aparecen en la planilla firmada.
                Lo que no se entregó sale de esta planilla y vuelve a quedar
                pendiente.
              </p>
            </FormAccion>
          )}
        </CardContent>
      </Card>

      {!p.cerrada_en && filas.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">Cerrar la planilla</CardTitle>
          </CardHeader>
          <CardContent>
            {pendientes > 0 ? (
              <p className="text-sm text-muted-foreground">
                Registra primero el resultado de todas las entregas. Faltan:{" "}
                {pendientes}.
              </p>
            ) : (
              <AdjuntarSoporte
                id={p.id}
                etiqueta="Planilla firmada, escaneada en PDF"
                nota="Al adjuntarla la planilla se cierra y ya no se puede cambiar."
                carga={{
                  preparar: prepararPlanilla,
                  registrar: registrarPlanilla,
                }}
              />
            )}
          </CardContent>
        </Card>
      )}
    </div>
  );
}

function Encabezado({
  c,
}: {
  c: Awaited<ReturnType<typeof listEntregas>>[number];
}) {
  return (
    <div>
      <Link
        href={`/correspondencia/${c.id}`}
        className="font-medium text-primary hover:underline"
      >
        {c.radicado}
      </Link>{" "}
      · {c.asunto}
      <span className="block text-xs text-muted-foreground">
        Para {c.destinatario}
        {c.dependencia && ` · ${c.dependencia}`}
        {c.estado === "anulada" && " · Anulada"}
      </span>
    </div>
  );
}

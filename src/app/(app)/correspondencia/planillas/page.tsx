import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ArrowLeft } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { fechaCorta } from "@/lib/fechas";
import {
  esVentanilla,
  listEntregas,
  listPlanillas,
} from "@/services/correspondencia";
import { FormAccion } from "@/components/correspondencia-formularios";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { crearPlanilla } from "../actions";

export const metadata: Metadata = { title: `Entregas — ${APP_NAME}` };

/** Lo pendiente de entregar y las planillas generadas (spec 010, etapa 3). */
export default async function PlanillasPage() {
  if (!(await esVentanilla())) notFound();
  const [pendientes, planillas] = await Promise.all([
    listEntregas(null),
    listPlanillas(),
  ]);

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
          <CardTitle className="text-base">
            Pendientes de entregar ({pendientes.length})
          </CardTitle>
        </CardHeader>
        <CardContent>
          {pendientes.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              No hay comunicaciones que requieran firma de recibido fuera de una
              planilla.
            </p>
          ) : (
            <FormAccion
              accion={crearPlanilla}
              boton="Generar planilla"
              abrir
              ruta="/correspondencia/planillas"
            >
              <ul className="divide-y text-sm">
                {pendientes.map((c) => (
                  <li key={c.id}>
                    <label className="flex items-start gap-3 py-2">
                      <input
                        type="checkbox"
                        name="ids"
                        value={c.id}
                        defaultChecked
                        className="mt-0.5 size-4 shrink-0 accent-primary"
                      />
                      <span className="min-w-0">
                        <span className="font-medium">{c.radicado}</span> ·{" "}
                        {c.asunto}
                        <span className="block text-xs text-muted-foreground">
                          Para {c.destinatario}
                          {c.dependencia && ` · ${c.dependencia}`} ·{" "}
                          {fechaCorta(c.radicado_en!)}
                        </span>
                      </span>
                    </label>
                  </li>
                ))}
              </ul>
            </FormAccion>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Planillas</CardTitle>
        </CardHeader>
        <CardContent>
          {planillas.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              Aún no hay planillas.
            </p>
          ) : (
            <ul className="divide-y text-sm">
              {planillas.map((p) => (
                <li
                  key={p.id}
                  className="flex flex-wrap justify-between gap-2 py-2"
                >
                  <Link
                    href={`/correspondencia/planillas/${p.id}`}
                    className="font-medium text-primary hover:underline"
                  >
                    {p.numero}
                  </Link>
                  <span className="text-muted-foreground">
                    {fechaCorta(p.creado_en)} · {p.creado_por_nombre} ·{" "}
                    {p.cerrada_en ? "Cerrada" : "Sin planilla firmada"}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </CardContent>
      </Card>
    </div>
  );
}

import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ArrowLeft, Printer } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { MAX_HOJAS, NUMEROS_POR_HOJA } from "@/lib/etiqueta";
import { fechaCorta } from "@/lib/fechas";
import { apruebaTRD } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { listLotesEtiquetas } from "@/services/correspondencia";
import { listOficinas } from "@/services/oficinas";
import { Campo, CampoSelect } from "@/components/correspondencia-campos";
import { FormAccion } from "@/components/correspondencia-formularios";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { anularEtiqueta, generarEtiquetas } from "../actions";

export const metadata: Metadata = { title: `Etiquetas — ${APP_NAME}` };

/** Generación y control de las etiquetas preimpresas (spec 011). */
export default async function EtiquetasPage() {
  if (!apruebaTRD(await rolDelUsuario())) redirect("/correspondencia");
  const [oficinas, lotes] = await Promise.all([
    listOficinas(),
    listLotesEtiquetas(),
  ]);
  const nombres = new Map(
    oficinas.map((o) => [o.id, `${o.codigo} · ${o.nombre}`]),
  );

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
          <CardTitle className="text-base">Generar etiquetas</CardTitle>
          <p className="text-sm text-muted-foreground">
            Cada hoja trae {NUMEROS_POR_HOJA} números, con dos etiquetas por
            número: una para la comunicación que nos traen y otra para la copia
            que se llevan como recibido.
          </p>
        </CardHeader>
        <CardContent>
          <FormAccion
            accion={generarEtiquetas}
            boton="Generar e imprimir"
            abrir
            ruta="/correspondencia/etiqueta"
          >
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <CampoSelect
                nombre="oficina_id"
                etiqueta="Dependencia"
                vacio="Elegir dependencia…"
                opciones={oficinas
                  .filter((o) => o.activo)
                  .map((o) => ({
                    id: o.id,
                    nombre: `${o.codigo} · ${o.nombre}`,
                  }))}
                obligatorio
              />
              <Campo
                nombre="hojas"
                etiqueta="Número de hojas"
                type="number"
                min={1}
                max={MAX_HOJAS}
                required
                defaultValue={1}
              />
            </div>
          </FormAccion>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Lotes generados</CardTitle>
        </CardHeader>
        <CardContent>
          {lotes.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              Aún no se han generado etiquetas.
            </p>
          ) : (
            <ul className="divide-y text-sm">
              {lotes.map((l) => (
                <li
                  key={l.lote}
                  className="flex flex-wrap items-center justify-between gap-3 py-3"
                >
                  <div className="min-w-0">
                    <p className="font-medium">{nombres.get(l.oficina_id)}</p>
                    <p className="break-words">
                      {l.primera} a {l.ultima}
                    </p>
                    <p className="text-xs text-muted-foreground">
                      {fechaCorta(l.creado_en)} · {l.creado_por_nombre} ·{" "}
                      {l.total - l.usadas - l.anuladas} sin registrar de{" "}
                      {l.total}
                      {l.anuladas > 0 && ` · ${l.anuladas} anuladas`}
                    </p>
                  </div>
                  <Button asChild size="sm" variant="outline">
                    <Link href={`/correspondencia/etiqueta/${l.lote}`}>
                      <Printer className="size-4" />
                      Imprimir
                    </Link>
                  </Button>
                </li>
              ))}
            </ul>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">
            Anular una etiqueta dañada o perdida
          </CardTitle>
          <p className="text-sm text-muted-foreground">
            El número no se reutiliza; el motivo deja explicado el salto en el
            consecutivo.
          </p>
        </CardHeader>
        <CardContent>
          <FormAccion
            accion={anularEtiqueta}
            boton="Anular etiqueta"
            variante="destructive"
            confirmar="La anulación no se puede deshacer. ¿Continuar?"
            limpiar
          >
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <Campo
                nombre="radicado"
                etiqueta="Número de la etiqueta"
                required
                autoComplete="off"
                className="font-mono uppercase"
              />
              <Campo nombre="motivo" etiqueta="Motivo" required />
            </div>
          </FormAccion>
        </CardContent>
      </Card>
    </div>
  );
}

import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ArrowLeft, Trash2 } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { diaISO } from "@/lib/fechas";
import { apruebaTRD } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { fechaDia } from "@/lib/correspondencia";
import {
  listFestivos,
  listPlazos,
  listVentanillaIds,
} from "@/services/correspondencia";
import { listAprobadores } from "@/services/aprobaciones-registros";
import { Campo, CampoSelect } from "@/components/correspondencia-campos";
import { FormAccion } from "@/components/correspondencia-formularios";
import { Tabs } from "@/components/tabs";
import { Input } from "@/components/ui/input";
import { SubmitIcon } from "@/components/ui/submit-button";
import {
  agregarFestivo,
  agregarVentanilla,
  guardarPlazo,
  quitarFestivo,
  quitarVentanilla,
} from "./actions";

export const metadata: Metadata = {
  title: `Parámetros de correspondencia — ${APP_NAME}`,
};

export default async function ParametrosPage({
  searchParams,
}: {
  searchParams: Promise<{ anio?: string }>;
}) {
  if (!apruebaTRD(await rolDelUsuario())) redirect("/correspondencia");
  const { anio: anioParam } = await searchParams;
  const pedido = Number(anioParam);
  const anio =
    Number.isInteger(pedido) && pedido >= 2000 && pedido <= 2100
      ? pedido
      : Number(diaISO(new Date()).slice(0, 4));
  const [plazos, festivos, ventanillaIds, usuarios] = await Promise.all([
    listPlazos(),
    listFestivos(anio),
    listVentanillaIds(),
    listAprobadores(),
  ]);

  const ventanilla = (
    <div className="flex flex-col gap-4">
      <p className="text-sm text-muted-foreground">
        Usuarios que radican, reparten y dan salida. Ven toda la
        correspondencia. Los administradores ya pueden hacerlo sin estar aquí.
      </p>
      {ventanillaIds.length > 0 && (
        <ul className="divide-y rounded-md border text-sm">
          {ventanillaIds.map((id) => (
            <li
              key={id}
              className="flex items-center justify-between px-4 py-2"
            >
              {usuarios.find((u) => u.id === id)?.nombre ?? "Usuario inactivo"}
              <form action={quitarVentanilla}>
                <input type="hidden" name="usuario_id" value={id} />
                <SubmitIcon
                  aria-label="Quitar de la ventanilla"
                  confirmar="¿Quitar a este usuario de la ventanilla?"
                  className="text-muted-foreground hover:text-destructive"
                >
                  <Trash2 className="size-4" />
                </SubmitIcon>
              </form>
            </li>
          ))}
        </ul>
      )}
      <FormAccion accion={agregarVentanilla} boton="Agregar" limpiar>
        <CampoSelect
          nombre="usuario_id"
          etiqueta="Usuario"
          vacio="Elegir usuario…"
          opciones={usuarios.filter((u) => !ventanillaIds.includes(u.id))}
          obligatorio
        />
      </FormAccion>
    </div>
  );

  const pestanaPlazos = (
    <div className="flex flex-col gap-4">
      <p className="text-sm text-muted-foreground">
        Plazos de la Ley 1755 de 2015, en días hábiles. Un cambio se aplica a lo
        que se radique desde ahora.
      </p>
      {plazos.map((p) => (
        <div key={p.id} className="rounded-md border p-4">
          <FormAccion accion={guardarPlazo} boton="Guardar" variante="outline">
            <input type="hidden" name="id" value={p.id} />
            <div className="flex flex-wrap items-center gap-3">
              <Input
                name="nombre"
                aria-label="Nombre del plazo"
                defaultValue={p.nombre}
                required
                className="min-w-48 flex-1"
              />
              <Input
                name="dias_habiles"
                type="number"
                min={1}
                max={365}
                aria-label="Días hábiles"
                defaultValue={p.dias_habiles}
                required
                className="w-24"
              />
              <label className="flex items-center gap-2 text-sm">
                <input
                  type="checkbox"
                  name="activo"
                  defaultChecked={p.activo}
                  className="size-4 accent-primary"
                />
                Activo
              </label>
            </div>
          </FormAccion>
        </div>
      ))}
      <FormAccion accion={guardarPlazo} boton="Agregar plazo" limpiar>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <Campo nombre="nombre" etiqueta="Nuevo plazo" required />
          <Campo
            nombre="dias_habiles"
            etiqueta="Días hábiles"
            type="number"
            min={1}
            max={365}
            required
          />
        </div>
      </FormAccion>
    </div>
  );

  const pestanaFestivos = (
    <div className="flex flex-col gap-4">
      <div className="flex items-center gap-4 text-sm">
        <Link
          href={`/correspondencia/parametros?anio=${anio - 1}`}
          className="text-primary hover:underline"
        >
          {anio - 1}
        </Link>
        <span className="font-semibold">{anio}</span>
        <Link
          href={`/correspondencia/parametros?anio=${anio + 1}`}
          className="text-primary hover:underline"
        >
          {anio + 1}
        </Link>
      </div>
      {festivos.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          No hay festivos cargados para {anio}: los plazos solo descontarán
          fines de semana.
        </p>
      ) : (
        <ul className="divide-y rounded-md border text-sm">
          {festivos.map((f) => (
            <li
              key={f.fecha}
              className="flex items-center justify-between px-4 py-2"
            >
              <span>
                {fechaDia(f.fecha)} — {f.nombre}
              </span>
              <form action={quitarFestivo}>
                <input type="hidden" name="fecha" value={f.fecha} />
                <SubmitIcon
                  aria-label={`Quitar ${f.nombre}`}
                  confirmar="¿Quitar este festivo?"
                  className="text-muted-foreground hover:text-destructive"
                >
                  <Trash2 className="size-4" />
                </SubmitIcon>
              </form>
            </li>
          ))}
        </ul>
      )}
      <FormAccion accion={agregarFestivo} boton="Agregar día no hábil" limpiar>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <Campo nombre="fecha" etiqueta="Fecha" type="date" required />
          <Campo nombre="nombre" etiqueta="Motivo" required />
        </div>
      </FormAccion>
    </div>
  );

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4">
      <Link
        href="/correspondencia"
        className="flex items-center gap-1.5 text-sm text-muted-foreground hover:text-foreground"
      >
        <ArrowLeft className="size-4" />
        Volver a la bandeja
      </Link>
      <Tabs
        defaultId={anioParam ? "festivos" : undefined}
        tabs={[
          { id: "ventanilla", label: "Ventanilla", content: ventanilla },
          { id: "plazos", label: "Plazos", content: pestanaPlazos },
          { id: "festivos", label: "Festivos", content: pestanaFestivos },
        ]}
      />
    </div>
  );
}

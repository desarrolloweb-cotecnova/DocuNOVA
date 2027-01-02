import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { apruebaTRD } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { calendarConfigurado } from "@/lib/calendar";
import { listTiposReunion } from "@/services/reuniones";
import { FormTipoReunion } from "@/components/reunion-acciones";
import { Volver } from "@/components/volver";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

export const metadata: Metadata = {
  title: `Parámetros de reuniones — ${APP_NAME}`,
};

export default async function ParametrosReunionesPage() {
  if (!apruebaTRD(await rolDelUsuario())) redirect("/reuniones");
  const tipos = await listTiposReunion();
  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4">
      <Volver href="/reuniones" />
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Tipos de reunión</CardTitle>
          <p className="text-sm text-muted-foreground">
            Cada tipo lleva su propio consecutivo de actas por proceso y año. Un
            tipo inactivo no se ofrece al programar.
          </p>
        </CardHeader>
        <CardContent className="flex flex-col gap-3">
          {tipos.map((t) => (
            <FormTipoReunion key={t.id} tipo={t} />
          ))}
          <div className="border-t pt-3">
            <FormTipoReunion />
          </div>
        </CardContent>
      </Card>
      <p className="text-sm text-muted-foreground">
        Google Calendar:{" "}
        {calendarConfigurado()
          ? "conectado."
          : "sin conectar. La guía está en docs/CALENDAR.md."}
      </p>
    </div>
  );
}

import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { diaISO } from "@/lib/fechas";
import { horaCorta } from "@/lib/reuniones";
import { calendarConfigurado } from "@/lib/calendar";
import { listUnidades } from "@/services/unidades";
import {
  getReunion,
  listDirectorio,
  listTiposReunion,
  puedeGestionarReunion,
} from "@/services/reuniones";
import { ReunionFormulario } from "@/components/reunion-formulario";
import { Volver } from "@/components/volver";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

export const metadata: Metadata = { title: `Modificar reunión — ${APP_NAME}` };

export default async function EditarReunionPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const [d, gestiona, tipos, unidades, directorio] = await Promise.all([
    getReunion(id),
    puedeGestionarReunion(id),
    listTiposReunion(),
    listUnidades(),
    listDirectorio(),
  ]);
  if (!d?.acta || !gestiona || d.r.estado !== "programada") {
    redirect(`/reuniones/${id}`);
  }
  const { r, acta, participantes } = d;
  const ids = (clase: string) =>
    participantes.flatMap((p) =>
      p.clase === clase && p.usuario_id ? [p.usuario_id] : [],
    );

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-4">
      <Volver href={`/reuniones/${id}`} />
      <Card>
        <CardHeader>
          <CardTitle>Modificar reunión</CardTitle>
          <p className="text-sm text-muted-foreground">
            Si cambias la fecha o la hora, los participantes deben confirmar de
            nuevo.
          </p>
        </CardHeader>
        <CardContent>
          <ReunionFormulario
            id={id}
            convocanteId={r.convocante_id}
            calendar={calendarConfigurado()}
            tipos={tipos.filter((t) => t.activo || t.id === r.tipo_id)}
            procesos={unidades.filter(
              (u) => (u.activo && u.tipo === "proceso") || u.id === r.unidad_id,
            )}
            directorio={directorio}
            festivos={[]}
            valores={{
              tipo_id: r.tipo_id,
              unidad_id: r.unidad_id,
              asunto: r.asunto,
              fecha: diaISO(new Date(r.inicio)),
              hora_inicio: horaCorta(r.inicio),
              hora_fin: horaCorta(r.fin),
              modalidad: r.modalidad,
              lugar: r.lugar ?? "",
              enlace: acta.enlace_virtual ?? "",
              encargado_id: r.encargado_id,
              convocados: ids("convocado"),
              invitados: ids("invitado"),
              externos: participantes
                .filter((p) => !p.usuario_id)
                .map((p) => ({
                  nombre: p.nombre,
                  cargo: p.cargo ?? "",
                  email: p.email ?? "",
                })),
              orden_dia: acta.orden_dia,
            }}
          />
        </CardContent>
      </Card>
    </div>
  );
}

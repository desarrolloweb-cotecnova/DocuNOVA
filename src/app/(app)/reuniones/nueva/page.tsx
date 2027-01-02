import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { diaISO } from "@/lib/fechas";
import { calendarConfigurado } from "@/lib/calendar";
import { getPerfilActual } from "@/services/perfiles";
import { listUnidades } from "@/services/unidades";
import {
  listDirectorio,
  listFestivos,
  listTiposReunion,
  puedeConvocar,
} from "@/services/reuniones";
import { ReunionFormulario } from "@/components/reunion-formulario";
import { Volver } from "@/components/volver";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

export const metadata: Metadata = { title: `Programar reunión — ${APP_NAME}` };

export default async function NuevaReunionPage() {
  const hoy = diaISO(new Date());
  const [convoca, perfil, tipos, unidades, directorio, festivos] =
    await Promise.all([
      puedeConvocar(),
      getPerfilActual(),
      listTiposReunion(),
      listUnidades(),
      listDirectorio(),
      listFestivos(hoy),
    ]);
  if (!convoca || !perfil) redirect("/reuniones");

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-4">
      <Volver href="/reuniones" />
      <Card>
        <CardHeader>
          <CardTitle>Programar reunión</CardTitle>
        </CardHeader>
        <CardContent>
          <ReunionFormulario
            convocanteId={perfil.usuario_id}
            calendar={calendarConfigurado()}
            tipos={tipos.filter((t) => t.activo)}
            procesos={unidades.filter((u) => u.activo && u.tipo === "proceso")}
            directorio={directorio}
            festivos={festivos}
            valores={{
              tipo_id: "",
              unidad_id: perfil.unidad_id ?? "",
              asunto: "",
              fecha: "",
              hora_inicio: "",
              hora_fin: "",
              modalidad: "presencial",
              lugar: "",
              enlace: "",
              encargado_id: perfil.usuario_id,
              convocados: [],
              invitados: [],
              externos: [],
              orden_dia: [""],
            }}
          />
        </CardContent>
      </Card>
    </div>
  );
}

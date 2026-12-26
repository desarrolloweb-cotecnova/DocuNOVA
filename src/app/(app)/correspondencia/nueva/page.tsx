import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ArrowLeft } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { creaRegistros } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { getPerfilActual } from "@/services/perfiles";
import { listOficinas } from "@/services/oficinas";
import {
  esVentanilla,
  getCorrespondencia,
  listPlazos,
  listResponsablesIds,
} from "@/services/correspondencia";
import {
  Campo,
  CampoMedio,
  CampoSelect,
  CampoTipo,
  CamposContenido,
  CamposProyecto,
} from "@/components/correspondencia-campos";
import {
  FormAccion,
  FormRadicar,
} from "@/components/correspondencia-formularios";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { guardarProyecto } from "../actions";

export const metadata: Metadata = {
  title: `Nueva comunicación — ${APP_NAME}`,
};

export default async function NuevaCorrespondenciaPage({
  searchParams,
}: {
  searchParams: Promise<{ sentido?: string; respuesta_a?: string }>;
}) {
  const { sentido, respuesta_a } = await searchParams;
  const ventanilla = await esVentanilla();

  let titulo: string;
  let contenido: React.ReactNode;

  if (sentido === "entrada" || sentido === "interna") {
    if (!ventanilla) redirect("/correspondencia");
    const plazos = (await listPlazos()).filter((p) => p.activo);
    titulo = sentido === "entrada" ? "Radicar entrada" : "Radicar interna";
    contenido = (
      <FormRadicar>
        <input type="hidden" name="sentido" value={sentido} />
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <Campo
            nombre="remitente"
            etiqueta={
              sentido === "entrada" ? "Remitente" : "Remitente (dependencia)"
            }
            required
          />
          <Campo nombre="destinatario" etiqueta="Destinatario" required />
        </div>
        <Campo
          nombre="contacto"
          etiqueta="Correo, teléfono o dirección del remitente (opcional)"
        />
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <CampoTipo />
          <CampoSelect
            nombre="plazo_id"
            etiqueta="Plazo de respuesta"
            vacio="Sin plazo legal"
            opciones={plazos.map((p) => ({
              id: p.id,
              nombre: `${p.nombre} (${p.dias_habiles} días hábiles)`,
            }))}
          />
          <CampoMedio etiqueta="Medio de recepción" />
        </div>
        <CamposContenido />
      </FormRadicar>
    );
  } else {
    if (!creaRegistros(await rolDelUsuario())) redirect("/correspondencia");
    const origen = respuesta_a ? await getCorrespondencia(respuesta_a) : null;
    if (respuesta_a && !origen) redirect("/correspondencia");

    if (origen) {
      titulo = `Responder ${origen.c.radicado}`;
      contenido = (
        <FormAccion accion={guardarProyecto} boton="Guardar proyecto" abrir>
          <input type="hidden" name="respuesta_a" value={origen.c.id} />
          <CamposProyecto
            c={{
              destinatario: origen.c.remitente,
              contacto: origen.c.contacto,
              asunto:
                `Respuesta a ${origen.c.radicado}: ${origen.c.asunto}`.slice(
                  0,
                  500,
                ),
            }}
          />
        </FormAccion>
      );
    } else {
      const [oficinas, responsables, perfil] = await Promise.all([
        listOficinas(),
        listResponsablesIds(),
        getPerfilActual(),
      ]);
      const propias = oficinas.filter(
        (o) =>
          o.activo &&
          (ventanilla ||
            responsables[o.id]?.includes(perfil?.usuario_id ?? "")),
      );
      titulo = "Proyectar salida";
      contenido =
        propias.length === 0 ? (
          <p className="text-sm text-muted-foreground">
            Para proyectar una salida debes ser responsable de una oficina.
            Pídele a un administrador que te asigne en Dependencias.
          </p>
        ) : (
          <FormAccion accion={guardarProyecto} boton="Guardar proyecto" abrir>
            <CampoSelect
              nombre="oficina_id"
              etiqueta="Oficina que emite"
              vacio={propias.length > 1 ? "Elegir oficina…" : undefined}
              valor={propias.length === 1 ? propias[0].id : ""}
              opciones={propias.map((o) => ({
                id: o.id,
                nombre: `${o.codigo} · ${o.nombre}`,
              }))}
              obligatorio
            />
            <CamposProyecto />
          </FormAccion>
        );
    }
  }

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4">
      <Link
        href={
          respuesta_a ? `/correspondencia/${respuesta_a}` : "/correspondencia"
        }
        className="flex items-center gap-1.5 text-sm text-muted-foreground hover:text-foreground"
      >
        <ArrowLeft className="size-4" />
        Volver
      </Link>
      <Card>
        <CardHeader>
          <CardTitle>{titulo}</CardTitle>
        </CardHeader>
        <CardContent>{contenido}</CardContent>
      </Card>
    </div>
  );
}

import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { ArrowLeft } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { TEXTO_CITA } from "@/lib/correspondencia";
import { diaISO } from "@/lib/fechas";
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
  CampoSelect,
  CampoTipo,
  CamposProyecto,
  CamposRecibida,
} from "@/components/correspondencia-campos";
import { CampoEtiqueta } from "@/components/campo-etiqueta";
import { FormAccion } from "@/components/correspondencia-formularios";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { guardarProyecto, radicar } from "../actions";

export const metadata: Metadata = {
  title: `Nueva comunicación — ${APP_NAME}`,
};

export default async function NuevaCorrespondenciaPage({
  searchParams,
}: {
  searchParams: Promise<{
    sentido?: string;
    respuesta_a?: string;
    etiqueta?: string;
  }>;
}) {
  const { sentido, respuesta_a, etiqueta } = await searchParams;
  const ventanilla = await esVentanilla();

  const avisoSalida = (
    <p className="text-sm text-muted-foreground">
      Al radicar obtienes el número. Cópialo en tu documento o correo junto con
      el texto: «{TEXTO_CITA}».
    </p>
  );
  let titulo: string;
  let contenido: React.ReactNode;

  if (!creaRegistros(await rolDelUsuario())) redirect("/correspondencia");

  const [oficinas, responsables, perfil] = await Promise.all([
    listOficinas(),
    listResponsablesIds(),
    getPerfilActual(),
  ]);
  // Oficinas en cuyo nombre puede radicar.
  const propias = oficinas.filter(
    (o) =>
      o.activo &&
      (ventanilla || responsables[o.id]?.includes(perfil?.usuario_id ?? "")),
  );
  const sinOficina = (
    <p className="text-sm text-muted-foreground">
      Para enviar comunicaciones debes ser responsable de una oficina. Pídele a
      un administrador que te asigne en Dependencias.
    </p>
  );

  if (sentido === "entrada") {
    const plazos = (await listPlazos()).filter((p) => p.activo);
    titulo = "Radicar entrada";
    contenido = (
      <FormAccion accion={radicar} boton="Radicar" abrir>
        <CampoEtiqueta
          inicial={etiqueta}
          oficinas={propias.map((o) => ({
            id: o.id,
            nombre: `${o.codigo} · ${o.nombre}`,
          }))}
        />
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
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
        </div>
        <CamposRecibida
          oficinas={oficinas}
          hoy={diaISO(new Date())}
          recibio={perfil?.nombre_completo ?? perfil?.email}
        />
      </FormAccion>
    );
  } else {
    const origen = respuesta_a ? await getCorrespondencia(respuesta_a) : null;
    if (respuesta_a && !origen) redirect("/correspondencia");

    if (origen) {
      titulo = `Responder ${origen.c.radicado}`;
      contenido = (
        <FormAccion accion={guardarProyecto} boton="Radicar" abrir>
          {avisoSalida}
          <input type="hidden" name="respuesta_a" value={origen.c.id} />
          <CamposProyecto
            c={{
              destinatario: origen.c.remitente,
              destinatario_tipo: origen.c.remitente_tipo,
              destinatario_documento: origen.c.remitente_documento,
              contacto:
                origen.c.contacto_correo ??
                origen.c.contacto_direccion ??
                origen.c.contacto ??
                origen.c.contacto_telefono,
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
      titulo = "Radicar salida";
      contenido =
        propias.length === 0 ? (
          sinOficina
        ) : (
          <FormAccion accion={guardarProyecto} boton="Radicar" abrir>
            {avisoSalida}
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

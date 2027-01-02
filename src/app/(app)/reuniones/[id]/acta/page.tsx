import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { diaISO, fechaHora } from "@/lib/fechas";
import {
  getReunion,
  getSeguimiento,
  puedeGestionarReunion,
} from "@/services/reuniones";
import { ActaEditor } from "@/components/acta-editor";
import { ResponderCambio } from "@/components/reunion-acciones";
import { Volver } from "@/components/volver";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

export const metadata: Metadata = { title: `Redactar acta — ${APP_NAME}` };

export default async function RedactarActaPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const [d, gestiona, { observaciones }] = await Promise.all([
    getReunion(id),
    puedeGestionarReunion(id),
    getSeguimiento(id),
  ]);
  if (!d?.acta || !gestiona || d.r.estado !== "en_acta") {
    redirect(`/reuniones/${id}`);
  }
  const cambios = observaciones.filter((o) => o.aceptada === null);

  return (
    <div className="mx-auto flex max-w-4xl flex-col gap-4">
      <Volver href={`/reuniones/${id}`} />
      <div>
        <h1 className="text-lg font-semibold">{d.r.asunto}</h1>
        <p className="text-sm text-muted-foreground">
          {d.r.tipo_nombre} · {fechaHora(d.r.inicio, { dateStyle: "long" })}
        </p>
      </div>
      {cambios.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">
              Cambios propuestos ({cambios.length})
            </CardTitle>
          </CardHeader>
          <CardContent>
            <ul className="divide-y">
              {cambios.map((o) => (
                <li key={o.id} className="py-3 text-sm">
                  <strong>{o.autor_nombre}</strong>
                  <p className="whitespace-pre-wrap">{o.texto}</p>
                  <ResponderCambio observacion={o.id} />
                </li>
              ))}
            </ul>
          </CardContent>
        </Card>
      )}
      <ActaEditor
        id={id}
        version={d.acta.version}
        inicial={d.acta.contenido}
        fecha={diaISO(new Date(d.r.inicio))}
      />
    </div>
  );
}

import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { fechaHora } from "@/lib/fechas";
import { requireAuth } from "@/lib/auth/guard";
import { tieneEtiqueta } from "@/lib/correspondencia";
import { esVentanilla, getCorrespondencia } from "@/services/correspondencia";
import { EtiquetaRadicado } from "@/components/etiqueta-radicado";

export const metadata: Metadata = {
  title: `Etiqueta — ${APP_NAME}`,
};

/** Etiqueta térmica de una entrada (spec 010). Fuera de (app): sin menú. */
export default async function EtiquetaPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  await requireAuth();
  const { id } = await params;
  const [datos, ventanilla] = await Promise.all([
    getCorrespondencia(id),
    esVentanilla(),
  ]);
  const c = datos?.c;
  if (!c?.radicado || !c.radicado_en || !ventanilla || !tieneEtiqueta(c)) {
    notFound();
  }

  return (
    <main className="min-h-screen bg-white p-6 text-black print:min-h-0 print:p-0">
      <EtiquetaRadicado
        radicado={c.radicado}
        lineas={[
          fechaHora(c.radicado_en, { dateStyle: "short", timeStyle: "short" }),
          `Folios: ${c.folios}`,
          ...(c.anexos ? [`Anexos: ${c.anexos}`] : []),
          `Para: ${c.destinatario}`,
          `Recibió: ${c.creado_por_nombre}`,
        ]}
      />
    </main>
  );
}

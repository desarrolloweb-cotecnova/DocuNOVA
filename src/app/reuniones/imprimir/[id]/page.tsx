import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { requireAuth } from "@/lib/auth/guard";
import { diaISO } from "@/lib/fechas";
import { getAprobaciones, getReunion } from "@/services/reuniones";
import { ActaDocumento } from "@/components/acta-documento";
import { ImprimirAlCargar } from "@/components/imprimir-al-cargar";

/** El título es el nombre que propone el navegador al guardar como PDF. */
export async function generateMetadata({
  params,
}: {
  params: Promise<{ id: string }>;
}): Promise<Metadata> {
  await requireAuth();
  const d = await getReunion((await params).id);
  if (!d?.acta) return { title: "Acta" };
  const { r } = d;
  const numero = r.consecutivo
    ? `${r.anio}-${String(r.consecutivo).padStart(3, "0")}`
    : "borrador";
  return {
    title: `Acta ${numero} ${r.tipo_nombre} ${diaISO(new Date(r.inicio))}`,
  };
}

/** Acta lista para imprimir. Fuera de (app): sin menú. */
export default async function ImprimirActaPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  await requireAuth();
  const { id } = await params;
  const d = await getReunion(id);
  if (!d?.acta) notFound();
  const aprobaciones = await getAprobaciones(id, d.acta.ronda);

  return (
    <main className="min-h-screen bg-white p-6 text-black print:p-0">
      <style>{`
        @page {
          size: letter; margin: 18mm 18mm 20mm;
          @bottom-right { content: "Página " counter(page) " de " counter(pages); font-size: 9pt; }
        }
        @media print { .no-print { display: none !important; } }
      `}</style>
      <div className="mx-auto max-w-[800px] print:max-w-none">
        <div className="no-print mb-6 flex items-center justify-between border-b pb-3">
          <p className="text-sm text-gray-600">
            Usa el diálogo del navegador para «Guardar como PDF».
          </p>
          <ImprimirAlCargar autoPrint={false} />
        </div>
        <ActaDocumento
          r={d.r}
          acta={d.acta.contenido}
          participantes={d.participantes}
          aprobaciones={d.r.estado === "en_acta" ? [] : aprobaciones}
          sha256={d.acta.sha256}
        />
      </div>
    </main>
  );
}

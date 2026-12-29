import type { Metadata } from "next";
import Image from "next/image";
import { notFound } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { fechaCorta, fechaHora } from "@/lib/fechas";
import { requireAuth } from "@/lib/auth/guard";
import { TIPO_CORRESPONDENCIA_LABELS } from "@/lib/correspondencia";
import {
  esVentanilla,
  getPlanilla,
  listEntregas,
} from "@/services/correspondencia";
import { ImprimirAlCargar } from "@/components/imprimir-al-cargar";

export const metadata: Metadata = {
  title: `Planilla para imprimir — ${APP_NAME}`,
};

/** Planilla «Correspondencia entregada» para firmar. Fuera de (app): sin menú. */
export default async function ImprimirPlanillaPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  await requireAuth();
  const { id } = await params;
  const [ventanilla, p] = await Promise.all([esVentanilla(), getPlanilla(id)]);
  if (!ventanilla || !p) notFound();
  const filas = await listEntregas(p.id);

  return (
    <main className="min-h-screen bg-white p-6 text-black print:min-h-0 print:p-0">
      <style>{`
        @page { size: letter landscape; margin: 12mm; }
        @media print {
          .no-print { display: none !important; }
          html, body { height: auto !important; min-height: 0 !important; background: white !important; }
        }
        .planilla { border-collapse: collapse; width: 100%; font-size: 11px; table-layout: fixed; }
        .planilla th, .planilla td { border: 1px solid #333; padding: 4px 6px; overflow-wrap: anywhere; }
        .planilla th { background: #00602F; color: white; text-align: left; print-color-adjust: exact; }
        .planilla tr { break-inside: avoid; }
        .planilla td { height: 13mm; }
      `}</style>
      <div className="no-print mb-4 flex items-center justify-between border-b pb-3">
        <p className="text-sm text-gray-600">
          Hoja carta horizontal. Después de recoger las firmas, escanéala y
          adjúntala a la planilla.
        </p>
        <ImprimirAlCargar />
      </div>
      <header className="mb-3 flex flex-wrap items-center gap-4">
        <Image
          src="/docunova-logo.png"
          alt="DocuNOVA"
          width={120}
          height={38}
          priority
        />
        <div className="flex-1">
          <h1 className="text-lg font-bold">Correspondencia entregada</h1>
          <p className="text-xs">Cotecnova · Ventanilla única</p>
        </div>
        <p className="text-right text-xs">
          <span className="block text-base font-bold">{p.numero}</span>
          {fechaHora(p.creado_en, { dateStyle: "short", timeStyle: "short" })}
        </p>
      </header>
      {/* Sin asunto: la planilla firmada la ven todos los que figuran en ella. */}
      <div className="overflow-x-auto print:overflow-visible">
        <table className="planilla min-w-[900px] print:min-w-0">
          <thead>
            <tr>
              <th style={{ width: "11%" }}>Radicado</th>
              <th style={{ width: "8%" }}>Tipo</th>
              <th style={{ width: "10%" }}>Referencia</th>
              <th style={{ width: "8%" }}>Fecha</th>
              <th style={{ width: "14%" }}>Remitente</th>
              <th style={{ width: "14%" }}>Destinatario</th>
              <th style={{ width: "11%" }}>Dependencia</th>
              <th style={{ width: "15%" }}>Recibido (nombre y firma)</th>
              <th style={{ width: "9%" }}>Fecha recibido</th>
            </tr>
          </thead>
          <tbody>
            {filas.map((c) => (
              <tr key={c.id}>
                <td className="font-semibold">{c.radicado}</td>
                <td>{TIPO_CORRESPONDENCIA_LABELS[c.tipo]}</td>
                <td>{c.referencia}</td>
                <td>
                  {fechaCorta(c.radicado_en!)}
                  <br />
                  {fechaHora(c.radicado_en!, {
                    hour: "2-digit",
                    minute: "2-digit",
                    hourCycle: "h23",
                  })}
                </td>
                <td>{c.remitente}</td>
                <td>{c.destinatario}</td>
                <td>{c.dependencia}</td>
                <td />
                <td />
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </main>
  );
}

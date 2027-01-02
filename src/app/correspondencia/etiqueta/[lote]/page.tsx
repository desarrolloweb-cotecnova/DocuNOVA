import type { Metadata } from "next";
import Link from "next/link";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import { APP_NAME } from "@/lib/config";
import { requireAuth } from "@/lib/auth/guard";
import { getLoteEtiquetas } from "@/services/correspondencia";
import { HojasEtiquetas } from "@/components/hojas-etiquetas";

export const metadata: Metadata = {
  title: `Etiquetas para imprimir — ${APP_NAME}`,
};

/** Dirección pública que se imprime en el QR. */
async function direccionSitio(): Promise<string> {
  const fija = process.env.NEXT_PUBLIC_SITE_URL?.trim().replace(/\/+$/, "");
  if (fija) return fija;
  const h = await headers();
  const host = h.get("x-forwarded-host") ?? h.get("host") ?? "localhost:3000";
  const protocolo = h.get("x-forwarded-proto")?.split(",")[0] ?? "https";
  return `${protocolo}://${host}`;
}

/** Hojas de un lote de etiquetas (spec 011). Fuera de (app): sin menú. */
export default async function ImprimirEtiquetasPage({
  params,
}: {
  params: Promise<{ lote: string }>;
}) {
  await requireAuth();
  const { lote } = await params;
  const etiquetas = await getLoteEtiquetas(lote);
  if (etiquetas.length === 0) notFound();

  return (
    <main className="min-h-screen bg-white p-6 text-black print:min-h-0 print:p-0">
      <Link
        href="/correspondencia/etiquetas"
        className="no-print mb-4 inline-block text-sm text-[#00602F] hover:underline"
      >
        Volver a etiquetas
      </Link>
      <HojasEtiquetas
        sitio={await direccionSitio()}
        // Lo registrado o anulado sale en blanco: no se repite un número.
        numeros={etiquetas.map((e) =>
          e.usada_en || e.anulada_en ? null : e.radicado,
        )}
      />
    </main>
  );
}

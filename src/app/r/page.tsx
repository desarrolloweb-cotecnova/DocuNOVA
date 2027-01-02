import type { Metadata } from "next";
import Link from "next/link";
import { fechaCorta } from "@/lib/fechas";
import {
  fechaDia,
  radicadoExacto,
  type ConsultaRadicado,
} from "@/lib/correspondencia";
import { createClient } from "@/lib/supabase/server";
import { consultarRadicado } from "@/services/correspondencia";
import { Button } from "@/components/ui/button";
import { ConsultaRadicadoForm } from "@/components/consulta-radicado";
import { PortalPublico, TarjetaPortal } from "@/components/portal-publico";

export const metadata: Metadata = {
  title: "Consulta tu radicado — Cotecnova",
  robots: { index: false, follow: false },
  // El número da acceso a la consulta: que no viaje a otros sitios.
  referrer: "no-referrer",
};

const MENSAJES: Record<ConsultaRadicado["estado"], string> = {
  sin_registrar:
    "Recibimos tu comunicación. Su registro en el sistema está pendiente; consulta de nuevo más tarde.",
  radicada: "Recibida. Está por asignar a la dependencia encargada.",
  en_tramite: "En trámite en la dependencia encargada.",
  respondida: "Respondida.",
  cerrada: "Trámite finalizado.",
  anulada: "Radicado anulado. Comunícate con la institución.",
};

/** Consulta pública de una entrada (spec 011): sin sesión y sin datos personales. */
export default async function ConsultaPage({
  searchParams,
}: {
  searchParams: Promise<{ n?: string | string[] }>;
}) {
  const { n } = await searchParams;
  const escrito = typeof n === "string" ? n.trim().slice(0, 100) : "";
  const radicado = radicadoExacto(escrito);

  let c: ConsultaRadicado | null = null;
  let error = "";
  if (escrito) {
    try {
      c = radicado ? await consultarRadicado(radicado) : null;
      if (!c) {
        error =
          "No encontramos ese radicado. Solo se consulta lo que radicaste ante Cotecnova: escríbelo tal como aparece en tu etiqueta o comprobante, con los cuatro caracteres finales.";
      }
    } catch {
      error = "No pudimos hacer la consulta. Inténtalo en unos minutos.";
    }
  }
  // El personal que lee el QR con su celular pasa directo a registrarla.
  let conSesion = false;
  if (c?.estado === "sin_registrar") {
    const { data } = await (await createClient()).auth.getUser();
    conSesion = data.user !== null;
  }

  const etapas = c
    ? [
        { nombre: "Recibida", fecha: c.recibida && fechaDia(c.recibida) },
        {
          nombre: "Registrada",
          fecha: c.registrada && fechaCorta(c.registrada),
        },
        { nombre: "Asignada", fecha: c.asignada && fechaCorta(c.asignada) },
        {
          nombre:
            c.estado === "respondida"
              ? "Respondida"
              : c.estado === "anulada"
                ? "Anulada"
                : "Finalizada",
          fecha: c.finalizada && fechaCorta(c.finalizada),
        },
      ].filter((e) => e.fecha)
    : [];

  return (
    <PortalPublico
      titulo="Consulta tu"
      acento="radicado"
      descripcion="Mira en qué va lo que radicaste en la ventanilla física o en la virtual."
    >
      <div className="mx-auto max-w-xl">
        <TarjetaPortal titulo="Estado de tu trámite">
          <div className="flex flex-col gap-5">
            <ConsultaRadicadoForm inicial={radicado ?? escrito} />

            {error && (
              <p role="alert" className="text-sm text-destructive">
                {error}
              </p>
            )}

            {c && (
              <div className="flex flex-col gap-3 border-t pt-4 text-sm">
                <p className="text-base font-medium">{MENSAJES[c.estado]}</p>
                {c.dependencia && (
                  <p>
                    <span className="text-muted-foreground">Dependencia: </span>
                    {c.dependencia}
                  </p>
                )}
                {etapas.length > 0 && (
                  <ol className="divide-y">
                    {etapas.map((e) => (
                      <li key={e.nombre} className="flex justify-between py-2">
                        <span>{e.nombre}</span>
                        <span className="text-muted-foreground tabular-nums">
                          {e.fecha}
                        </span>
                      </li>
                    ))}
                  </ol>
                )}
                {conSesion && (
                  <Button asChild variant="outline">
                    <Link
                      href={`/correspondencia/nueva?sentido=entrada&etiqueta=${c.radicado}`}
                    >
                      Registrar esta entrada
                    </Link>
                  </Button>
                )}
              </div>
            )}
          </div>
        </TarjetaPortal>
      </div>
    </PortalPublico>
  );
}

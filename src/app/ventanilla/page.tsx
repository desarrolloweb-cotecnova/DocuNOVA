import type { Metadata } from "next";
import { ventanillaDisponible } from "@/services/ventanilla";
import { ConsultaRadicadoForm } from "@/components/consulta-radicado";
import { PortalPublico, TarjetaPortal } from "@/components/portal-publico";
import { RadicarVirtual } from "@/components/radicar-virtual";

export const metadata: Metadata = {
  title: "Ventanilla virtual — Cotecnova",
  description:
    "Radica documentos dirigidos a Cotecnova y consulta el estado de tu radicado.",
};
// Lo que hay configurado se decide al atender, no al compilar.
export const dynamic = "force-dynamic";
// Revisar los archivos y enviar el correo puede tardar.
export const maxDuration = 60;

export default function VentanillaPage() {
  return (
    <PortalPublico
      titulo="Ventanilla"
      acento="virtual"
      descripcion="Radica aquí lo mismo que traerías a nuestra ventanilla. No necesitas usuario ni correo institucional."
    >
      <div className="grid items-start gap-6 lg:grid-cols-[1fr_20rem]">
        <TarjetaPortal titulo="Radica un documento">
          {ventanillaDisponible() ? (
            <RadicarVirtual />
          ) : (
            <p>
              La radicación en línea no está disponible en este momento. Puedes
              radicar en nuestra ventanilla: Calle 10 No. 3-95, Cartago.
            </p>
          )}
        </TarjetaPortal>
        <div className="print:hidden">
          <TarjetaPortal titulo="Consulta tu radicado">
            <ConsultaRadicadoForm />
            <p className="mt-4 text-sm text-muted-foreground">
              Sirve para lo que radicaste aquí y para lo que entregaste en
              físico. Escribe el número completo.
            </p>
          </TarjetaPortal>
        </div>
      </div>
    </PortalPublico>
  );
}

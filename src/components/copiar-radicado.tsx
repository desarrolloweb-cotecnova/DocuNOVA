"use client";

import { useState } from "react";
import { Check, Copy } from "lucide-react";
import { Button } from "@/components/ui/button";

/** Copia el número de radicado al portapapeles. */
export function CopiarRadicado({
  radicado,
  compacto,
}: {
  radicado: string;
  /** Solo el icono, para las filas de la bandeja. */
  compacto?: boolean;
}) {
  const [estado, setEstado] = useState<"" | "Copiado" | "No se pudo copiar">(
    "",
  );
  const Icono = estado === "Copiado" ? Check : Copy;

  return (
    <Button
      type="button"
      size="sm"
      variant={compacto ? "ghost" : "outline"}
      className={compacto ? "-my-1.5 ml-1 size-7 p-0 align-middle" : undefined}
      aria-label={`Copiar ${radicado}`}
      title={estado || `Copiar ${radicado}`}
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(radicado);
          setEstado("Copiado");
        } catch {
          setEstado("No se pudo copiar");
        }
        setTimeout(() => setEstado(""), 2000);
      }}
    >
      <Icono className="size-4" />
      <span aria-live="polite" className={compacto ? "sr-only" : undefined}>
        {estado || (compacto ? "" : "Copiar radicado")}
      </span>
    </Button>
  );
}

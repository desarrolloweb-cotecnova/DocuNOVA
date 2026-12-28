"use client";

import { useState, useSyncExternalStore } from "react";
import { QRCodeSVG } from "qrcode.react";
import { ImprimirAlCargar } from "@/components/imprimir-al-cargar";
import {
  MEDIDAS,
  distribuir,
  leerMedida,
  medidaValida,
  type Medida,
} from "@/lib/etiqueta";

const CLAVE = "docunova-etiqueta";
const texto = (m: Medida) => `${m.ancho}x${m.alto}`;

function suscribir(avisar: () => void) {
  window.addEventListener("storage", avisar);
  return () => window.removeEventListener("storage", avisar);
}

/**
 * Etiqueta a tamaño real. La medida se guarda en el equipo, no en la cuenta:
 * depende del rollo de la impresora que tenga conectada.
 */
export function EtiquetaRadicado({
  radicado,
  lineas,
}: {
  radicado: string;
  /** Datos bajo el radicado, del más al menos importante. */
  lineas: string[];
}) {
  const guardada = useSyncExternalStore(
    suscribir,
    () => localStorage.getItem(CLAVE),
    () => null,
  );
  const [elegida, setElegida] = useState<Medida | null>(null);
  const pedida = elegida ?? leerMedida(guardada);
  const valida = medidaValida(pedida);
  const medida = valida ? pedida : leerMedida(guardada);
  const d = distribuir(medida);

  const elegir = (m: Medida) => {
    setElegida(m);
    if (medidaValida(m)) localStorage.setItem(CLAVE, texto(m));
  };

  return (
    <>
      <style>{`
        @page { size: ${medida.ancho}mm ${medida.alto}mm; margin: 0; }
        @media print {
          .no-print { display: none !important; }
          html, body { height: auto !important; min-height: 0 !important; background: white !important; }
        }
      `}</style>

      <div className="no-print mb-6 flex flex-col gap-4 border-b pb-4 text-sm">
        <div className="flex flex-wrap items-end gap-3">
          <label className="flex flex-col gap-1">
            Tamaño del rollo
            <select
              className="h-9 rounded-md border bg-white px-2"
              value={
                MEDIDAS.map(texto).includes(texto(pedida)) ? texto(pedida) : ""
              }
              onChange={(e) => {
                if (e.target.value) elegir(leerMedida(e.target.value));
              }}
            >
              <option value="">Otra medida</option>
              {MEDIDAS.map((m) => (
                <option key={texto(m)} value={texto(m)}>
                  {m.ancho} × {m.alto} mm
                </option>
              ))}
            </select>
          </label>
          {(["ancho", "alto"] as const).map((lado) => (
            <label key={lado} className="flex flex-col gap-1">
              {lado === "ancho" ? "Ancho (mm)" : "Alto (mm)"}
              <input
                type="number"
                className="h-9 w-24 rounded-md border px-2"
                value={pedida[lado] || ""}
                onChange={(e) =>
                  elegir({ ...pedida, [lado]: Number(e.target.value) })
                }
              />
            </label>
          ))}
          <ImprimirAlCargar
            autoPrint={false}
            className="h-9 rounded-md bg-[#00602F] px-4 font-medium text-white hover:bg-[#004d25]"
          />
        </div>
        {!valida && (
          <p role="alert" className="text-red-700">
            Usa un ancho entre 40 y 150 mm y un alto entre 20 y 150 mm.
          </p>
        )}
        <p className="text-gray-600">
          En el diálogo elige la impresora de etiquetas, el mismo tamaño de
          papel, márgenes «Ninguno» y escala 100 %. La medida se recuerda en
          este equipo.
        </p>
      </div>

      <div
        data-testid="etiqueta"
        className="flex overflow-hidden bg-white font-sans text-black outline outline-gray-300 print:outline-none"
        style={{
          width: `${medida.ancho}mm`,
          height: `${medida.alto}mm`,
          padding: `${d.margen}mm`,
          gap: `${d.margen}mm`,
          lineHeight: d.interlinea,
          fontSize: `${d.texto}mm`,
        }}
      >
        <QRCodeSVG
          value={radicado}
          level="M"
          title={`Código QR de ${radicado}`}
          className="shrink-0"
          style={{ width: `${d.qr}mm`, height: `${d.qr}mm` }}
        />
        <div className="min-w-0 flex-1">
          <p className="truncate font-semibold">COTECNOVA · Recibido</p>
          <p
            className="font-bold whitespace-nowrap"
            style={{ fontSize: `${d.radicado}mm` }}
          >
            {radicado}
          </p>
          {lineas.slice(0, d.lineas - 1).map((l) => (
            <p key={l} className="truncate">
              {l}
            </p>
          ))}
        </div>
      </div>
    </>
  );
}

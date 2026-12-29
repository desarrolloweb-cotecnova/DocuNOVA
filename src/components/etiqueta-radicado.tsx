"use client";

import { useState, useSyncExternalStore } from "react";
import { QRCodeSVG } from "qrcode.react";
import { ImprimirAlCargar } from "@/components/imprimir-al-cargar";
import {
  ENCABEZADO,
  MEDIDAS,
  distribuir,
  leerMedida,
  medidaValida,
  repartirRenglones,
  type Medida,
} from "@/lib/etiqueta";
import { cn } from "@/lib/utils";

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
  // Una para la copia de quien entrega y otra para la que se queda.
  const [copias, setCopias] = useState(2);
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
          <label className="flex flex-col gap-1">
            Copias
            <select
              className="h-9 rounded-md border bg-white px-2"
              value={copias}
              onChange={(e) => setCopias(Number(e.target.value))}
            >
              {[1, 2, 3, 4].map((n) => (
                <option key={n}>{n}</option>
              ))}
            </select>
          </label>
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

      <div className="overflow-x-auto p-0.5 print:overflow-visible print:p-0">
        {Array.from({ length: copias }, (_, n) => (
          <div
            key={n}
            data-testid="etiqueta"
            className={cn(
              "flex overflow-hidden bg-white font-sans text-black outline outline-gray-300 print:outline-none",
              n > 0 && "hidden break-before-page print:flex",
            )}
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
              <p
                className="font-semibold whitespace-nowrap"
                style={{ fontSize: `${d.encabezado}mm` }}
              >
                {ENCABEZADO}
              </p>
              <p
                className="font-bold whitespace-nowrap"
                style={{ fontSize: `${d.radicado}mm` }}
              >
                {radicado}
              </p>
              {repartirRenglones(lineas, medida).map(({ texto, renglones }) => (
                <p
                  key={texto}
                  className={renglones === 2 ? "line-clamp-2" : "truncate"}
                >
                  {texto}
                </p>
              ))}
            </div>
          </div>
        ))}
      </div>
    </>
  );
}

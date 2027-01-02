"use client";

import { useState, useSyncExternalStore } from "react";
import { QRCodeSVG } from "qrcode.react";
import { ImprimirAlCargar } from "@/components/imprimir-al-cargar";
import {
  AJUSTE_INICIAL,
  ESCUDO,
  HOJA,
  NUMEROS_POR_HOJA,
  ajusteValido,
  enGrupos,
  leerAjuste,
  letraRadicado,
  type Ajuste,
} from "@/lib/etiqueta";

const CLAVE = "docunova-hoja-etiquetas";
const MARGEN = 2;
const ANCHO_UTIL = HOJA.etiqueta.ancho - MARGEN * 2;

const CAMPOS: Record<keyof Ajuste, string> = {
  izquierda: "Margen izquierdo",
  arriba: "Margen superior",
  entreColumnas: "Entre columnas",
  entreFilas: "Entre filas",
};

function suscribir(avisar: () => void) {
  window.addEventListener("storage", avisar);
  return () => window.removeEventListener("storage", avisar);
}

/** Renglón para escribir a mano. */
function Renglon({ nombre }: { nombre: string }) {
  return (
    <p className="flex items-end gap-[0.5mm]" style={{ height: "5mm" }}>
      <span style={{ fontSize: "1.9mm" }}>{nombre}:</span>
      <span className="flex-1 border-b border-black" />
    </p>
  );
}

function Etiqueta({
  radicado,
  copia,
  sitio,
}: {
  radicado: string;
  copia: string;
  sitio: string;
}) {
  return (
    <div
      data-testid="etiqueta"
      className="flex h-full flex-col justify-between overflow-hidden font-sans text-black"
      style={{ padding: `1.5mm ${MARGEN}mm`, lineHeight: 1.1 }}
    >
      <div className="flex items-center justify-between">
        <span
          className="flex items-center font-bold"
          style={{ gap: "1mm", fontSize: "2.5mm" }}
        >
          {/* eslint-disable-next-line @next/next/no-img-element -- se imprime a tamaño real */}
          <img src={ESCUDO} alt="" style={{ height: "4.5mm" }} />
          COTECNOVA
        </span>
        <span style={{ fontSize: "1.9mm" }}>{copia}</span>
      </div>
      <p
        className="font-bold whitespace-nowrap"
        style={{ fontSize: `${letraRadicado(radicado, ANCHO_UTIL)}mm` }}
      >
        {radicado}
      </p>
      <div className="flex" style={{ gap: "1.5mm" }}>
        <QRCodeSVG
          value={`${sitio}/r?n=${radicado}`}
          level="L"
          title={`Consulta de ${radicado}`}
          className="shrink-0"
          style={{ width: "12mm", height: "12mm" }}
        />
        <div className="flex min-w-0 flex-1 flex-col justify-between">
          <Renglon nombre="Fecha" />
          <Renglon nombre="Recibe" />
          <p style={{ fontSize: "1.5mm" }}>Consulta aquí tu trámite</p>
        </div>
      </div>
    </div>
  );
}

/**
 * Hojas de etiquetas a tamaño real: cada número sale dos veces, una al lado de la
 * otra. El ajuste se guarda en el equipo porque depende de su impresora.
 */
export function HojasEtiquetas({
  numeros,
  sitio,
}: {
  /** En orden; null deja el par en blanco. */
  numeros: (string | null)[];
  sitio: string;
}) {
  const guardado = useSyncExternalStore(
    suscribir,
    () => localStorage.getItem(CLAVE),
    () => null,
  );
  const [editado, setEditado] = useState<Ajuste | null>(null);
  const [prueba, setPrueba] = useState(false);
  const pedido = editado ?? leerAjuste(guardado);
  const valido = ajusteValido(pedido);
  const a = valido ? pedido : leerAjuste(guardado);
  const hojas = enGrupos(numeros, NUMEROS_POR_HOJA);

  const ajustar = (nuevo: Ajuste) => {
    setEditado(nuevo);
    if (ajusteValido(nuevo)) localStorage.setItem(CLAVE, JSON.stringify(nuevo));
  };

  return (
    <>
      <style>{`
        @page { size: ${HOJA.ancho}mm ${HOJA.alto}mm; margin: 0; }
        @media print {
          .no-print { display: none !important; }
          html, body { height: auto !important; min-height: 0 !important; background: white !important; }
        }
      `}</style>

      <div className="no-print mb-6 flex flex-col gap-4 border-b pb-4 text-sm">
        <div className="flex flex-wrap items-end gap-3">
          {(Object.keys(CAMPOS) as (keyof Ajuste)[]).map((campo) => (
            <label key={campo} className="flex flex-col gap-1">
              {CAMPOS[campo]} (mm)
              <input
                type="number"
                step={0.1}
                min={0}
                className="h-9 w-36 rounded-md border px-2"
                value={Number.isFinite(pedido[campo]) ? pedido[campo] : ""}
                onChange={(e) =>
                  ajustar({ ...pedido, [campo]: e.target.valueAsNumber })
                }
              />
            </label>
          ))}
          <button
            type="button"
            className="h-9 rounded-md border px-3"
            onClick={() => ajustar(AJUSTE_INICIAL)}
          >
            Restablecer
          </button>
        </div>
        {!valido && (
          <p role="alert" className="text-red-700">
            Con esas medidas las etiquetas no caben en la hoja.
          </p>
        )}
        <div className="flex flex-wrap items-center gap-4">
          <label className="flex items-center gap-2">
            <input
              type="checkbox"
              checked={prueba}
              onChange={(e) => setPrueba(e.target.checked)}
              className="size-4"
            />
            Hoja de prueba (solo bordes)
          </label>
          <ImprimirAlCargar
            autoPrint={false}
            className="h-9 rounded-md bg-[#00602F] px-4 font-medium text-white hover:bg-[#004d25]"
          />
        </div>
        <ol className="list-decimal space-y-1 pl-5 text-gray-600">
          <li>
            Imprime primero la hoja de prueba en papel común y compárala a
            contraluz con una hoja de etiquetas. Si no coincide, cambia las
            medidas; se recuerdan en este equipo.
          </li>
          <li>
            En el diálogo elige papel de {HOJA.ancho} × {HOJA.alto} mm, márgenes
            «Ninguno» y escala 100 %.
          </li>
          <li>
            Imprime cada lote una sola vez: dos hojas iguales repiten números.
            Lo ya registrado o anulado sale en blanco.
          </li>
        </ol>
        <p className="text-gray-600">
          El QR abre <strong>{sitio}/r</strong>. Comprueba que sea la dirección
          definitiva antes de imprimir.
        </p>
      </div>

      {(prueba ? hojas.slice(0, 1) : hojas).map((hoja, h) => (
        <div
          key={h}
          data-testid="hoja"
          className="relative mb-6 overflow-hidden bg-white outline outline-gray-300 print:mb-0 print:break-after-page print:outline-none print:last:break-after-auto"
          style={{ width: `${HOJA.ancho}mm`, height: `${HOJA.alto}mm` }}
        >
          {hoja.flatMap((radicado, i) =>
            ["Original", "Recibido"].map((copia, k) => {
              const pos = i * 2 + k;
              const columna = pos % HOJA.columnas;
              const fila = Math.floor(pos / HOJA.columnas);
              const { ancho, alto } = HOJA.etiqueta;
              return (
                <div
                  key={pos}
                  className={
                    prueba
                      ? "absolute rounded-[1mm] border border-black"
                      : "absolute rounded-[1mm] outline outline-gray-200 print:outline-none"
                  }
                  style={{
                    width: `${ancho}mm`,
                    height: `${alto}mm`,
                    left: `${a.izquierda + columna * (ancho + a.entreColumnas)}mm`,
                    top: `${a.arriba + fila * (alto + a.entreFilas)}mm`,
                  }}
                >
                  {!prueba && radicado && (
                    <Etiqueta radicado={radicado} copia={copia} sitio={sitio} />
                  )}
                </div>
              );
            }),
          )}
        </div>
      ))}
    </>
  );
}

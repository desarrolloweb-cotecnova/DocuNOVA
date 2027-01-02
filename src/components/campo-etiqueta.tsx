"use client";

import { useState } from "react";
import { Campo, CampoSelect } from "@/components/correspondencia-campos";

/**
 * De dónde sale el radicado de una entrada: la etiqueta que se le pegó o, si
 * llegó por un medio digital, un número nuevo de la dependencia que recibe.
 */
export function CampoEtiqueta({
  inicial = "",
  oficinas,
}: {
  inicial?: string;
  /** Dependencias en cuyo nombre el usuario puede recibir sin etiqueta. */
  oficinas: { id: string; nombre: string }[];
}) {
  const [conEtiqueta, setConEtiqueta] = useState(true);
  return (
    <fieldset className="flex flex-col gap-3 rounded-md border p-3">
      <legend className="px-1 text-sm text-muted-foreground">Radicado</legend>
      {oficinas.length > 0 && (
        <div className="flex flex-wrap gap-x-6 gap-y-2 text-sm">
          {[
            { valor: true, texto: "Le pegué una etiqueta" },
            { valor: false, texto: "Llegó por medio digital, sin etiqueta" },
          ].map(({ valor, texto }) => (
            <label key={texto} className="flex items-center gap-2">
              <input
                type="radio"
                checked={conEtiqueta === valor}
                onChange={() => setConEtiqueta(valor)}
                className="size-4 accent-primary"
              />
              {texto}
            </label>
          ))}
        </div>
      )}
      {conEtiqueta ? (
        <>
          <Campo
            nombre="etiqueta"
            etiqueta="Número de la etiqueta"
            placeholder="Ej.: E-1011-2026-0001-K7QP"
            required
            autoComplete="off"
            spellCheck={false}
            defaultValue={inicial}
            className="font-mono uppercase placeholder:normal-case"
          />
          <p className="text-xs text-muted-foreground">
            Escríbelo completo, con los cuatro caracteres finales. También
            puedes leer el QR con la cámara del celular. Las etiquetas de cada
            dependencia se registran en orden, sin saltar números.
          </p>
        </>
      ) : (
        <CampoSelect
          nombre="recibe_oficina_id"
          etiqueta="Dependencia que recibe"
          vacio={oficinas.length === 1 ? undefined : "Elegir dependencia…"}
          opciones={oficinas}
          valor={oficinas.length === 1 ? oficinas[0].id : ""}
          obligatorio
        />
      )}
    </fieldset>
  );
}

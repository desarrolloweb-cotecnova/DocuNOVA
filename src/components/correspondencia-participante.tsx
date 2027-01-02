"use client";

import { useEffect, useRef, useState } from "react";
import { Input } from "@/components/ui/input";
import { Campo } from "@/components/correspondencia-campos";
import {
  TIPO_PARTICIPANTE_LABELS,
  type Participante,
  type TipoParticipante,
} from "@/lib/correspondencia";
import { buscarParticipantes } from "@/app/(app)/correspondencia/actions";

/**
 * Remitente o destinatario. Al escribir el nombre propone usuarios de DocuNOVA
 * y participantes ya registrados; elegir uno completa los demás datos.
 */
export function CamposParticipante({
  rol,
  inicial,
  etiquetaContacto,
  contactoSeparado,
}: {
  rol: "remitente" | "destinatario";
  inicial?: Partial<Participante>;
  /** Con ella se pide también el contacto, en un solo campo. */
  etiquetaContacto?: string;
  /** Pide correo, teléfono y dirección por separado. */
  contactoSeparado?: boolean;
}) {
  const [p, setP] = useState<Participante>({
    nombre: inicial?.nombre ?? "",
    tipo: inicial?.tipo ?? null,
    documento: inicial?.documento ?? null,
    contacto: inicial?.contacto ?? null,
    correo: inicial?.correo,
    telefono: inicial?.telefono,
    direccion: inicial?.direccion,
  });
  const [buscar, setBuscar] = useState("");
  const [sugerencias, setSugerencias] = useState<Participante[]>([]);
  const caja = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (buscar.trim().length < 3) return;
    let vigente = true;
    const espera = setTimeout(async () => {
      const r = await buscarParticipantes(buscar).catch(() => []);
      if (vigente) setSugerencias(r);
    }, 300);
    return () => {
      vigente = false;
      clearTimeout(espera);
    };
  }, [buscar]);

  const cerrar = () => {
    setBuscar("");
    setSugerencias([]);
  };
  const nombreRol = rol === "remitente" ? "Remitente" : "Destinatario";

  return (
    <fieldset className="grid grid-cols-1 gap-3 rounded-md border p-3 sm:grid-cols-2">
      <legend className="px-1 text-sm text-muted-foreground">
        {nombreRol}
      </legend>
      <div
        ref={caja}
        className="relative"
        onBlur={(e) => {
          if (!caja.current?.contains(e.relatedTarget)) cerrar();
        }}
        onKeyDown={(e) => {
          if (e.key === "Escape") cerrar();
        }}
      >
        <Campo nombre={rol} etiqueta="Nombre">
          <Input
            name={rol}
            required
            autoComplete="off"
            value={p.nombre}
            onChange={(e) => {
              setP({ ...p, nombre: e.target.value });
              setSugerencias([]);
              setBuscar(e.target.value);
            }}
          />
        </Campo>
        {sugerencias.length > 0 && (
          <ul
            aria-label={`Sugerencias de ${nombreRol.toLowerCase()}`}
            // Safari no enfoca los botones: sin esto el clic cerraría la lista.
            onMouseDown={(e) => e.preventDefault()}
            className="absolute z-10 mt-1 max-h-60 w-full overflow-y-auto rounded-md border bg-popover shadow-md"
          >
            {sugerencias.map((s) => (
              <li key={`${s.nombre}|${s.documento}`}>
                <button
                  type="button"
                  className="w-full px-3 py-2 text-left text-sm hover:bg-accent focus:bg-accent"
                  onClick={() => {
                    // Lo que la sugerencia no trae no borra lo escrito.
                    setP({
                      nombre: s.nombre,
                      tipo: s.tipo ?? p.tipo,
                      documento: s.documento ?? p.documento,
                      contacto:
                        s.contacto ?? s.correo ?? s.direccion ?? p.contacto,
                      correo: s.correo ?? p.correo,
                      telefono: s.telefono ?? p.telefono,
                      direccion: s.direccion ?? p.direccion,
                    });
                    cerrar();
                  }}
                >
                  {s.nombre}
                  <span className="block text-xs text-muted-foreground">
                    {[s.tipo && TIPO_PARTICIPANTE_LABELS[s.tipo], s.documento]
                      .filter(Boolean)
                      .join(" · ")}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>
      <Campo nombre={`${rol}_tipo`} etiqueta="Tipo de participante">
        <select
          name={`${rol}_tipo`}
          required
          value={p.tipo ?? ""}
          onChange={(e) =>
            setP({ ...p, tipo: (e.target.value || null) as TipoParticipante })
          }
          className="h-9 w-full rounded-md border border-input bg-background px-2 text-sm"
        >
          <option value="">Elegir…</option>
          {Object.entries(TIPO_PARTICIPANTE_LABELS).map(([id, nombre]) => (
            <option key={id} value={id}>
              {nombre}
            </option>
          ))}
        </select>
      </Campo>
      <Campo
        nombre={`${rol}_documento`}
        etiqueta="Documento o NIT (opcional)"
        maxLength={30}
        value={p.documento ?? ""}
        onChange={(e) => setP({ ...p, documento: e.target.value })}
      />
      {etiquetaContacto && (
        <Campo
          nombre="contacto"
          etiqueta={etiquetaContacto}
          value={p.contacto ?? ""}
          onChange={(e) => setP({ ...p, contacto: e.target.value })}
        />
      )}
      {contactoSeparado && (
        <>
          <Campo
            nombre="contacto_correo"
            etiqueta="Correo (opcional)"
            type="email"
            maxLength={200}
            value={p.correo ?? ""}
            onChange={(e) => setP({ ...p, correo: e.target.value })}
          />
          <Campo
            nombre="contacto_telefono"
            etiqueta="Teléfono (opcional)"
            type="tel"
            maxLength={50}
            value={p.telefono ?? ""}
            onChange={(e) => setP({ ...p, telefono: e.target.value })}
          />
          <Campo
            nombre="contacto_direccion"
            etiqueta="Dirección (opcional)"
            maxLength={300}
            value={p.direccion ?? ""}
            onChange={(e) => setP({ ...p, direccion: e.target.value })}
          />
        </>
      )}
    </fieldset>
  );
}

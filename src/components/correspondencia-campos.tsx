import { Input } from "@/components/ui/input";
import {
  MEDIO_LABELS,
  TIPO_CORRESPONDENCIA_LABELS,
  type Correspondencia,
} from "@/lib/correspondencia";
import type { Serie } from "@/lib/tipos";

const SELECT =
  "h-9 w-full rounded-md border border-input bg-background px-2 text-sm";

/**
 * Etiqueta y control. La etiqueta envuelve al control en vez de usar `id`: una
 * misma página tiene varios formularios con campos del mismo nombre.
 */
export function Campo({
  nombre,
  etiqueta,
  children,
  ...input
}: {
  nombre: string;
  etiqueta: string;
  children?: React.ReactNode;
} & React.ComponentProps<"input">) {
  return (
    <label className="flex flex-col gap-1">
      <span className="text-sm leading-none font-medium">{etiqueta}</span>
      {children ?? <Input name={nombre} {...input} />}
    </label>
  );
}

export function CampoSelect({
  nombre,
  etiqueta,
  opciones,
  vacio,
  valor,
  obligatorio,
}: {
  nombre: string;
  etiqueta: string;
  opciones: { id: string; nombre: string }[];
  /** Texto de la opción vacía; sin él no hay opción vacía. */
  vacio?: string;
  valor?: string | null;
  obligatorio?: boolean;
}) {
  return (
    <Campo nombre={nombre} etiqueta={etiqueta}>
      <select
        name={nombre}
        required={obligatorio}
        defaultValue={valor ?? ""}
        className={SELECT}
      >
        {vacio !== undefined && <option value="">{vacio}</option>}
        {opciones.map((o) => (
          <option key={o.id} value={o.id}>
            {o.nombre}
          </option>
        ))}
      </select>
    </Campo>
  );
}

export function CampoTexto({
  nombre,
  etiqueta,
  ...props
}: { nombre: string; etiqueta: string } & React.ComponentProps<"textarea">) {
  return (
    <Campo nombre={nombre} etiqueta={etiqueta}>
      <textarea
        name={nombre}
        rows={3}
        className="rounded-md border border-input bg-background px-3 py-2 text-sm"
        {...props}
      />
    </Campo>
  );
}

const opcionesDe = (mapa: Record<string, string>) =>
  Object.entries(mapa).map(([id, nombre]) => ({ id, nombre }));

export function CampoTipo({ valor }: { valor?: string }) {
  return (
    <CampoSelect
      nombre="tipo"
      etiqueta="Tipo de comunicación"
      opciones={opcionesDe(TIPO_CORRESPONDENCIA_LABELS)}
      valor={valor ?? "carta"}
      obligatorio
    />
  );
}

export function CampoMedio({ etiqueta }: { etiqueta: string }) {
  return (
    <CampoSelect
      nombre="medio"
      etiqueta={etiqueta}
      opciones={opcionesDe(MEDIO_LABELS)}
      valor="ventanilla"
      obligatorio
    />
  );
}

export function CampoSerie({
  series,
  valor,
}: {
  series: Serie[];
  valor: string | null;
}) {
  return (
    <CampoSelect
      nombre="serie_id"
      etiqueta="Serie o subserie (TRD)"
      vacio="Sin clasificar"
      valor={valor}
      opciones={series.map((s) => ({
        id: s.id,
        nombre: `${s.codigo} · ${s.nombre}`,
      }))}
    />
  );
}

/** Datos comunes a toda comunicación: asunto, detalle, folios y anexos. */
export function CamposContenido({ c }: { c?: Partial<Correspondencia> }) {
  return (
    <>
      <Campo
        nombre="asunto"
        etiqueta="Asunto"
        required
        maxLength={500}
        defaultValue={c?.asunto}
      />
      <CampoTexto
        nombre="descripcion"
        etiqueta="Descripción (opcional)"
        defaultValue={c?.descripcion ?? ""}
      />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <Campo
          nombre="folios"
          etiqueta="Número de folios"
          type="number"
          min={0}
          max={99999}
          required
          defaultValue={c?.folios ?? 1}
        />
        <Campo
          nombre="anexos"
          etiqueta="Anexos (opcional)"
          placeholder="Ej.: 1 CD, 2 carpetas"
          defaultValue={c?.anexos ?? ""}
        />
      </div>
    </>
  );
}

/** Campos de una salida o respuesta proyectada. */
export function CamposProyecto({ c }: { c?: Partial<Correspondencia> }) {
  return (
    <>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <CampoTipo valor={c?.tipo} />
        <Campo
          nombre="destinatario"
          etiqueta="Destinatario"
          required
          defaultValue={c?.destinatario}
        />
      </div>
      <Campo
        nombre="contacto"
        etiqueta="Correo o dirección de envío (opcional)"
        defaultValue={c?.contacto ?? ""}
      />
      <CamposContenido c={c} />
    </>
  );
}

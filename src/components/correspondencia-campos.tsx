import { Input } from "@/components/ui/input";
import { CamposParticipante } from "@/components/correspondencia-participante";
import {
  FORMATO_LABELS,
  MEDIO_LABELS,
  TIPO_CORRESPONDENCIA_LABELS,
  type Correspondencia,
  type Sentido,
} from "@/lib/correspondencia";
import type { Oficina, Serie } from "@/lib/tipos";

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

export function CampoMedio({
  etiqueta,
  valor,
}: {
  etiqueta: string;
  valor?: string | null;
}) {
  return (
    <CampoSelect
      nombre="medio"
      etiqueta={etiqueta}
      opciones={opcionesDe(MEDIO_LABELS)}
      valor={valor ?? "ventanilla"}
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

/** Datos comunes: asunto, detalle, referencia, formato, folios y anexos. */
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
          nombre="referencia"
          etiqueta="Referencia del oficio (opcional)"
          placeholder="Ej.: 1100-1101-013"
          maxLength={100}
          defaultValue={c?.referencia ?? ""}
        />
        <CampoSelect
          nombre="formato"
          etiqueta="Formato"
          opciones={opcionesDe(FORMATO_LABELS)}
          valor={c?.formato ?? "fisico"}
          obligatorio
        />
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

function CampoRecibido({ marcado }: { marcado?: boolean }) {
  return (
    <label className="flex items-center gap-2 text-sm">
      <input
        type="checkbox"
        name="requiere_recibido"
        defaultChecked={marcado}
        className="size-4 accent-primary"
      />
      Requiere firma de recibido
    </label>
  );
}

/** Datos de una entrada o interna, al radicarla y al corregirla. */
export function CamposRecibida({
  sentido,
  oficinas,
  remitentes = oficinas,
  c,
}: {
  sentido: Sentido;
  oficinas: Oficina[];
  /** Oficinas por las que el usuario puede enviar una interna. */
  remitentes?: Oficina[];
  c?: Partial<Correspondencia>;
}) {
  const opciones = (lista: Oficina[], actual?: string | null) =>
    lista
      .filter((o) => o.activo || o.id === actual)
      .map((o) => ({ id: o.id, nombre: `${o.codigo} · ${o.nombre}` }));
  const envian = opciones(remitentes, c?.origen_oficina_id);
  return (
    <>
      {sentido === "interna" && (
        <CampoSelect
          nombre="origen_oficina_id"
          etiqueta="Oficina que envía"
          vacio={envian.length === 1 && !c ? undefined : "Elegir oficina…"}
          valor={
            c?.origen_oficina_id ??
            (envian.length === 1 && !c ? envian[0].id : "")
          }
          opciones={envian}
          obligatorio
        />
      )}
      <CamposParticipante
        rol="remitente"
        etiquetaContacto="Correo, teléfono o dirección (opcional)"
        inicial={{
          nombre: c?.remitente,
          tipo:
            c?.remitente_tipo ??
            (!c && sentido === "interna" ? "administrativo" : null),
          documento: c?.remitente_documento,
          contacto: c?.contacto,
        }}
      />
      <CamposParticipante
        rol="destinatario"
        inicial={{
          nombre: c?.destinatario,
          tipo: c?.destinatario_tipo ?? (c ? null : "administrativo"),
          documento: c?.destinatario_documento,
        }}
      />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <CampoSelect
          nombre="destino_oficina_id"
          etiqueta="Dependencia destinataria"
          vacio="Sin definir"
          valor={c?.destino_oficina_id}
          opciones={opciones(oficinas, c?.destino_oficina_id)}
        />
        <CampoMedio etiqueta="Medio de recepción" valor={c?.medio} />
      </div>
      <CamposContenido c={c} />
      {/* Después de radicar se cambia desde «Entrega». */}
      {!c && <CampoRecibido />}
    </>
  );
}

/** Campos de una salida o respuesta proyectada. */
export function CamposProyecto({ c }: { c?: Partial<Correspondencia> }) {
  return (
    <>
      <CampoTipo valor={c?.tipo} />
      <CamposParticipante
        rol="destinatario"
        etiquetaContacto="Correo o dirección de envío (opcional)"
        inicial={{
          nombre: c?.destinatario,
          tipo: c?.destinatario_tipo,
          documento: c?.destinatario_documento,
          contacto: c?.contacto,
        }}
      />
      <CamposContenido c={{ ...c, formato: c?.formato ?? "digital" }} />
      <CampoRecibido marcado={c?.requiere_recibido} />
    </>
  );
}

import { Reply } from "lucide-react";
import { Input } from "@/components/ui/input";
import { CamposParticipante } from "@/components/correspondencia-participante";
import {
  FORMATO_LABELS,
  MEDIO_LABELS,
  TIPO_CORRESPONDENCIA_LABELS,
  type Correspondencia,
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

/** Datos comunes: asunto, formato, folios y anexos. */
function CamposContenido({
  c,
  conReferencia,
}: {
  c?: Partial<Correspondencia>;
  conReferencia?: boolean;
}) {
  return (
    <>
      <Campo
        nombre="asunto"
        etiqueta="Asunto"
        required
        maxLength={500}
        defaultValue={c?.asunto}
      />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        {conReferencia && (
          <Campo
            nombre="referencia"
            etiqueta="Referencia del oficio (opcional)"
            placeholder="Ej.: 1100-1101-013"
            maxLength={100}
            defaultValue={c?.referencia ?? ""}
          />
        )}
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

function CampoRecibido() {
  return (
    <label className="flex items-center gap-2 text-sm">
      <input
        type="checkbox"
        name="requiere_recibido"
        className="size-4 accent-primary"
      />
      Requiere firma de recibido
    </label>
  );
}

/** Cita de la salida nuestra que esta entrada responde. */
function CampoCita({ valor }: { valor?: string | null }) {
  return (
    <div className="flex flex-col gap-2 rounded-md border-2 border-primary bg-primary/5 p-4">
      <p className="flex items-center gap-2 font-semibold text-primary">
        <Reply className="size-5" />
        ¿Responde a un radicado nuestro?
      </p>
      <Campo
        nombre="cita_radicado"
        etiqueta="Radicado de salida que cita (si aplica)"
        placeholder="Ej.: S-1011-2026-0001"
        autoComplete="off"
        spellCheck={false}
        defaultValue={valor ?? ""}
        className="bg-background font-mono uppercase placeholder:normal-case"
      />
      <p className="text-xs text-muted-foreground">
        Búscalo en la carta que nos traen. Las dos comunicaciones quedan
        vinculadas.
      </p>
    </div>
  );
}

/** Datos de una entrada, al radicarla y al corregirla. */
export function CamposRecibida({
  oficinas,
  hoy,
  recibio,
  c,
}: {
  oficinas: Oficina[];
  /** Día de hoy en Colombia, AAAA-MM-DD. */
  hoy: string;
  /** Quién recibió, si aún no está registrado. */
  recibio?: string;
  c?: Partial<Correspondencia>;
}) {
  return (
    <>
      <CampoCita valor={c?.cita_radicado} />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <Campo
          nombre="recepcion_fecha"
          etiqueta="Fecha de recibido"
          type="date"
          max={hoy}
          required={!c || Boolean(c.recepcion_fecha)}
          defaultValue={c ? (c.recepcion_fecha ?? "") : hoy}
        />
        <Campo
          nombre="recepcion_nombre"
          etiqueta="Quién recibió"
          maxLength={200}
          required={!c || Boolean(c.recepcion_nombre)}
          defaultValue={c ? (c.recepcion_nombre ?? "") : recibio}
        />
      </div>
      <CamposParticipante
        rol="remitente"
        contactoSeparado
        inicial={{
          nombre: c?.remitente,
          tipo: c?.remitente_tipo,
          documento: c?.remitente_documento,
          correo: c?.contacto_correo,
          telefono: c?.contacto_telefono,
          direccion: c?.contacto_direccion,
        }}
      />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <CampoSelect
          nombre="destino_oficina_id"
          etiqueta="Dependencia destinataria"
          vacio="Elegir dependencia…"
          valor={c?.destino_oficina_id}
          opciones={oficinas
            .filter((o) => o.activo || o.id === c?.destino_oficina_id)
            .map((o) => ({ id: o.id, nombre: `${o.codigo} · ${o.nombre}` }))}
          obligatorio
        />
        <CampoMedio etiqueta="Medio de recepción" valor={c?.medio} />
      </div>
      <CamposContenido c={c} conReferencia />
      {/* Después de radicar se cambia desde «Entrega». */}
      {!c && <CampoRecibido />}
    </>
  );
}

/** Campos de una salida o respuesta. */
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
    </>
  );
}

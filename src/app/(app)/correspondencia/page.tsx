import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import {
  ChevronRight,
  ClipboardCheck,
  Download,
  ListChecks,
  Plus,
  Search,
  Settings2,
  Tags,
} from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { apruebaTRD, creaRegistros } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { createClient } from "@/lib/supabase/server";
import {
  ESTADO_CORRESPONDENCIA_LABELS,
  SENTIDO_LABELS,
  TIPO_CORRESPONDENCIA_LABELS,
  estadoEntrega,
  fechaDia,
  radicadoExacto,
  situacionPlazo,
} from "@/lib/correspondencia";
import { fechaCorta } from "@/lib/fechas";
import {
  POR_PAGINA,
  VISTAS,
  esVentanilla,
  getIdPorRadicado,
  getLimitesPlazo,
  getResumenCorrespondencia,
  leerFiltros,
  listCorrespondencia,
  listCorrespondenciaPorAprobar,
  type FiltrosBandeja,
  type Vista,
} from "@/services/correspondencia";
import { listOficinas } from "@/services/oficinas";
import { CopiarRadicado } from "@/components/copiar-radicado";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

export const metadata: Metadata = {
  title: `Correspondencia — ${APP_NAME}`,
};

function enlace(
  filtros: Partial<FiltrosBandeja>,
  pagina = 1,
  ruta = "/correspondencia",
): string {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(filtros)) {
    if (v && v !== "abiertas") p.set(k, v);
  }
  if (pagina > 1) p.set("pagina", String(pagina));
  const s = p.toString();
  return s ? `${ruta}?${s}` : ruta;
}

export default async function CorrespondenciaPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const filtros = leerFiltros(params);
  const { vista, q, desde, hasta, oficina } = filtros;
  const pagina = Math.max(1, Math.floor(Number(params.pagina)) || 1);

  // Radicado exacto (escrito o leído del QR): abre la comunicación.
  const radicado = radicadoExacto(q);
  const encontrada = radicado && (await getIdPorRadicado(radicado));
  if (encontrada) redirect(`/correspondencia/${encontrada}`);

  // Respaldo del cron diario: cada aviso se emite una sola vez.
  const supabase = await createClient();
  await supabase.rpc("avisar_vencimientos_correspondencia");

  const limites = await getLimitesPlazo();
  const [
    rol,
    ventanilla,
    resumen,
    porAprobar,
    oficinas,
    { filas, total, error },
  ] = await Promise.all([
    rolDelUsuario(),
    esVentanilla(),
    getResumenCorrespondencia(limites),
    listCorrespondenciaPorAprobar(),
    listOficinas(),
    listCorrespondencia({ ...filtros, pagina, ...limites }),
  ]);
  const paginas = Math.max(1, Math.ceil(total / POR_PAGINA));

  const contadores: { vista: Vista; valor: number; alerta?: boolean }[] = [
    { vista: "por_repartir", valor: resumen.porRepartir },
    { vista: "por_vencer", valor: resumen.porVencer },
    { vista: "vencidas", valor: resumen.vencidas, alerta: true },
    { vista: "por_enviar", valor: resumen.porEnviar },
  ];

  return (
    <div className="mx-auto flex max-w-6xl flex-col gap-6">
      <div className="flex flex-wrap gap-2">
        {creaRegistros(rol) && (
          <Button asChild size="sm">
            <Link href="/correspondencia/nueva?sentido=entrada">
              <Plus className="size-4" />
              Radicar entrada
            </Link>
          </Button>
        )}
        {ventanilla && (
          <Button asChild size="sm" variant="outline">
            <Link href="/correspondencia/planillas">
              <ClipboardCheck className="size-4" />
              Entregas
            </Link>
          </Button>
        )}
        {creaRegistros(rol) && (
          <Button asChild size="sm" variant="outline">
            <Link href="/correspondencia/nueva?sentido=salida">
              Radicar salida
            </Link>
          </Button>
        )}
        {apruebaTRD(rol) && (
          <Button asChild size="sm" variant="outline">
            <Link href="/correspondencia/etiquetas">
              <Tags className="size-4" />
              Etiquetas
            </Link>
          </Button>
        )}
        {apruebaTRD(rol) && (
          <Button asChild size="sm" variant="ghost" className="sm:ml-auto">
            <Link href="/correspondencia/parametros">
              <Settings2 className="size-4" />
              Parámetros
            </Link>
          </Button>
        )}
      </div>

      {porAprobar.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2 text-base">
              <ListChecks className="size-4 text-primary" />
              Pendientes de mi aprobación ({porAprobar.length})
            </CardTitle>
          </CardHeader>
          <CardContent>
            <ul className="divide-y">
              {porAprobar.map((c) => (
                <li key={c.id}>
                  <Link
                    href={`/correspondencia/${c.id}`}
                    className="flex items-center gap-3 py-2 text-sm hover:text-primary"
                  >
                    <span className="min-w-0 flex-1">
                      <span className="block truncate font-medium">
                        {c.asunto}
                      </span>
                      <span className="block truncate text-xs text-muted-foreground">
                        Para {c.destinatario} · radicada por{" "}
                        {c.creado_por_nombre}
                      </span>
                    </span>
                    <ChevronRight className="size-4 shrink-0" />
                  </Link>
                </li>
              ))}
            </ul>
          </CardContent>
        </Card>
      )}

      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {contadores.map((k) => (
          <Link
            key={k.vista}
            href={enlace({ vista: k.vista })}
            className={cn(
              "rounded-lg border bg-card p-4 transition-colors hover:bg-accent",
              vista === k.vista && "border-primary",
            )}
          >
            <span
              className={cn(
                "block text-2xl font-semibold tabular-nums",
                k.alerta && k.valor > 0 && "text-destructive",
              )}
            >
              {k.valor}
            </span>
            <span className="text-xs text-muted-foreground">
              {VISTAS[k.vista]}
            </span>
          </Link>
        ))}
      </div>

      <form className="flex flex-wrap gap-2" action="/correspondencia">
        <select
          name="vista"
          aria-label="Vista"
          // `key`: al navegar por enlaces el valor inicial debe reaplicarse.
          key={vista}
          defaultValue={vista}
          className="h-9 rounded-md border border-input bg-background px-2 text-sm"
        >
          {Object.entries(VISTAS).map(([id, nombre]) => (
            <option key={id} value={id}>
              {nombre}
            </option>
          ))}
        </select>
        <Input
          key={`q-${q}`}
          name="q"
          type="search"
          defaultValue={q}
          aria-label="Buscar"
          placeholder="Radicado, asunto, nombre, documento o referencia"
          className="min-w-48 flex-1"
        />
        <Button type="submit" variant="outline">
          <Search className="size-4" />
          Buscar
        </Button>
        <div className="flex w-full flex-wrap items-center gap-x-4 gap-y-2 text-sm">
          <label className="flex items-center gap-2">
            Radicada desde
            <Input
              key={`d-${desde}`}
              name="desde"
              type="date"
              defaultValue={desde}
              className="w-auto"
            />
          </label>
          <label className="flex items-center gap-2">
            hasta
            <Input
              key={`h-${hasta}`}
              name="hasta"
              type="date"
              defaultValue={hasta}
              className="w-auto"
            />
          </label>
          <select
            key={`o-${oficina}`}
            name="oficina"
            aria-label="Oficina"
            defaultValue={oficina}
            className="h-9 max-w-full rounded-md border border-input bg-background px-2 sm:max-w-64"
          >
            <option value="">Todas las oficinas</option>
            {oficinas.map((o) => (
              <option key={o.id} value={o.id}>
                {o.codigo} · {o.nombre}
              </option>
            ))}
          </select>
          {(q || desde || hasta || oficina) && (
            <Link
              href={enlace({ vista })}
              className="text-primary hover:underline"
            >
              Quitar filtros
            </Link>
          )}
          {total > 0 && (
            <Button asChild size="sm" variant="outline" className="sm:ml-auto">
              <a
                href={enlace(filtros, 1, "/correspondencia/exportar")}
                download
              >
                <Download className="size-4" />
                Exportar a Excel ({total})
              </a>
            </Button>
          )}
        </div>
      </form>

      {error ? (
        <p className="text-sm text-destructive">
          No se pudo cargar la correspondencia. Verifica que la migración 0028
          esté aplicada en Supabase.
        </p>
      ) : filas.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          {q || desde || hasta || oficina
            ? "Ninguna comunicación coincide con la búsqueda."
            : "No hay comunicaciones en esta vista."}
        </p>
      ) : (
        <div className="overflow-x-auto rounded-lg border">
          <table className="tabla-adaptable w-full text-sm">
            <thead className="bg-muted text-left text-xs text-muted-foreground">
              <tr>
                <th className="px-3 py-2 font-medium">Radicado</th>
                <th className="px-3 py-2 font-medium">Asunto</th>
                <th className="px-3 py-2 font-medium">Remitente / destino</th>
                <th className="px-3 py-2 font-medium">Asignada a</th>
                <th className="px-3 py-2 font-medium">Vence</th>
                <th className="px-3 py-2 font-medium">Estado</th>
              </tr>
            </thead>
            <tbody className="divide-y">
              {filas.map((c) => {
                const plazo = situacionPlazo(c, limites.hoy, limites.limite);
                return (
                  <tr key={c.id} className="px-3 align-top hover:bg-muted/50">
                    <td className="px-3 py-2 whitespace-nowrap">
                      <Link
                        href={`/correspondencia/${c.id}`}
                        className="font-medium text-primary hover:underline"
                      >
                        {c.radicado ?? "Sin radicar"}
                      </Link>
                      {c.radicado && (
                        <CopiarRadicado radicado={c.radicado} compacto />
                      )}
                      <span className="block text-xs text-muted-foreground">
                        {SENTIDO_LABELS[c.sentido]} ·{" "}
                        {fechaCorta(c.radicado_en ?? c.creado_en)}
                      </span>
                    </td>
                    <td data-label="Asunto" className="max-w-xs px-3 py-2">
                      <span className="line-clamp-2">{c.asunto}</span>
                      <span className="text-xs text-muted-foreground">
                        {TIPO_CORRESPONDENCIA_LABELS[c.tipo]}
                      </span>
                    </td>
                    <td
                      data-label="Remitente / destino"
                      className="max-w-32 px-3 py-2 xl:max-w-48"
                    >
                      <span className="block truncate">{c.remitente}</span>
                      <span className="block truncate text-xs text-muted-foreground">
                        Para {c.destinatario}
                      </span>
                    </td>
                    <td
                      data-label="Asignada a"
                      className="max-w-32 px-3 py-2 xl:max-w-48"
                    >
                      <span className="block truncate">
                        {c.responsable_nombre ?? "—"}
                      </span>
                      <span className="block truncate text-xs text-muted-foreground">
                        {c.oficina_nombre}
                      </span>
                    </td>
                    <td
                      data-label="Vence"
                      className={cn(
                        "px-3 py-2 whitespace-nowrap",
                        plazo === "vencida" && "font-medium text-destructive",
                        plazo === "por_vencer" && "font-medium",
                      )}
                    >
                      {c.vence_en ? fechaDia(c.vence_en) : "—"}
                      {(plazo === "vencida" || plazo === "por_vencer") && (
                        <span className="block text-xs">
                          {plazo === "vencida" ? "Vencida" : "Por vencer"}
                        </span>
                      )}
                    </td>
                    <td
                      data-label="Estado"
                      className="px-3 py-2 whitespace-nowrap"
                    >
                      {ESTADO_CORRESPONDENCIA_LABELS[c.estado]}
                      <span className="block text-xs text-muted-foreground">
                        {estadoEntrega(c)}
                      </span>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      {paginas > 1 && (
        <nav
          aria-label="Paginación"
          className="flex items-center justify-between text-sm"
        >
          {pagina > 1 ? (
            <Link
              href={enlace(filtros, pagina - 1)}
              className="text-primary hover:underline"
            >
              Anterior
            </Link>
          ) : (
            <span />
          )}
          <span className="text-muted-foreground">
            Página {pagina} de {paginas} · {total} comunicaciones
          </span>
          {pagina < paginas ? (
            <Link
              href={enlace(filtros, pagina + 1)}
              className="text-primary hover:underline"
            >
              Siguiente
            </Link>
          ) : (
            <span />
          )}
        </nav>
      )}
    </div>
  );
}

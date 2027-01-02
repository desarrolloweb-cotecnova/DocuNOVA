import type { Metadata } from "next";
import Link from "next/link";
import { Search } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { fechaCorta } from "@/lib/fechas";
import { ESTADO_REUNION_LABELS, numeroActa } from "@/lib/reuniones";
import { listUnidades } from "@/services/unidades";
import {
  ACTAS_POR_PAGINA,
  listActas,
  listTiposReunion,
  type FiltrosActas,
} from "@/services/reuniones";
import { Volver } from "@/components/volver";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

export const metadata: Metadata = { title: `Archivo de actas — ${APP_NAME}` };

const SELECT =
  "h-9 max-w-full rounded-md border border-input bg-background px-2 text-sm sm:max-w-56";

function enlace(f: FiltrosActas, pagina: number): string {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(f)) if (v) p.set(k, v);
  if (pagina > 1) p.set("pagina", String(pagina));
  return `/reuniones/actas?${p}`;
}

export default async function ActasPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const p = await searchParams;
  const leer = (k: string) => {
    const v = p[k];
    return typeof v === "string" ? v.trim().slice(0, 200) : "";
  };
  const id = (k: string) => (/^[0-9a-f-]{36}$/.test(leer(k)) ? leer(k) : "");
  const filtros: FiltrosActas = {
    q: leer("q"),
    tipo: id("tipo"),
    proceso: id("proceso"),
    anio: /^20\d{2}$/.test(leer("anio")) ? leer("anio") : "",
  };
  const pagina = Math.max(1, Math.floor(Number(leer("pagina"))) || 1);
  const [{ filas, total, error }, tipos, unidades] = await Promise.all([
    listActas({ ...filtros, pagina }),
    listTiposReunion(),
    listUnidades(),
  ]);
  const paginas = Math.max(1, Math.ceil(total / ACTAS_POR_PAGINA));

  return (
    <div className="mx-auto flex max-w-6xl flex-col gap-4">
      <Volver href="/reuniones" />
      <h1 className="text-lg font-semibold">Archivo de actas</h1>
      <form
        key={enlace(filtros, 1)}
        action="/reuniones/actas"
        className="flex flex-wrap gap-2"
      >
        <Input
          name="q"
          type="search"
          defaultValue={filtros.q}
          aria-label="Buscar"
          placeholder="Asunto o contenido del acta"
          className="min-w-48 flex-1"
        />
        <select
          name="tipo"
          aria-label="Tipo de reunión"
          defaultValue={filtros.tipo}
          className={SELECT}
        >
          <option value="">Todos los tipos</option>
          {tipos.map((t) => (
            <option key={t.id} value={t.id}>
              {t.nombre}
            </option>
          ))}
        </select>
        <select
          name="proceso"
          aria-label="Proceso"
          defaultValue={filtros.proceso}
          className={SELECT}
        >
          <option value="">Todos los procesos</option>
          {unidades
            .filter((u) => u.tipo === "proceso")
            .map((u) => (
              <option key={u.id} value={u.id}>
                {u.nombre}
              </option>
            ))}
        </select>
        <Input
          name="anio"
          inputMode="numeric"
          pattern="20\d\d"
          defaultValue={filtros.anio}
          aria-label="Año"
          placeholder="Año"
          className="w-20"
        />
        <Button type="submit" variant="outline">
          <Search className="size-4" />
          Buscar
        </Button>
      </form>

      {error ? (
        <p className="text-sm text-destructive">
          No se pudo cargar el archivo de actas.
        </p>
      ) : filas.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          {Object.values(filtros).some(Boolean)
            ? "Ninguna acta coincide con la búsqueda."
            : "Aquí verás las actas de las reuniones en las que participas."}
        </p>
      ) : (
        <div className="overflow-x-auto rounded-lg border">
          <table className="tabla-adaptable w-full text-sm">
            <thead className="bg-muted text-left text-xs text-muted-foreground">
              <tr>
                <th className="px-3 py-2 font-medium">Acta</th>
                <th className="px-3 py-2 font-medium">Tipo y proceso</th>
                <th className="px-3 py-2 font-medium">Fecha</th>
                <th className="px-3 py-2 font-medium">Encargado</th>
                <th className="px-3 py-2 font-medium">Estado</th>
              </tr>
            </thead>
            <tbody className="divide-y">
              {filas.map((r) => (
                <tr key={r.id} className="px-3 align-top hover:bg-muted/50">
                  <td className="px-3 py-2">
                    <Link
                      href={`/reuniones/${r.id}`}
                      className="font-medium text-primary hover:underline"
                    >
                      {r.asunto}
                    </Link>
                    <span className="block text-xs text-muted-foreground">
                      {numeroActa(r)}
                    </span>
                  </td>
                  <td data-label="Tipo y proceso" className="px-3 py-2">
                    {r.tipo_nombre}
                    <span className="block text-xs text-muted-foreground">
                      {r.unidad_nombre}
                    </span>
                  </td>
                  <td
                    data-label="Fecha"
                    className="px-3 py-2 whitespace-nowrap"
                  >
                    {fechaCorta(r.inicio)}
                  </td>
                  <td data-label="Encargado" className="px-3 py-2">
                    {r.encargado_nombre}
                  </td>
                  <td data-label="Estado" className="px-3 py-2">
                    {ESTADO_REUNION_LABELS[r.estado]}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {paginas > 1 && (
        <nav
          aria-label="Paginación"
          className="flex items-center justify-between text-sm text-primary"
        >
          {pagina > 1 ? (
            <Link href={enlace(filtros, pagina - 1)}>Anterior</Link>
          ) : (
            <span />
          )}
          <span className="text-muted-foreground">
            Página {pagina} de {paginas} · {total} actas
          </span>
          {pagina < paginas ? (
            <Link href={enlace(filtros, pagina + 1)}>Siguiente</Link>
          ) : (
            <span />
          )}
        </nav>
      )}
    </div>
  );
}

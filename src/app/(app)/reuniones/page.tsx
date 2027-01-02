import type { Metadata } from "next";
import Link from "next/link";
import { Archive, ChevronRight, Plus, Settings2 } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { apruebaTRD } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { createClient } from "@/lib/supabase/server";
import { diaISO, fechaHora } from "@/lib/fechas";
import { MODALIDAD_LABELS, hora12, horaCorta, instante } from "@/lib/reuniones";
import {
  getMisPendientes,
  listAgenda,
  listFestivos,
  puedeConvocar,
  type PendienteReunion,
} from "@/services/reuniones";
import {
  CalendarioReuniones,
  otroMes,
} from "@/components/calendario-reuniones";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";

export const metadata: Metadata = { title: `Reuniones — ${APP_NAME}` };

function Pendientes({
  titulo,
  filas,
  ruta = "",
}: {
  titulo: string;
  filas: PendienteReunion[];
  ruta?: string;
}) {
  if (filas.length === 0) return null;
  return (
    <div>
      <h3 className="text-sm font-medium">
        {titulo} ({filas.length})
      </h3>
      <ul className="divide-y">
        {filas.map((r) => (
          <li key={r.id}>
            <Link
              href={`/reuniones/${r.id}${ruta}`}
              className="flex items-center gap-3 py-2 text-sm hover:text-primary"
            >
              <span className="min-w-0 flex-1 truncate">{r.asunto}</span>
              <span className="shrink-0 text-xs text-muted-foreground">
                {fechaHora(r.inicio, { dateStyle: "medium" })}
              </span>
              <ChevronRight className="size-4 shrink-0" />
            </Link>
          </li>
        ))}
      </ul>
    </div>
  );
}

export default async function ReunionesPage({
  searchParams,
}: {
  searchParams: Promise<{ mes?: string }>;
}) {
  const ahora = new Date();
  const hoy = diaISO(ahora);
  const pedido = (await searchParams).mes ?? "";
  const mes = /^20\d{2}-(0[1-9]|1[0-2])$/.test(pedido)
    ? pedido
    : hoy.slice(0, 7);

  // Respaldo del cron: cada recordatorio se emite una sola vez.
  const supabase = await createClient();
  await supabase.rpc("avisar_reuniones");

  const [rol, convoca, pendientes, delMes, proximas, festivos] =
    await Promise.all([
      rolDelUsuario(),
      puedeConvocar(),
      getMisPendientes(),
      listAgenda(
        instante(`${mes}-01`, "00:00"),
        instante(`${otroMes(mes, 1)}-01`, "00:00"),
      ),
      listAgenda(ahora.toISOString(), null, 8),
      listFestivos(`${mes}-01`),
    ]);
  const hayPendientes = Object.values(pendientes).some((p) => p.length > 0);

  return (
    <div className="mx-auto flex max-w-6xl flex-col gap-6">
      <div className="flex flex-wrap gap-2">
        {convoca && (
          <Button asChild size="sm">
            <Link href="/reuniones/nueva">
              <Plus className="size-4" />
              Programar reunión
            </Link>
          </Button>
        )}
        <Button asChild size="sm" variant="outline">
          <Link href="/reuniones/actas">
            <Archive className="size-4" />
            Archivo de actas
          </Link>
        </Button>
        {apruebaTRD(rol) && (
          <Button asChild size="sm" variant="ghost" className="sm:ml-auto">
            <Link href="/reuniones/parametros">
              <Settings2 className="size-4" />
              Parámetros
            </Link>
          </Button>
        )}
      </div>

      {hayPendientes && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">Mis pendientes</CardTitle>
          </CardHeader>
          <CardContent className="flex flex-col gap-4">
            <Pendientes
              titulo="Actas por aprobar"
              filas={pendientes.porAprobar}
            />
            <Pendientes
              titulo="Actas por redactar"
              filas={pendientes.porRedactar}
            />
            <Pendientes
              titulo="Invitaciones sin responder"
              filas={pendientes.porResponder}
            />
          </CardContent>
        </Card>
      )}

      {delMes.error ? (
        <p className="text-sm text-destructive">
          No se pudo cargar la programación. Verifica que la migración 0028 esté
          aplicada en Supabase.
        </p>
      ) : (
        <div className="grid grid-cols-1 items-start gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
          <CalendarioReuniones
            mes={mes}
            hoy={hoy}
            reuniones={delMes.filas}
            festivos={festivos}
          />
          <section>
            <h2 className="mb-3 font-semibold">Próximas reuniones</h2>
            {proximas.filas.length === 0 ? (
              <p className="text-sm text-muted-foreground">
                No hay reuniones programadas.
              </p>
            ) : (
              <ul className="divide-y rounded-lg border bg-card">
                {proximas.filas.map((r) => (
                  <li key={r.id}>
                    <Link
                      href={`/reuniones/${r.id}`}
                      className="block p-3 text-sm hover:bg-accent"
                    >
                      <span className="block text-xs text-muted-foreground">
                        {fechaHora(r.inicio, {
                          weekday: "short",
                          day: "numeric",
                          month: "short",
                        })}{" "}
                        · {hora12(horaCorta(r.inicio))}
                      </span>
                      <span className="block font-medium">{r.asunto}</span>
                      <span className="block text-xs text-muted-foreground">
                        {r.unidad_nombre} ·{" "}
                        {r.lugar ?? MODALIDAD_LABELS[r.modalidad]}
                      </span>
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </section>
        </div>
      )}
    </div>
  );
}

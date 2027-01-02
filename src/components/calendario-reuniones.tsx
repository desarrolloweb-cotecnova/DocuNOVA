import Link from "next/link";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { horaCorta, type Reunion } from "@/lib/reuniones";
import { diaISO } from "@/lib/fechas";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

const DIAS = ["lun", "mar", "mié", "jue", "vie", "sáb", "dom"];

/** Mes AAAA-MM desplazado `n` meses. */
export function otroMes(mes: string, n: number): string {
  const [a, m] = mes.split("-").map(Number);
  return new Date(Date.UTC(a, m - 1 + n, 1)).toISOString().slice(0, 7);
}

/** Calendario mensual de la programación institucional. */
export function CalendarioReuniones({
  mes,
  hoy,
  reuniones,
  festivos,
}: {
  mes: string;
  hoy: string;
  reuniones: Reunion[];
  festivos: string[];
}) {
  const [a, m] = mes.split("-").map(Number);
  const primero = new Date(Date.UTC(a, m - 1, 1));
  const vacios = (primero.getUTCDay() + 6) % 7;
  const total = new Date(Date.UTC(a, m, 0)).getUTCDate();
  const festivo = new Set(festivos);
  const porDia = new Map<string, Reunion[]>();
  for (const r of reuniones) {
    const d = diaISO(new Date(r.inicio));
    porDia.set(d, [...(porDia.get(d) ?? []), r]);
  }
  const nombre = primero.toLocaleDateString("es-CO", {
    timeZone: "UTC",
    month: "long",
    year: "numeric",
  });

  return (
    <section aria-label="Calendario">
      <div className="mb-3 flex items-center gap-1">
        <h2 className="mr-auto font-semibold first-letter:uppercase">
          {nombre}
        </h2>
        <Button asChild size="icon" variant="ghost">
          <Link
            href={`/reuniones?mes=${otroMes(mes, -1)}`}
            aria-label="Mes anterior"
          >
            <ChevronLeft />
          </Link>
        </Button>
        <Button asChild size="sm" variant="ghost">
          <Link href="/reuniones">Hoy</Link>
        </Button>
        <Button asChild size="icon" variant="ghost">
          <Link
            href={`/reuniones?mes=${otroMes(mes, 1)}`}
            aria-label="Mes siguiente"
          >
            <ChevronRight />
          </Link>
        </Button>
      </div>
      <div className="grid grid-cols-7 gap-px overflow-hidden rounded-lg border bg-border text-sm">
        {DIAS.map((d) => (
          <div
            key={d}
            className="bg-muted py-1 text-center text-xs text-muted-foreground"
          >
            {d}
          </div>
        ))}
        {Array.from({ length: vacios }, (_, i) => (
          <div key={`v${i}`} className="bg-muted/40" />
        ))}
        {Array.from({ length: total }, (_, i) => {
          const dia = `${mes}-${String(i + 1).padStart(2, "0")}`;
          return (
            <div
              key={dia}
              className="flex min-h-16 min-w-0 flex-col gap-1 bg-card p-1 sm:min-h-24"
            >
              <span
                className={cn(
                  "flex size-6 items-center justify-center rounded-full text-xs tabular-nums",
                  festivo.has(dia) && "text-destructive",
                  dia === hoy &&
                    "bg-primary font-semibold text-primary-foreground",
                )}
                title={festivo.has(dia) ? "Festivo" : undefined}
              >
                {i + 1}
              </span>
              {porDia.get(dia)?.map((r) => (
                <Link
                  key={r.id}
                  href={`/reuniones/${r.id}`}
                  title={`${horaCorta(r.inicio)} ${r.asunto}`}
                  className="truncate rounded bg-accent px-1 py-0.5 text-xs text-accent-foreground hover:bg-primary hover:text-primary-foreground"
                >
                  <span className="tabular-nums">{horaCorta(r.inicio)}</span>{" "}
                  <span className="max-sm:hidden">{r.asunto}</span>
                </Link>
              ))}
            </div>
          );
        })}
      </div>
    </section>
  );
}

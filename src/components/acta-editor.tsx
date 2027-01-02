"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ExternalLink, Plus, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { EditorTexto } from "@/components/editor-texto";
import { useAccionReunion } from "@/components/reunion-acciones";
import { enviarActa, guardarActa } from "@/app/(app)/reuniones/actions";
import {
  docDeTexto,
  esEnlaceDrive,
  faltaEnActa,
  letra,
  normalizarActa,
  type Anexo,
  type Compromiso,
  type ContenidoActa,
} from "@/lib/reuniones";

const COMPROMISO: Compromiso = {
  tarea: "",
  responsable: "",
  recursos: "",
  responsable_recurso: "",
  inicio: "",
  entrega: "",
};

/**
 * Redacción del acta con las secciones del formato institucional. Se guarda a
 * mano; `version` evita pisar lo que haya guardado otra persona.
 */
export function ActaEditor({
  id,
  version: versionInicial,
  inicial,
  fecha,
}: {
  id: string;
  version: number;
  inicial: ContenidoActa;
  /** Día de la reunión: fecha de inicio propuesta para los compromisos. */
  fecha: string;
}) {
  const router = useRouter();
  const { pendiente, ejecutar } = useAccionReunion();
  const [version, setVersion] = useState(versionInicial);
  const [a, setA] = useState(inicial);
  const [guardado, setGuardado] = useState(inicial);
  // Claves estables: los editores no se recrean al quitar un punto anterior.
  const [claves, setClaves] = useState(() => inicial.puntos.map((_, i) => i));
  const sucio = a !== guardado;

  useEffect(() => {
    if (!sucio) return;
    const avisar = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", avisar);
    return () => window.removeEventListener("beforeunload", avisar);
  }, [sucio]);

  const poner = (cambio: Partial<ContenidoActa>) =>
    setA((p) => ({ ...p, ...cambio }));
  const ponerPunto = (i: number, cambio: Partial<ContenidoActa["puntos"][0]>) =>
    setA((p) => ({
      ...p,
      puntos: p.puntos.map((x, n) => (n === i ? { ...x, ...cambio } : x)),
    }));
  const ponerCompromiso = (i: number, cambio: Partial<Compromiso>) =>
    poner({
      compromisos: a.compromisos.map((x, n) =>
        n === i ? { ...x, ...cambio } : x,
      ),
    });
  const ponerAnexo = (i: number, cambio: Partial<Anexo>) =>
    poner({
      anexos: a.anexos.map((x, n) => (n === i ? { ...x, ...cambio } : x)),
    });

  const anexoInvalido = a.anexos.find(
    (x) => !x.titulo.trim() || !esEnlaceDrive(x.url.trim()),
  );
  const citables = a.anexos.filter(
    (x) => x.titulo.trim() && esEnlaceDrive(x.url.trim()),
  );
  const falta = faltaEnActa(a);

  function guardar(enviar: boolean) {
    const enviado = a;
    ejecutar(
      async () => {
        let r = { ok: true, mensaje: "" } as Awaited<
          ReturnType<typeof guardarActa>
        >;
        if (sucio || version === 0) {
          // TipTap usa atributos sin prototipo, que React no envía al servidor:
          // se perderían imágenes y enlaces. Normalizar los vuelve planos.
          r = await guardarActa(id, version, normalizarActa(enviado));
          if (!r.ok) return r;
          setVersion(r.version!);
          setGuardado(enviado);
        }
        return enviar ? enviarActa(id) : r;
      },
      () => {
        if (enviar) router.push(`/reuniones/${id}`);
      },
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Horario</CardTitle>
        </CardHeader>
        <CardContent className="grid gap-4 sm:grid-cols-2">
          <div className="flex flex-col gap-1">
            <Label htmlFor="hora_inicio">Hora de inicio</Label>
            <Input
              id="hora_inicio"
              type="time"
              value={a.hora_inicio}
              onChange={(e) => poner({ hora_inicio: e.target.value })}
            />
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="hora_fin">Hora de finalización</Label>
            <Input
              id="hora_fin"
              type="time"
              value={a.hora_fin}
              onChange={(e) => poner({ hora_fin: e.target.value })}
            />
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Anexos</CardTitle>
          <p className="text-sm text-muted-foreground">
            Guarda el archivo en Google Drive, compártelo con los participantes
            y pega aquí su enlace. Después lo citas desde el texto.
          </p>
        </CardHeader>
        <CardContent className="flex flex-col gap-2">
          {a.anexos.map((x, i) => (
            <div key={x.numero} className="flex flex-wrap items-center gap-2">
              <span className="w-16 text-sm font-medium">Anexo {x.numero}</span>
              <Input
                aria-label={`Título del anexo ${x.numero}`}
                placeholder="Título"
                className="min-w-40 flex-1"
                value={x.titulo}
                onChange={(e) => ponerAnexo(i, { titulo: e.target.value })}
              />
              <Input
                aria-label={`Enlace del anexo ${x.numero}`}
                type="url"
                placeholder="https://drive.google.com/…"
                className="min-w-56 flex-[2]"
                aria-invalid={!!x.url && !esEnlaceDrive(x.url.trim())}
                value={x.url}
                onChange={(e) => ponerAnexo(i, { url: e.target.value })}
              />
              {esEnlaceDrive(x.url.trim()) && (
                <a
                  href={x.url.trim()}
                  target="_blank"
                  rel="noopener noreferrer"
                  aria-label={`Abrir el anexo ${x.numero}`}
                  className="text-primary"
                >
                  <ExternalLink className="size-4" />
                </a>
              )}
              <Button
                type="button"
                size="icon"
                variant="ghost"
                aria-label={`Quitar el anexo ${x.numero}`}
                onClick={() =>
                  poner({ anexos: a.anexos.filter((_, n) => n !== i) })
                }
              >
                <X className="size-4" />
              </Button>
              {x.url && !esEnlaceDrive(x.url.trim()) && (
                <p className="w-full text-xs text-destructive">
                  El enlace debe ser de drive.google.com o docs.google.com.
                </p>
              )}
            </div>
          ))}
          <div>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() =>
                poner({
                  anexos: [
                    ...a.anexos,
                    {
                      numero: Math.max(0, ...a.anexos.map((x) => x.numero)) + 1,
                      titulo: "",
                      url: "",
                    },
                  ],
                })
              }
            >
              <Plus className="size-4" />
              Agregar anexo
            </Button>
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">
            1. Llamado a lista y verificación de quorum
          </CardTitle>
        </CardHeader>
        <CardContent>
          <EditorTexto
            etiqueta="Llamado a lista"
            inicial={inicial.llamado}
            reunionId={id}
            anexos={citables}
            onCambio={(llamado) => poner({ llamado })}
          />
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">
            2. Desarrollo de la reunión
          </CardTitle>
        </CardHeader>
        <CardContent className="flex flex-col gap-6">
          {a.puntos.map((p, i) => (
            <section key={claves[i]} className="flex flex-col gap-2">
              <div className="flex items-center gap-2">
                <span className="text-sm font-medium">{letra(i)})</span>
                <Input
                  aria-label={`Título del punto ${letra(i)}`}
                  maxLength={500}
                  value={p.titulo}
                  onChange={(e) => ponerPunto(i, { titulo: e.target.value })}
                />
                <Button
                  type="button"
                  size="icon"
                  variant="ghost"
                  aria-label={`Quitar el punto ${letra(i)}`}
                  disabled={a.puntos.length === 1}
                  onClick={() => {
                    if (!window.confirm("¿Quitar este punto y su texto?")) {
                      return;
                    }
                    setClaves(claves.filter((_, n) => n !== i));
                    poner({ puntos: a.puntos.filter((_, n) => n !== i) });
                  }}
                >
                  <X className="size-4" />
                </Button>
              </div>
              <EditorTexto
                etiqueta={`Desarrollo del punto ${letra(i)}`}
                inicial={p.contenido}
                reunionId={id}
                anexos={citables}
                onCambio={(contenido) => ponerPunto(i, { contenido })}
              />
            </section>
          ))}
          <div>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() => {
                setClaves([...claves, Math.max(-1, ...claves) + 1]);
                poner({
                  puntos: [
                    ...a.puntos,
                    { titulo: "", contenido: docDeTexto() },
                  ],
                });
              }}
            >
              <Plus className="size-4" />
              Agregar punto
            </Button>
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">3. Proposiciones y varios</CardTitle>
        </CardHeader>
        <CardContent>
          <EditorTexto
            etiqueta="Proposiciones y varios"
            inicial={inicial.proposiciones}
            reunionId={id}
            anexos={citables}
            onCambio={(proposiciones) => poner({ proposiciones })}
          />
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle className="text-base">
            Tareas pendientes, compromisos y políticas
          </CardTitle>
        </CardHeader>
        <CardContent className="flex flex-col gap-3">
          {a.compromisos.map((c, i) => (
            <div
              key={i}
              className="grid gap-2 rounded-md border p-3 sm:grid-cols-2"
            >
              <div className="flex gap-2 sm:col-span-2">
                <Input
                  aria-label={`Tarea ${i + 1}`}
                  placeholder="Descripción de la tarea"
                  value={c.tarea}
                  onChange={(e) =>
                    ponerCompromiso(i, { tarea: e.target.value })
                  }
                />
                <Button
                  type="button"
                  size="icon"
                  variant="ghost"
                  aria-label={`Quitar la tarea ${i + 1}`}
                  onClick={() =>
                    poner({
                      compromisos: a.compromisos.filter((_, n) => n !== i),
                    })
                  }
                >
                  <X className="size-4" />
                </Button>
              </div>
              <Input
                aria-label={`Responsable de la tarea ${i + 1}`}
                placeholder="Responsable"
                value={c.responsable}
                onChange={(e) =>
                  ponerCompromiso(i, { responsable: e.target.value })
                }
              />
              <Input
                aria-label={`Recursos de la tarea ${i + 1}`}
                placeholder="Recursos (humanos, tecnológicos…)"
                value={c.recursos}
                onChange={(e) =>
                  ponerCompromiso(i, { recursos: e.target.value })
                }
              />
              <Input
                aria-label={`Responsable de asignar el recurso de la tarea ${i + 1}`}
                placeholder="Responsable de asignar el recurso (N/A)"
                className="sm:col-span-2"
                value={c.responsable_recurso}
                onChange={(e) =>
                  ponerCompromiso(i, { responsable_recurso: e.target.value })
                }
              />
              <label className="flex items-center gap-2 text-sm">
                Inicio
                <Input
                  type="date"
                  value={c.inicio}
                  onChange={(e) =>
                    ponerCompromiso(i, { inicio: e.target.value })
                  }
                />
              </label>
              <label className="flex items-center gap-2 text-sm">
                Entrega
                <Input
                  type="date"
                  min={c.inicio}
                  value={c.entrega}
                  onChange={(e) =>
                    ponerCompromiso(i, { entrega: e.target.value })
                  }
                />
              </label>
            </div>
          ))}
          <div>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() =>
                poner({
                  compromisos: [
                    ...a.compromisos,
                    { ...COMPROMISO, inicio: fecha },
                  ],
                })
              }
            >
              <Plus className="size-4" />
              Agregar tarea
            </Button>
          </div>
          <div className="flex flex-col gap-1">
            <Label htmlFor="proxima">Fecha de la próxima reunión</Label>
            <Input
              id="proxima"
              placeholder="Ej.: 18 de febrero de 2027, o «Vigencia 2028»"
              value={a.proxima}
              onChange={(e) => poner({ proxima: e.target.value })}
            />
          </div>
        </CardContent>
      </Card>

      <div className="sticky bottom-0 flex flex-wrap items-center gap-3 border-t bg-background py-3">
        <Button
          type="button"
          variant="outline"
          disabled={pendiente || !sucio || !!anexoInvalido}
          onClick={() => guardar(false)}
        >
          {pendiente ? "Procesando…" : "Guardar"}
        </Button>
        <Button
          type="button"
          disabled={pendiente || !!falta || !!anexoInvalido}
          onClick={() => {
            if (
              window.confirm(
                "¿Enviar el acta a aprobación? No podrás cambiarla mientras la revisan, salvo que la retomes.",
              )
            )
              guardar(true);
          }}
        >
          Enviar a aprobación
        </Button>
        <span role="status" className="text-sm text-muted-foreground">
          {anexoInvalido
            ? `Completa el título y el enlace del anexo ${anexoInvalido.numero}.`
            : (falta ??
              (sucio ? "Hay cambios sin guardar." : "Todo guardado."))}
        </span>
      </div>
    </div>
  );
}

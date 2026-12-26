import { describe, expect, it } from "vitest";
import { notificacionHref } from "@/lib/notificaciones";
import type { Notificacion } from "@/lib/tipos";

const n = (datos: Partial<Notificacion>) =>
  notificacionHref({ entidad_id: "x", ...datos } as Notificacion);

describe("notificacionHref", () => {
  it("lleva la firma pendiente a Documentos, donde se decide", () => {
    expect(n({ entidad_tipo: "registro", tipo: "aprobacion_pendiente" })).toBe(
      "/documentos",
    );
    expect(n({ entidad_tipo: "registro", tipo: "registro_completado" })).toBe(
      "/registros",
    );
  });
});

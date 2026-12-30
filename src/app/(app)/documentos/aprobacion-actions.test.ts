import { describe, it, expect, vi } from "vitest";

const rpc = vi.hoisted(() => vi.fn());
vi.mock("next/headers", () => ({ headers: vi.fn() }));
vi.mock("next/cache", () => ({ revalidatePath: vi.fn() }));
vi.mock("@/lib/notificaciones-server", () => ({
  emitirNotificaciones: vi.fn(),
}));
vi.mock("@/lib/auth/guard", () => ({
  requireAuth: async () => ({ supabase: { rpc }, user: { id: "u" } }),
}));
vi.mock("@/lib/auth/impersonacion", () => ({
  esSesionImpersonada: async () => true,
}));

import { decidirAprobacion } from "./aprobacion-actions";

describe("decidirAprobacion", () => {
  it('no firma en modo "Ver como"', async () => {
    const r = await decidirAprobacion(
      { ok: false, mensaje: "" },
      new FormData(),
    );
    expect(r.ok).toBe(false);
    expect(r.mensaje).toContain("Ver como");
    expect(rpc).not.toHaveBeenCalled();
  });
});

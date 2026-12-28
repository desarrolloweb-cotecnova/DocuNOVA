import { beforeEach, describe, expect, it, vi } from "vitest";

/** Navegador: descarta en silencio las cookies de más de 4096 bytes. */
const navegador = new Map<string, string>();
vi.mock("next/headers", () => ({
  cookies: async () => ({
    getAll: () => [...navegador].map(([name, value]) => ({ name, value })),
    get: (name: string) =>
      navegador.has(name) ? { name, value: navegador.get(name)! } : undefined,
    set: (name: string, value: string) => {
      if (name.length + encodeURIComponent(value).length <= 4096) {
        navegador.set(name, value);
      }
    },
    delete: (name: string) => navegador.delete(name),
  }),
}));

import { respaldarYlimpiarSesion, restaurarSesion } from "./impersonacion";

describe("respaldo de la sesión en «Ver como»", () => {
  beforeEach(() => navegador.clear());

  it("restaura una sesión repartida en varias cookies", async () => {
    const sesion = [
      ["sb-x-auth-token.0", `base64-${"a".repeat(3173)}`],
      ["sb-x-auth-token.1", "b".repeat(1500)],
    ] as const;
    for (const [n, v] of sesion) navegador.set(n, v);

    await respaldarYlimpiarSesion();
    expect(navegador.has("sb-x-auth-token.0")).toBe(false);
    navegador.set("sb-x-auth-token.0", "sesión del objetivo");

    expect(await restaurarSesion()).toBe(true);
    expect([...navegador]).toEqual(sesion);
  });

  it("sin respaldo no deja ninguna sesión", async () => {
    navegador.set("sb-x-auth-token.0", "sesión del objetivo");
    expect(await restaurarSesion()).toBe(false);
    expect(navegador.size).toBe(0);
  });
});

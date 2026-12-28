// @vitest-environment node
import { beforeEach, describe, expect, it, vi } from "vitest";
import { NextRequest, NextResponse } from "next/server";
import { updateSession } from "@/lib/supabase/proxy";
import { proxy } from "./proxy";

vi.mock("@/lib/supabase/proxy", () => ({ updateSession: vi.fn() }));

const HORA = 60 * 60 * 1000;

function conUsuario(email: string, horas: number) {
  vi.mocked(updateSession).mockResolvedValue({
    response: NextResponse.next(),
    user: {
      email,
      last_sign_in_at: new Date(Date.now() - horas * HORA).toISOString(),
    },
  } as Awaited<ReturnType<typeof updateSession>>);
}

async function destino(ruta: string) {
  const respuesta = await proxy(
    new NextRequest(`https://docunova.test${ruta}`),
  );
  return respuesta.headers.get("location");
}

describe("proxy: cierre de sesiones no válidas", () => {
  beforeEach(() => vi.clearAllMocks());

  it("envía la sesión vencida a cerrar sesión", async () => {
    conUsuario("a@cotecnova.edu.co", 9);
    expect(await destino("/dashboard")).toBe(
      "https://docunova.test/auth/signout?reason=expirada",
    );
  });

  it("no redirige el cierre de sesión a sí mismo (sesión vencida)", async () => {
    conUsuario("a@cotecnova.edu.co", 9);
    expect(await destino("/auth/signout?reason=expirada")).toBeNull();
  });

  it("no redirige el cierre de sesión a sí mismo (dominio ajeno)", async () => {
    conUsuario("a@gmail.com", 1);
    expect(await destino("/dashboard")).toBe(
      "https://docunova.test/auth/signout?reason=domain",
    );
    expect(await destino("/auth/signout?reason=domain")).toBeNull();
  });
});

import { afterEach, describe, expect, it, vi } from "vitest";
import { enviarCorreo } from "./correo";

vi.mock("server-only", () => ({}));

const MENSAJE = { para: "ana@x.co", asunto: "A", texto: "T", html: "<p>T</p>" };

function configurar(respuesta: () => Promise<Response>) {
  vi.stubEnv("RESEND_API_KEY", "clave");
  vi.stubEnv("RESEND_FROM_EMAIL", "ventanilla@cotecnova.edu.co");
  vi.spyOn(console, "error").mockImplementation(() => {});
  const fetch = vi.fn(respuesta);
  vi.stubGlobal("fetch", fetch);
  return fetch;
}

describe("enviarCorreo", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("no envía nada si no está configurado", async () => {
    const fetch = configurar(async () => new Response("{}"));
    vi.stubEnv("RESEND_API_KEY", "");
    expect(await enviarCorreo(MENSAJE)).toBe(false);
    expect(fetch).not.toHaveBeenCalled();
  });

  it("envía por Resend a un solo destinatario", async () => {
    const fetch = configurar(async () => new Response('{"id":"1"}'));
    expect(await enviarCorreo(MENSAJE)).toBe(true);
    const [url, opciones] = fetch.mock.calls[0] as unknown as [
      string,
      RequestInit,
    ];
    expect(url).toBe("https://api.resend.com/emails");
    expect(JSON.parse(opciones.body as string)).toMatchObject({
      from: "Ventanilla Cotecnova <ventanilla@cotecnova.edu.co>",
      to: ["ana@x.co"],
      subject: "A",
    });
  });

  it("avisa que no se envió si se agota el cupo o falla la red", async () => {
    configurar(async () => new Response("{}", { status: 429 }));
    expect(await enviarCorreo(MENSAJE)).toBe(false);
    configurar(async () => Promise.reject(new Error("red")));
    expect(await enviarCorreo(MENSAJE)).toBe(false);
  });
});

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
vi.mock("@/lib/drive", () => ({
  credencialesGoogle: () => true,
  tokenGoogle: async () => "token",
}));
import { eliminarEvento, guardarEvento } from "./calendar";

const evento = {
  id: "00000000-0000-4000-8000-000000000001",
  asunto: "Comité",
  descripcion: "",
  lugar: null,
  inicio: "2027-02-01T15:00:00Z",
  fin: "2027-02-01T16:00:00Z",
  conMeet: true,
  participantes: [{ email: "Ana@x.co", nombre: "Ana", opcional: false }],
};
const ID = "00000000000040008000000000000001";
const llamadas: { metodo: string; url: string; cuerpo: unknown }[] = [];

function responder(...respuestas: [number, unknown][]) {
  vi.stubGlobal(
    "fetch",
    vi.fn(async (url: string, o: RequestInit) => {
      llamadas.push({
        metodo: o.method!,
        url,
        cuerpo: o.body && JSON.parse(o.body as string),
      });
      const [estado, datos] = respuestas.shift()!;
      return new Response(JSON.stringify(datos), { status: estado });
    }),
  );
}

beforeEach(() => {
  llamadas.length = 0;
  vi.stubEnv("GOOGLE_CALENDAR_ID", "primary");
});
afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

describe("guardarEvento", () => {
  it("crea el evento con id propio, invitados y Meet", async () => {
    responder(
      [404, { error: { message: "Not Found" } }],
      [200, { hangoutLink: "https://meet.google.com/abc" }],
    );
    expect(await guardarEvento(evento)).toEqual({
      meet: "https://meet.google.com/abc",
      confirmados: [],
    });
    expect(llamadas[1].metodo).toBe("POST");
    expect(llamadas[1].url).toContain("sendUpdates=all");
    expect(llamadas[1].cuerpo).toMatchObject({
      id: ID,
      conferenceData: { createRequest: {} },
      attendees: [{ email: "Ana@x.co", responseStatus: "needsAction" }],
    });
  });

  it("al actualizar conserva respuestas y Meet, y trae quién aceptó", async () => {
    const meet = "https://meet.google.com/abc";
    responder(
      [
        200,
        {
          hangoutLink: meet,
          attendees: [{ email: "ana@x.co", responseStatus: "accepted" }],
        },
      ],
      [200, { hangoutLink: meet }],
    );
    expect(await guardarEvento(evento)).toEqual({
      meet,
      confirmados: ["ana@x.co"],
    });
    expect(llamadas[1].metodo).toBe("PATCH");
    expect(llamadas[1].cuerpo).toMatchObject({
      attendees: [{ responseStatus: "accepted" }],
    });
    expect(llamadas[1].cuerpo).not.toHaveProperty("conferenceData");
  });

  it("quita Meet si pasó a presencial", async () => {
    responder([200, { hangoutLink: "x" }], [200, { hangoutLink: "x" }]);
    const r = await guardarEvento({ ...evento, conMeet: false });
    expect(r.meet).toBeNull();
    expect(llamadas[1].cuerpo).toHaveProperty("conferenceData", null);
  });

  it("informa el error de Google sin intentar crear", async () => {
    responder([403, { error: { message: "insufficient scopes" } }]);
    await expect(guardarEvento(evento)).rejects.toThrow("insufficient scopes");
    expect(llamadas).toHaveLength(1);
  });
});

it("eliminar un evento que ya no existe no falla", async () => {
  responder([410, { error: { message: "Gone" } }]);
  await expect(eliminarEvento(evento.id)).resolves.toBeUndefined();
});

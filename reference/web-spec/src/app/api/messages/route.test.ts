import { describe, expect, it } from "vitest";
import { MessageSchema, type Message } from "@/lib/contracts/data";
import { jsonRequest, params, setNow, withTemporaryDataDir } from "@/lib/data/testing";

withTemporaryDataDir();

async function routes() {
  return { collection: await import("./route"), single: await import("./[id]/route") };
}

async function post(body: unknown): Promise<Message> {
  const { collection } = await routes();
  const response = await collection.POST(jsonRequest("/api/messages", "POST", body));
  expect(response.status).toBe(201);
  return MessageSchema.parse(await response.json());
}

async function list(query = ""): Promise<string[]> {
  const { collection } = await routes();
  const response = await collection.GET(jsonRequest(`/api/messages${query}`, "GET"));
  expect(response.status).toBe(200);
  return ((await response.json()) as Message[]).map((message) => message.text);
}

describe("/api/messages", () => {
  it("renvoie une liste vide", async () => {
    expect(await list()).toEqual([]);
    expect(await list("?all=1")).toEqual([]);
  });

  it("cree un message avec les valeurs par defaut et des dates ramenees en UTC", async () => {
    setNow("2026-12-06T10:00:00.000Z");
    const simple = await post({ text: " Poubelles ce soir " });
    expect(simple).toEqual({
      id: simple.id,
      text: "Poubelles ce soir",
      author: null,
      showFrom: null,
      expiresAt: null,
      createdAt: "2026-12-06T10:00:00.000Z",
    });
    const dated = await post({
      text: "Colis",
      author: "Sarah",
      showFrom: "2026-12-07T08:00:00+01:00",
    });
    expect(dated).toMatchObject({
      author: "Sarah",
      showFrom: "2026-12-07T07:00:00.000Z",
      expiresAt: null,
    });
  });

  it("ne renvoie par defaut que les messages visibles maintenant, tout avec all=1", async () => {
    setNow("2026-12-06T08:00:00.000Z");
    await post({ text: "Toujours" });
    setNow("2026-12-06T08:01:00.000Z");
    await post({ text: "Demain", showFrom: "2026-12-07T00:00:00Z" });
    setNow("2026-12-06T08:02:00.000Z");
    await post({ text: "Perime a midi", expiresAt: "2026-12-06T12:00:00Z" });

    setNow("2026-12-06T11:59:59.000Z");
    expect(await list()).toEqual(["Perime a midi", "Toujours"]);
    expect(await list("?all=0")).toEqual(["Perime a midi", "Toujours"]);

    setNow("2026-12-06T12:00:00.000Z");
    expect(await list()).toEqual(["Toujours"]);
    expect(await list("?all=1")).toEqual(["Perime a midi", "Demain", "Toujours"]);

    setNow("2026-12-07T00:00:00.000Z");
    expect(await list()).toEqual(["Demain", "Toujours"]);
  });

  it("refuse un parametre all inattendu", async () => {
    const { collection } = await routes();
    const response = await collection.GET(jsonRequest("/api/messages?all=oui", "GET"));
    expect(response.status).toBe(400);
    expect((await response.json()).error.code).toBe("invalid_query");
  });

  it("refuse un texte vide ou une date illisible", async () => {
    const { collection } = await routes();
    for (const body of [
      { text: "" },
      { text: "Colis", showFrom: "demain" },
      { text: "Colis", expiresAt: "2026-12-07" },
    ]) {
      const response = await collection.POST(jsonRequest("/api/messages", "POST", body));
      expect(response.status).toBe(400);
      expect(await response.json()).toEqual({
        error: { code: "invalid_body", message: "Donnees invalides" },
      });
    }
    expect(await list("?all=1")).toEqual([]);
  });

  it("supprime un message et repond 404 ensuite", async () => {
    const { single } = await routes();
    const message = await post({ text: "A jeter" });
    const request = () => jsonRequest(`/api/messages/${message.id}`, "DELETE");

    const removed = await single.DELETE(request(), params({ id: message.id }));
    expect(removed.status).toBe(200);
    expect(await removed.json()).toEqual({ ok: true });

    const again = await single.DELETE(request(), params({ id: message.id }));
    expect(again.status).toBe(404);
    expect(await again.json()).toEqual({
      error: { code: "not_found", message: "Message introuvable" },
    });
    expect(await list("?all=1")).toEqual([]);
  });
});

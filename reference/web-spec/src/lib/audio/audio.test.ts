import { afterEach, describe, expect, it, vi } from "vitest";
import { AudioStateSchema, type AudioState } from "@/lib/contracts/audio";
import { DemoAudioTransport } from "./demo-transport";
import { getAudioTransport } from "./index";
import { createAudioEventStream } from "./sse";
import { AudioTransportError, isAudioTransportError } from "./transport";

const START = Date.UTC(2026, 11, 7, 9, 0);

function setup() {
  const clock = { now: START };
  const transport = new DemoAudioTransport({ now: () => clock.now });
  const advance = (seconds: number) => {
    clock.now += seconds * 1000;
  };
  return { clock, transport, advance };
}

afterEach(() => {
  vi.useRealTimers();
});

describe("transport audio de demonstration", () => {
  it("expose l'etat initial de la maquette", async () => {
    const { transport } = setup();
    const state = await transport.getState();
    expect(AudioStateSchema.safeParse(state).success).toBe(true);
    expect(state).toMatchObject({ source: "demo", online: true, playing: true, masterVolume: 42 });
    expect(state.track).toEqual({
      title: "Lumière bleue",
      artist: null,
      album: null,
      positionSec: 0,
      durationSec: 245,
      artworkColorHex: "#3B6FD9",
    });
    expect(state.outputs).toEqual([
      { id: "homepod", name: "HomePod", kind: "airplay2", active: true, volume: 45 },
      { id: "apple-tv", name: "Apple TV", kind: "airplay2", active: true, volume: 40 },
      { id: "geneva", name: "Geneva", kind: "airplay1", active: true, volume: 55 },
    ]);
    expect(state.updatedAt).toBe("2026-12-07T09:00:00.000Z");
  });

  it("fait avancer la position avec l'horloge quand ca joue", async () => {
    const { transport, advance } = setup();
    advance(30.5);
    const state = await transport.getState();
    expect(state.track?.positionSec).toBe(30.5);
    expect(state.updatedAt).toBe("2026-12-07T09:00:30.500Z");
  });

  it("fige la position en pause et la reprend a la lecture", async () => {
    const { transport, advance } = setup();
    advance(10);
    const paused = await transport.send({ type: "pause" });
    expect(paused).toMatchObject({ playing: false, track: { positionSec: 10 } });
    advance(60);
    expect((await transport.getState()).track?.positionSec).toBe(10);

    const resumed = await transport.send({ type: "play" });
    expect(resumed).toMatchObject({ playing: true, track: { positionSec: 10 } });
    advance(5);
    expect((await transport.getState()).track?.positionSec).toBe(15);
  });

  it("bascule lecture et pause", async () => {
    const { transport } = setup();
    expect((await transport.send({ type: "toggle" })).playing).toBe(false);
    expect((await transport.send({ type: "toggle" })).playing).toBe(true);
    expect((await transport.send({ type: "play" })).playing).toBe(true);
  });

  it("parcourt les morceaux d'exemple dans les deux sens", async () => {
    const { transport, advance } = setup();
    advance(42);
    const second = await transport.send({ type: "next" });
    expect(second.track).toMatchObject({
      title: "Sable et néons",
      positionSec: 0,
      durationSec: 212,
    });
    const third = await transport.send({ type: "next" });
    expect(third.track?.title).toBe("Les toits à cinq heures");
    expect((await transport.send({ type: "next" })).track?.title).toBe("Lumière bleue");
    expect((await transport.send({ type: "previous" })).track?.title).toBe(
      "Les toits à cinq heures",
    );
    expect((await transport.send({ type: "previous" })).track?.title).toBe("Sable et néons");
  });

  it("enchaine sur le morceau suivant a la fin du morceau", async () => {
    const { transport, advance } = setup();
    advance(245 + 12);
    const state = await transport.getState();
    expect(state.track).toMatchObject({ title: "Sable et néons", positionSec: 12 });
    advance(212 + 301 + 245);
    expect((await transport.getState()).track).toMatchObject({
      title: "Sable et néons",
      positionSec: 12,
    });
  });

  it("regle le volume general et celui d'une sortie", async () => {
    const { transport } = setup();
    expect((await transport.send({ type: "setMasterVolume", volume: 67 })).masterVolume).toBe(67);
    const state = await transport.send({ type: "setOutputVolume", outputId: "geneva", volume: 20 });
    expect(state.outputs.find((output) => output.id === "geneva")?.volume).toBe(20);
    expect(state.outputs.find((output) => output.id === "homepod")?.volume).toBe(45);
    expect(state.masterVolume).toBe(67);
  });

  it("active et desactive une sortie", async () => {
    const { transport } = setup();
    const off = await transport.send({
      type: "setOutputActive",
      outputId: "apple-tv",
      active: false,
    });
    expect(off.outputs.find((output) => output.id === "apple-tv")?.active).toBe(false);
    const on = await transport.send({
      type: "setOutputActive",
      outputId: "apple-tv",
      active: true,
    });
    expect(on.outputs.find((output) => output.id === "apple-tv")?.active).toBe(true);
  });

  it("refuse une sortie inconnue sans rien changer", async () => {
    const { transport } = setup();
    const before = await transport.getState();
    const attempt = transport.send({ type: "setOutputVolume", outputId: "cuisine", volume: 10 });
    await expect(attempt).rejects.toBeInstanceOf(AudioTransportError);
    await expect(attempt).rejects.toMatchObject({ code: "unknown_output" });
    expect(await transport.getState()).toEqual(before);
  });

  it("previent les abonnes a chaque commande, jusqu'au desabonnement", async () => {
    const { transport } = setup();
    const received: AudioState[] = [];
    const unsubscribe = transport.subscribe((state) => received.push(state));
    const state = await transport.send({ type: "pause" });
    expect(received).toEqual([state]);
    unsubscribe();
    await transport.send({ type: "play" });
    expect(received).toHaveLength(1);
  });

  it("previent les abonnes quand le morceau se termine tout seul", async () => {
    vi.useFakeTimers({ now: START });
    const transport = new DemoAudioTransport();
    const received: AudioState[] = [];
    const unsubscribe = transport.subscribe((state) => received.push(state));
    await vi.advanceTimersByTimeAsync(244_000);
    expect(received).toHaveLength(0);
    await vi.advanceTimersByTimeAsync(2000);
    expect(received).toHaveLength(1);
    expect(received[0]?.track?.title).toBe("Sable et néons");
    unsubscribe();
    expect(vi.getTimerCount()).toBe(0);
  });

  it("reconnait ses erreurs meme creees par une autre copie du module", () => {
    const foreign = Object.assign(new Error("unknown_output"), {
      name: "AudioTransportError",
      code: "unknown_output",
    });
    expect(isAudioTransportError(foreign)).toBe(true);
    expect(isAudioTransportError(new AudioTransportError("offline"))).toBe(true);
    expect(isAudioTransportError(new Error("unknown_output"))).toBe(false);
    expect(
      isAudioTransportError(Object.assign(new Error("x"), { name: "AudioTransportError" })),
    ).toBe(false);
  });

  it("partage une seule instance entre les routes", () => {
    expect(getAudioTransport()).toBe(getAudioTransport());
  });
});

describe("flux SSE audio", () => {
  async function readChunk(reader: ReadableStreamDefaultReader<Uint8Array>): Promise<string> {
    const { value } = await reader.read();
    return new TextDecoder().decode(value);
  }

  function parseState(chunk: string): AudioState {
    expect(chunk.startsWith("event: state\ndata: ")).toBe(true);
    expect(chunk.endsWith("\n\n")).toBe(true);
    return AudioStateSchema.parse(JSON.parse(chunk.slice("event: state\ndata: ".length)));
  }

  it("envoie l'etat a l'ouverture, a chaque changement, puis un maintien toutes les 20 s", async () => {
    vi.useFakeTimers({ now: START });
    const transport = new DemoAudioTransport();
    const abort = new AbortController();
    const reader = createAudioEventStream(transport, abort.signal).getReader();

    expect(await readChunk(reader)).toBe("retry: 3000\n\n");
    expect(parseState(await readChunk(reader)).track?.title).toBe("Lumière bleue");

    await transport.send({ type: "setMasterVolume", volume: 30 });
    expect(parseState(await readChunk(reader)).masterVolume).toBe(30);

    await vi.advanceTimersByTimeAsync(20_000);
    expect(await readChunk(reader)).toBe(": maintien\n\n");

    abort.abort();
    expect((await reader.read()).done).toBe(true);
    expect(vi.getTimerCount()).toBe(0);
  });

  it("libere l'abonnement quand le lecteur annule le flux", async () => {
    vi.useFakeTimers({ now: START });
    const transport = new DemoAudioTransport();
    const unsubscribe = vi.fn();
    const subscribe = vi.spyOn(transport, "subscribe").mockReturnValue(unsubscribe);
    const reader = createAudioEventStream(transport, new AbortController().signal).getReader();
    await readChunk(reader);
    expect(subscribe).toHaveBeenCalledTimes(1);
    await reader.cancel();
    expect(unsubscribe).toHaveBeenCalledTimes(1);
    expect(vi.getTimerCount()).toBe(0);
  });

  it("n'ouvre rien si la connexion est deja fermee", async () => {
    const transport = new DemoAudioTransport({ now: () => START });
    const subscribe = vi.spyOn(transport, "subscribe");
    const abort = new AbortController();
    abort.abort();
    const reader = createAudioEventStream(transport, abort.signal).getReader();
    expect((await reader.read()).done).toBe(true);
    expect(subscribe).not.toHaveBeenCalled();
  });
});

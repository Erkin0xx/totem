import "server-only";
import type { AudioCommand, AudioOutput, AudioState } from "@/lib/contracts/audio";
import { log } from "@/lib/log";
import { AudioTransportError, type AudioStateListener, type AudioTransport } from "./transport";

type DemoTrack = { title: string; durationSec: number; artworkColorHex: string };

/** Titres inventes pour la demonstration : ni vrais morceaux ni vrais artistes. */
const DEMO_TRACKS: readonly [DemoTrack, ...DemoTrack[]] = [
  { title: "Lumière bleue", durationSec: 245, artworkColorHex: "#3B6FD9" },
  { title: "Sable et néons", durationSec: 212, artworkColorHex: "#D98A3B" },
  { title: "Les toits à cinq heures", durationSec: 301, artworkColorHex: "#6B5BD6" },
];

const DEMO_OUTPUTS: readonly AudioOutput[] = [
  { id: "homepod", name: "HomePod", kind: "airplay2", active: true, volume: 45 },
  { id: "apple-tv", name: "Apple TV", kind: "airplay2", active: true, volume: 40 },
  { id: "geneva", name: "Geneva", kind: "airplay1", active: true, volume: 55 },
];

const TRACK_END_MARGIN_MS = 50;

export type DemoAudioTransportOptions = { now?: () => number };

/** Faux Mac en memoire : applique chaque commande du contrat et fait avancer la lecture avec l'horloge. */
export class DemoAudioTransport implements AudioTransport {
  private readonly now: () => number;
  private readonly listeners = new Set<AudioStateListener>();
  private readonly outputs: AudioOutput[] = DEMO_OUTPUTS.map((output) => ({ ...output }));
  private playing = true;
  private masterVolume = 42;
  private trackIndex = 0;
  /** Position dans le morceau a l'instant `anchorMs`. */
  private positionSec = 0;
  private anchorMs: number;
  private trackEndTimer: ReturnType<typeof setTimeout> | null = null;

  constructor(options: DemoAudioTransportOptions = {}) {
    this.now = options.now ?? (() => Date.now());
    this.anchorMs = this.now();
  }

  async getState(): Promise<AudioState> {
    const now = this.now();
    this.advanceTo(now);
    return this.snapshot(now);
  }

  async send(command: AudioCommand): Promise<AudioState> {
    const now = this.now();
    this.advanceTo(now);
    this.apply(command);
    const state = this.snapshot(now);
    this.emit(state);
    this.scheduleTrackEnd();
    return state;
  }

  subscribe(listener: AudioStateListener): () => void {
    this.listeners.add(listener);
    this.advanceTo(this.now());
    this.scheduleTrackEnd();
    return () => {
      this.listeners.delete(listener);
      if (this.listeners.size === 0) this.clearTrackEndTimer();
    };
  }

  private get track(): DemoTrack {
    return DEMO_TRACKS[this.trackIndex] ?? DEMO_TRACKS[0];
  }

  private apply(command: AudioCommand): void {
    switch (command.type) {
      case "play":
        this.playing = true;
        return;
      case "pause":
        this.playing = false;
        return;
      case "toggle":
        this.playing = !this.playing;
        return;
      case "next":
        this.selectTrack(this.trackIndex + 1);
        return;
      case "previous":
        this.selectTrack(this.trackIndex - 1);
        return;
      case "setMasterVolume":
        this.masterVolume = command.volume;
        return;
      case "setOutputVolume":
        this.output(command.outputId).volume = command.volume;
        return;
      case "setOutputActive":
        this.output(command.outputId).active = command.active;
        return;
    }
  }

  private selectTrack(index: number): void {
    this.trackIndex = (index + DEMO_TRACKS.length) % DEMO_TRACKS.length;
    this.positionSec = 0;
  }

  private output(id: string): AudioOutput {
    const output = this.outputs.find((candidate) => candidate.id === id);
    if (!output) throw new AudioTransportError("unknown_output");
    return output;
  }

  /** Reporte le temps ecoule sur la position et enchaine les morceaux termines. */
  private advanceTo(now: number): void {
    if (this.playing) {
      let position = this.positionSec + Math.max(0, now - this.anchorMs) / 1000;
      while (position >= this.track.durationSec) {
        position -= this.track.durationSec;
        this.trackIndex = (this.trackIndex + 1) % DEMO_TRACKS.length;
      }
      this.positionSec = position;
    }
    this.anchorMs = now;
  }

  private snapshot(now: number): AudioState {
    const track = this.track;
    return {
      source: "demo",
      online: true,
      playing: this.playing,
      masterVolume: this.masterVolume,
      track: {
        title: track.title,
        artist: null,
        album: null,
        positionSec: Math.round(this.positionSec * 10) / 10,
        durationSec: track.durationSec,
        artworkColorHex: track.artworkColorHex,
      },
      outputs: this.outputs.map((output) => ({ ...output })),
      updatedAt: new Date(now).toISOString(),
    };
  }

  private emit(state: AudioState): void {
    for (const listener of this.listeners) {
      try {
        listener(state);
      } catch (error) {
        log.warn("audio.demo abonne en erreur", error);
      }
    }
  }

  private clearTrackEndTimer(): void {
    if (this.trackEndTimer) clearTimeout(this.trackEndTimer);
    this.trackEndTimer = null;
  }

  /** Tant que quelqu'un ecoute, previent les abonnes quand le morceau en cours se termine. */
  private scheduleTrackEnd(): void {
    this.clearTrackEndTimer();
    if (!this.playing || this.listeners.size === 0) return;
    const remainingMs = (this.track.durationSec - this.positionSec) * 1000;
    this.trackEndTimer = setTimeout(() => {
      const now = this.now();
      this.advanceTo(now);
      this.emit(this.snapshot(now));
      this.scheduleTrackEnd();
    }, remainingMs + TRACK_END_MARGIN_MS);
    this.trackEndTimer.unref?.();
  }
}

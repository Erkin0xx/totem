import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { createOverlay } from "./overlay";
import { createThrottle } from "./throttle";

describe("createThrottle", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("envoie le premier appel tout de suite, puis au plus un par intervalle, et toujours la derniere valeur", () => {
    const sent: number[] = [];
    const throttle = createThrottle<number>((value) => sent.push(value), 250);

    for (let value = 1; value <= 100; value += 1) {
      throttle.call(value);
      vi.advanceTimersByTime(10);
    }
    expect(sent[0]).toBe(1);
    expect(sent.length).toBeGreaterThanOrEqual(4);
    expect(sent.length).toBeLessThanOrEqual(5);

    vi.advanceTimersByTime(250);
    expect(sent[sent.length - 1]).toBe(100);
    expect(sent.length).toBeLessThanOrEqual(6);
  });

  it("flush envoie la valeur retenue sans attendre, une seule fois", () => {
    const sent: number[] = [];
    const throttle = createThrottle<number>((value) => sent.push(value), 250);
    throttle.call(1);
    throttle.call(2);
    throttle.call(3);
    throttle.flush();
    expect(sent).toEqual([1, 3]);
    vi.advanceTimersByTime(1000);
    expect(sent).toEqual([1, 3]);
  });

  it("cancel abandonne la valeur retenue", () => {
    const sent: number[] = [];
    const throttle = createThrottle<number>((value) => sent.push(value), 250);
    throttle.call(1);
    throttle.call(2);
    throttle.cancel();
    vi.advanceTimersByTime(1000);
    expect(sent).toEqual([1]);
  });
});

describe("createOverlay", () => {
  it("cumule les modifications d'une meme cle et ne se leve que pour la plus recente", () => {
    const overlay = createOverlay<{ on: boolean; brightness: number }>();
    const first = overlay.apply("l1", { on: true });
    const second = overlay.apply("l1", { brightness: 40 });
    expect(overlay.get("l1")).toEqual({ on: true, brightness: 40 });
    expect(overlay.settle("l1", first)).toBe(false);
    expect(overlay.size).toBe(1);
    expect(overlay.settle("l1", second)).toBe(true);
    expect(overlay.get("l1")).toBeUndefined();
    expect(overlay.size).toBe(0);
  });
});

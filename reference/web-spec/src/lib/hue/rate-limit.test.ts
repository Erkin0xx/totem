import { describe, expect, it } from "vitest";
import { createTtlCache } from "./cache";
import { createRateLimiter } from "./rate-limit";

function fakeClock() {
  let time = 1000;
  return {
    now: () => time,
    sleep: async (ms: number) => {
      time += ms;
    },
    advance: (ms: number) => {
      time += ms;
    },
  };
}

describe("createRateLimiter", () => {
  it("espace les departs et garde l'ordre d'arrivee", async () => {
    const clock = fakeClock();
    const schedule = createRateLimiter(100, clock);
    const starts: [string, number][] = [];
    await Promise.all(
      ["a", "b", "c"].map((name) =>
        schedule(async () => {
          starts.push([name, clock.now()]);
        }),
      ),
    );
    expect(starts).toEqual([
      ["a", 1000],
      ["b", 1100],
      ["c", 1200],
    ]);
  });

  it("n'attend pas quand la file est au repos", async () => {
    const clock = fakeClock();
    const schedule = createRateLimiter(1000, clock);
    await schedule(async () => undefined);
    clock.advance(5000);
    const before = clock.now();
    await schedule(async () => undefined);
    expect(clock.now()).toBe(before);
  });

  it("continue apres une tache en echec", async () => {
    const schedule = createRateLimiter(10, fakeClock());
    await expect(schedule(() => Promise.reject(new Error("boum")))).rejects.toThrow("boum");
    await expect(schedule(async () => "ok")).resolves.toBe("ok");
  });
});

describe("createTtlCache", () => {
  it("partage la lecture pendant la duree de vie puis recharge", async () => {
    let time = 0;
    let loads = 0;
    const cache = createTtlCache(
      2000,
      async () => ++loads,
      () => time,
    );
    expect(await Promise.all([cache.get(), cache.get()])).toEqual([1, 1]);
    time = 1999;
    expect(await cache.get()).toBe(1);
    time = 2000;
    expect(await cache.get()).toBe(2);
    cache.invalidate();
    expect(await cache.get()).toBe(3);
  });

  it("ne garde pas un echec", async () => {
    let fail = true;
    const cache = createTtlCache(2000, async () => {
      if (fail) throw new Error("boum");
      return "ok";
    });
    await expect(cache.get()).rejects.toThrow("boum");
    fail = false;
    await expect(cache.get()).resolves.toBe("ok");
  });
});

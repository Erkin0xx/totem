import { describe, expect, it } from "vitest";
import { createSessionToken, passcodeMatches, verifySessionToken } from "./session";

describe("session", () => {
  it("accepte un jeton valide et refuse un jeton altere ou expire", async () => {
    const now = 1_800_000_000_000;
    const token = await createSessionToken("secret", now);
    expect(await verifySessionToken(token, "secret", now)).toBe(true);
    expect(await verifySessionToken(token, "autre", now)).toBe(false);
    expect(await verifySessionToken(`${token}0`, "secret", now)).toBe(false);
    expect(await verifySessionToken(token, "secret", now + 1000 * 60 * 60 * 24 * 365)).toBe(false);
    expect(await verifySessionToken(undefined, "secret", now)).toBe(false);
  });

  it("compare le code d'acces", async () => {
    const config = { mode: "locked" as const, passcode: "4821", secret: "s" };
    expect(await passcodeMatches("4821", config)).toBe(true);
    expect(await passcodeMatches("4822", config)).toBe(false);
    expect(await passcodeMatches("", config)).toBe(false);
  });
});

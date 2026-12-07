import { describe, expect, it } from "vitest";
import {
  MODE_NAMES,
  byHueId,
  defaultModeSettings,
  isMessageVisible,
  newestFirst,
  normalizeMessageInput,
  oldestFirst,
} from "./rules";

const NOW = new Date("2026-12-06T12:00:00.000Z");

describe("isMessageVisible", () => {
  it("affiche un message sans dates", () => {
    expect(isMessageVisible({ showFrom: null, expiresAt: null }, NOW)).toBe(true);
  });

  it("attend showFrom, borne incluse", () => {
    expect(isMessageVisible({ showFrom: "2026-12-06T12:00:00.001Z", expiresAt: null }, NOW)).toBe(
      false,
    );
    expect(isMessageVisible({ showFrom: "2026-12-06T12:00:00.000Z", expiresAt: null }, NOW)).toBe(
      true,
    );
    expect(isMessageVisible({ showFrom: "2026-12-05T08:00:00.000Z", expiresAt: null }, NOW)).toBe(
      true,
    );
  });

  it("masque a partir de expiresAt, borne exclue", () => {
    expect(isMessageVisible({ showFrom: null, expiresAt: "2026-12-06T12:00:00.001Z" }, NOW)).toBe(
      true,
    );
    expect(isMessageVisible({ showFrom: null, expiresAt: "2026-12-06T12:00:00.000Z" }, NOW)).toBe(
      false,
    );
    expect(isMessageVisible({ showFrom: null, expiresAt: "2026-12-01T00:00:00.000Z" }, NOW)).toBe(
      false,
    );
  });

  it("combine les deux bornes et compare des instants, pas des chaines", () => {
    expect(
      isMessageVisible(
        { showFrom: "2026-12-06T13:30:00+02:00", expiresAt: "2026-12-06T13:00:00+00:30" },
        NOW,
      ),
    ).toBe(true);
    expect(
      isMessageVisible(
        { showFrom: "2026-12-06T08:00:00.000Z", expiresAt: "2026-12-06T09:00:00.000Z" },
        NOW,
      ),
    ).toBe(false);
  });

  it("masque un message dont une date stockee est illisible", () => {
    expect(isMessageVisible({ showFrom: "demain", expiresAt: null }, NOW)).toBe(false);
    expect(isMessageVisible({ showFrom: null, expiresAt: "bientot" }, NOW)).toBe(false);
  });
});

describe("normalizeMessageInput", () => {
  const base = { text: "Poubelles ce soir", author: null, showFrom: null, expiresAt: null };

  it("laisse les dates nulles et ramene les instants en UTC", () => {
    expect(normalizeMessageInput(base)).toEqual(base);
    expect(
      normalizeMessageInput({
        ...base,
        showFrom: "2026-12-07T08:00:00+01:00",
        expiresAt: "2026-12-08T00:00:00Z",
      }),
    ).toEqual({
      ...base,
      showFrom: "2026-12-07T07:00:00.000Z",
      expiresAt: "2026-12-08T00:00:00.000Z",
    });
  });

  it("refuse une date illisible ou sans fuseau", () => {
    expect(normalizeMessageInput({ ...base, showFrom: "demain" })).toBeNull();
    expect(normalizeMessageInput({ ...base, expiresAt: "2026-12-07T08:00:00" })).toBeNull();
    expect(normalizeMessageInput({ ...base, expiresAt: "2026-12-07" })).toBeNull();
  });
});

describe("tris", () => {
  const a = { id: "a", createdAt: "2026-12-01T10:00:00.000Z" };
  const b = { id: "b", createdAt: "2026-12-02T10:00:00.000Z" };
  const c = { id: "c", createdAt: "2026-12-02T10:00:00.000Z" };
  const d = { id: "d", createdAt: "2026-12-03T10:00:00.000Z" };

  it("newestFirst : plus recent d'abord, dernier ajoute d'abord a date egale", () => {
    expect(newestFirst([a, b, c, d]).map((item) => item.id)).toEqual(["d", "c", "b", "a"]);
    expect(newestFirst([d, b, a, c]).map((item) => item.id)).toEqual(["d", "c", "b", "a"]);
  });

  it("oldestFirst : ordre d'ajout conserve a date egale", () => {
    expect(oldestFirst([d, b, c, a]).map((item) => item.id)).toEqual(["a", "b", "c", "d"]);
    expect(oldestFirst([c, b]).map((item) => item.id)).toEqual(["c", "b"]);
  });

  it("ne modifie pas le tableau recu", () => {
    const source = [a, d];
    newestFirst(source);
    expect(source.map((item) => item.id)).toEqual(["a", "d"]);
  });

  it("byHueId trie par identifiant", () => {
    const lamp = (hueId: string) => ({ hueId, name: "Lampe", room: "Salon", x: 1, y: 1 });
    expect(byHueId([lamp("c"), lamp("a"), lamp("b")]).map((item) => item.hueId)).toEqual([
      "a",
      "b",
      "c",
    ]);
  });
});

describe("modes", () => {
  it("connait les quatre modes et leur valeur par defaut", () => {
    expect(MODE_NAMES).toEqual(["reveil", "bonne-nuit", "invite", "concentration"]);
    expect(defaultModeSettings("invite")).toEqual({
      name: "invite",
      enabled: false,
      settings: {},
      updatedAt: null,
    });
  });
});

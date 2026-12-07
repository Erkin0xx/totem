"use client";

import { useState } from "react";

const KEYS = ["1", "2", "3", "4", "5", "6", "7", "8", "9"];

function safeNext(): string {
  const next = new URLSearchParams(window.location.search).get("next");
  return next && next.startsWith("/") && !next.startsWith("//") ? next : "/";
}

export function LoginForm() {
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [pending, setPending] = useState(false);

  async function submit(passcode: string) {
    if (!passcode || pending) return;
    setPending(true);
    setError(null);
    try {
      const response = await fetch("/api/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ passcode }),
      });
      if (response.ok) {
        window.location.assign(safeNext());
        return;
      }
      const body = (await response.json().catch(() => null)) as { error?: { message?: string } } | null;
      setError(body?.error?.message ?? "Connexion impossible");
      setCode("");
    } catch {
      setError("Connexion impossible");
    } finally {
      setPending(false);
    }
  }

  return (
    <form
      className="flex w-full max-w-xs flex-col items-center gap-5"
      onSubmit={(event) => {
        event.preventDefault();
        void submit(code);
      }}
    >
      <label className="sr-only" htmlFor="passcode">
        Code d&apos;acces
      </label>
      <input
        id="passcode"
        type="password"
        inputMode="numeric"
        autoComplete="current-password"
        value={code}
        onChange={(event) => setCode(event.target.value)}
        aria-describedby={error ? "passcode-error" : undefined}
        className="h-14 w-full rounded-control bg-surface text-center text-2xl tracking-[0.4em] outline-none focus-visible:ring-2 focus-visible:ring-accent"
      />
      <div className="grid w-full grid-cols-3 gap-3">
        {KEYS.map((key) => (
          <button
            key={key}
            type="button"
            onClick={() => setCode((current) => (current + key).slice(0, 64))}
            className="h-16 rounded-control bg-surface text-2xl font-semibold active:bg-surface-2"
          >
            {key}
          </button>
        ))}
        <button
          type="button"
          onClick={() => setCode((current) => current.slice(0, -1))}
          className="h-16 rounded-control bg-surface text-base font-semibold text-muted active:bg-surface-2"
        >
          Effacer
        </button>
        <button
          type="button"
          onClick={() => setCode((current) => (current + "0").slice(0, 64))}
          className="h-16 rounded-control bg-surface text-2xl font-semibold active:bg-surface-2"
        >
          0
        </button>
        <button
          type="submit"
          disabled={pending || code.length === 0}
          className="h-16 rounded-control bg-primary text-base font-semibold text-primary-text disabled:opacity-40"
        >
          Entrer
        </button>
      </div>
      <p id="passcode-error" role="alert" className="min-h-6 text-sm text-danger">
        {error}
      </p>
    </form>
  );
}

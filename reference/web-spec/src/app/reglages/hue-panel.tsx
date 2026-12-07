"use client";

import { useState } from "react";
import { OkSchema } from "@/lib/contracts";
import { apiSend, errorMessage } from "@/lib/client/api";
import { useHueStatus } from "@/lib/client/hooks";
import { lightsStore, scenesResource } from "@/lib/client/lights";
import { hueStatusResource } from "@/lib/client/stores";
import { formatLongDate } from "@/lib/format/date";
import { ErrorNote } from "@/components/ui/error-note";
import { Skeleton } from "@/components/ui/skeleton";

const ACTION = "flex h-11 items-center justify-center rounded-control px-4 text-[15px] font-semibold";

function expiryText(expiresAt: string | null): string | null {
  if (expiresAt === null) return null;
  const date = new Date(expiresAt);
  return Number.isNaN(date.getTime()) ? null : `Autorisation valable jusqu'au ${formatLongDate(date).toLowerCase()}.`;
}

export function HuePanel() {
  const { status, data, error } = useHueStatus();
  const [pending, setPending] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);

  if (status === "loading") {
    return (
      <div aria-busy="true" className="mt-3 flex flex-col gap-3">
        <Skeleton className="h-5 w-3/4" />
        <Skeleton className="h-11 w-36" />
      </div>
    );
  }
  if (data === null) {
    return (
      <ErrorNote
        message={error ?? "L'état de Hue est indisponible."}
        onRetry={() => void hueStatusResource.refresh()}
        className="mt-3"
      />
    );
  }

  async function disconnect() {
    setPending(true);
    setFailure(null);
    try {
      await apiSend("POST", "/api/hue/disconnect", OkSchema);
      await Promise.all([hueStatusResource.refresh(), lightsStore.refresh(), scenesResource.refresh()]);
    } catch (cause) {
      setFailure(errorMessage(cause));
    } finally {
      setPending(false);
    }
  }

  if (!data.configured) {
    return (
      <div className="mt-2 flex flex-col gap-3">
        <p className="text-[15px] text-muted">
          Il manque les identifiants Hue (<code className="text-text">HUE_CLIENT_ID</code> et{" "}
          <code className="text-text">HUE_CLIENT_SECRET</code>) dans <code className="text-text">.env.local</code>.
        </p>
        <button type="button" disabled className={`${ACTION} self-start bg-primary text-primary-text opacity-40`}>
          Relier Hue
        </button>
      </div>
    );
  }

  if (!data.connected) {
    return (
      <div className="mt-2 flex flex-col gap-3">
        <p className="text-[15px] text-muted">Le pont n&apos;est pas encore relié. Tu seras envoyé sur le site de Philips Hue pour autoriser Totem.</p>
        <a href="/api/hue/authorize" className={`${ACTION} self-start bg-primary text-primary-text`}>
          Relier Hue
        </a>
      </div>
    );
  }

  return (
    <div className="mt-2 flex flex-col gap-3">
      <p className="text-[15px] text-muted">
        <span aria-hidden="true" className="mr-2 inline-block size-2.5 rounded-full bg-positive" />
        <span className="font-semibold text-text">Relié.</span> {expiryText(data.expiresAt) ?? "Totem pilote les lampes."}
      </p>
      <button
        type="button"
        disabled={pending}
        onClick={() => void disconnect()}
        className={`${ACTION} self-start bg-surface-2 active:bg-surface-3 disabled:opacity-40`}
      >
        Déconnecter
      </button>
      {failure !== null ? (
        <p role="alert" className="text-[15px] text-danger">
          {failure}
        </p>
      ) : null}
    </div>
  );
}

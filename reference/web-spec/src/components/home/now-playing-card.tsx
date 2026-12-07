"use client";

import { useEffect, useState } from "react";
import { MonitorOff, Music, Pause, Play, SkipBack, SkipForward, Volume2 } from "lucide-react";
import type { AudioTrack } from "@/lib/contracts";
import { audioStore } from "@/lib/client/audio";
import { inkFor } from "@/lib/client/color";
import { useAudio } from "@/lib/client/hooks";
import { formatTrackTime, progressRatio } from "@/lib/format/duration";
import { cn } from "@/components/ui/cn";
import { DemoBadge } from "@/components/ui/demo-badge";
import { ErrorNote } from "@/components/ui/error-note";
import { Range } from "@/components/ui/range";
import { CardLabel } from "@/components/ui/section-title";
import { Skeleton } from "@/components/ui/skeleton";

const CARD = "flex min-h-0 flex-1 flex-col gap-3.5 rounded-card bg-surface p-5";

function Artwork({ colorHex, dimmed }: { colorHex: string | null; dimmed: boolean }) {
  const tinted = colorHex !== null && !dimmed;
  return (
    <div
      style={tinted ? { backgroundColor: colorHex } : undefined}
      className={cn(
        "flex min-h-14 flex-1 items-end rounded-control p-4",
        !tinted && "bg-surface-2 text-muted",
        tinted && (inkFor(colorHex) === "dark" ? "text-ink-dark" : "text-ink-light"),
      )}
    >
      <Music aria-hidden="true" size={36} strokeWidth={1.6} />
    </div>
  );
}

/** Progression du morceau. Entre deux etats recus, elle avance toute seule tant que la lecture continue. */
function TrackProgress({ track, playing, receivedAt }: { track: AudioTrack; playing: boolean; receivedAt: number | null }) {
  const [tick, setTick] = useState<{ since: number; elapsedSec: number } | null>(null);

  useEffect(() => {
    if (!playing || receivedAt === null) return;
    const timer = setInterval(() => {
      setTick({ since: receivedAt, elapsedSec: (performance.now() - receivedAt) / 1000 });
    }, 1000);
    return () => clearInterval(timer);
  }, [playing, receivedAt]);

  const elapsed = playing && tick !== null && tick.since === receivedAt ? tick.elapsedSec : 0;
  const position = track.durationSec === null ? track.positionSec + elapsed : Math.min(track.durationSec, track.positionSec + elapsed);
  const ratio = progressRatio(position, track.durationSec);

  return (
    <div>
      <div
        role="progressbar"
        aria-label="Progression du morceau"
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.round(ratio * 100)}
        aria-valuetext={formatTrackTime(position)}
        className="h-1.5 overflow-hidden rounded-full bg-track"
      >
        <div className="h-full rounded-full bg-primary" style={{ width: `${ratio * 100}%` }} />
      </div>
      <div className="mt-1.5 flex justify-between text-[13px] leading-4 text-muted tabular-nums">
        <span>{formatTrackTime(position)}</span>
        <span>{track.durationSec === null ? "" : formatTrackTime(track.durationSec)}</span>
      </div>
    </div>
  );
}

function joinNames(names: string[]): string {
  if (names.length <= 1) return names[0] ?? "";
  return `${names.slice(0, -1).join(", ")} et ${names[names.length - 1] ?? ""}`;
}

export function NowPlayingCard() {
  const { status, data, error, actionError, receivedAt } = useAudio();

  if (status === "loading") {
    return (
      <section aria-busy="true" className={CARD}>
        <CardLabel>En cours</CardLabel>
        <Skeleton className="min-h-14 flex-1" />
        <Skeleton className="h-12 w-3/4" />
        <Skeleton className="h-14" />
        <Skeleton className="h-11" />
      </section>
    );
  }

  if (data === null) {
    return (
      <section className={CARD}>
        <CardLabel>En cours</CardLabel>
        <Artwork colorHex={null} dimmed />
        <p className="text-xl font-bold">Le son ne répond pas</p>
        <ErrorNote message={error ?? "Une erreur est survenue."} onRetry={() => void audioStore.refresh()} className="flex-col items-start" />
      </section>
    );
  }

  const offline = !data.online;
  const { track } = data;
  const outputs = data.outputs.filter((output) => output.active).map((output) => output.name);
  const byline = track === null ? null : [track.artist, track.album].filter((part) => part !== null && part !== "").join(" · ");

  return (
    <section className={CARD}>
      <div className="flex h-6 items-center gap-2">
        <CardLabel>En cours</CardLabel>
        {data.source === "demo" ? <DemoBadge /> : null}
        {offline ? (
          <span className="ml-auto inline-flex h-6 items-center gap-1.5 rounded-full bg-surface-3 px-2.5 text-[13px] font-semibold">
            <MonitorOff aria-hidden="true" size={14} strokeWidth={2.25} />
            Mac éteint
          </span>
        ) : null}
      </div>

      <Artwork colorHex={track?.artworkColorHex ?? null} dimmed={offline} />

      <div className={cn("min-h-12", offline && "text-muted")}>
        <p className="truncate text-xl leading-7 font-bold">{track?.title ?? "Rien en lecture"}</p>
        <p className="truncate text-sm leading-5 text-muted">
          {track === null
            ? offline
              ? "Allume le Mac pour lancer la musique."
              : "Lance un morceau sur le Mac."
            : byline !== null && byline !== ""
              ? byline
              : outputs.length > 0
                ? `Sur ${joinNames(outputs)}`
                : "Écouté depuis le Mac"}
        </p>
      </div>

      {track !== null ? <TrackProgress track={track} playing={data.playing && !offline} receivedAt={receivedAt} /> : null}

      <div className={cn("flex items-center justify-center gap-7", offline && "opacity-40")}>
        <button
          type="button"
          aria-label="Morceau précédent"
          disabled={offline}
          onClick={() => audioStore.previous()}
          className="flex size-11 items-center justify-center rounded-full active:bg-surface-2"
        >
          <SkipBack aria-hidden="true" size={26} fill="currentColor" />
        </button>
        <button
          type="button"
          aria-label={data.playing ? "Mettre en pause" : "Lire"}
          disabled={offline}
          onClick={() => audioStore.togglePlay()}
          className="flex size-14 items-center justify-center rounded-full bg-primary text-primary-text transition-transform active:scale-95"
        >
          {data.playing ? (
            <Pause aria-hidden="true" size={24} fill="currentColor" strokeWidth={0} />
          ) : (
            <Play aria-hidden="true" size={24} fill="currentColor" strokeWidth={0} className="ml-0.5" />
          )}
        </button>
        <button
          type="button"
          aria-label="Morceau suivant"
          disabled={offline}
          onClick={() => audioStore.next()}
          className="flex size-11 items-center justify-center rounded-full active:bg-surface-2"
        >
          <SkipForward aria-hidden="true" size={26} fill="currentColor" />
        </button>
      </div>

      <div className="flex items-center gap-3">
        <Volume2 aria-hidden="true" size={20} className={cn("shrink-0 text-muted", offline && "opacity-40")} />
        <Range
          label="Volume général"
          value={data.masterVolume}
          valueText={`${Math.round(data.masterVolume)} sur 100`}
          disabled={offline}
          onChange={(volume) => audioStore.setVolume(volume)}
          onCommit={() => audioStore.commitVolume()}
        />
        <span className={cn("w-7 shrink-0 text-right text-[15px] font-semibold tabular-nums", offline && "opacity-40")}>
          {Math.round(data.masterVolume)}
        </span>
      </div>

      {actionError !== null ? (
        <p role="status" className="-mt-2 text-center text-[13px] text-danger">
          {actionError}
        </p>
      ) : null}
    </section>
  );
}

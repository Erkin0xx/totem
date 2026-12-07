"use client";

import type { CSSProperties } from "react";
import { cn } from "./cn";

type Props = {
  label: string;
  value: number;
  min?: number;
  max?: number;
  step?: number;
  disabled?: boolean;
  valueText?: string;
  /** Appele a chaque mouvement. */
  onChange: (value: number) => void;
  /** Appele quand le doigt se leve ou que le clavier lache la touche. */
  onCommit?: () => void;
  className?: string;
};

export function Range({ label, value, min = 0, max = 100, step = 1, disabled, valueText, onChange, onCommit, className }: Props) {
  const ratio = max > min ? Math.min(1, Math.max(0, (value - min) / (max - min))) : 0;
  return (
    <input
      type="range"
      aria-label={label}
      aria-valuetext={valueText}
      min={min}
      max={max}
      step={step}
      value={value}
      disabled={disabled}
      onChange={(event) => onChange(Number(event.target.value))}
      onPointerUp={onCommit}
      onPointerCancel={onCommit}
      onKeyUp={onCommit}
      onBlur={onCommit}
      style={{ "--ratio": ratio } as CSSProperties}
      className={cn("totem-range", className)}
    />
  );
}

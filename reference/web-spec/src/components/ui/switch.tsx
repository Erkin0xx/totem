"use client";

import { cn } from "./cn";

type Props = {
  label: string;
  checked: boolean;
  disabled?: boolean;
  onChange: (checked: boolean) => void;
};

/** Interrupteur. La zone tactile fait 44 px de haut meme si le dessin est plus fin. */
export function Switch({ label, checked, disabled, onChange }: Props) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className="flex h-11 w-[60px] shrink-0 items-center justify-end rounded-full disabled:opacity-40"
    >
      <span className={cn("flex h-8 w-[54px] items-center rounded-full p-0.5 transition-colors", checked ? "bg-positive" : "bg-track")}>
        <span className={cn("size-7 rounded-full bg-knob shadow-knob transition-transform", checked && "translate-x-[22px]")} />
      </span>
    </button>
  );
}

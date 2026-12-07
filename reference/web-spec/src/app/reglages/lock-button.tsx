"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { Lock } from "lucide-react";
import { OkSchema } from "@/lib/contracts";
import { apiSend, errorMessage } from "@/lib/client/api";

export function LockButton() {
  const router = useRouter();
  const [pending, setPending] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);

  async function lock() {
    setPending(true);
    setFailure(null);
    try {
      await apiSend("POST", "/api/auth/logout", OkSchema);
      router.replace("/login");
    } catch (cause) {
      setFailure(errorMessage(cause));
      setPending(false);
    }
  }

  return (
    <div className="flex flex-col gap-2">
      <button
        type="button"
        disabled={pending}
        onClick={() => void lock()}
        className="flex h-14 items-center justify-center gap-2 rounded-control bg-surface text-[16px] font-semibold active:bg-surface-2 disabled:opacity-40"
      >
        <Lock aria-hidden="true" size={18} strokeWidth={2.25} />
        Verrouiller
      </button>
      {failure !== null ? (
        <p role="alert" className="text-center text-[15px] text-danger">
          {failure}
        </p>
      ) : null}
    </div>
  );
}

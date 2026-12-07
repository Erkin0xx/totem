import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "lucide-react";
import { ThemeColorSync } from "@/components/theme/theme-color-sync";
import { HueFeedback } from "./hue-feedback";
import { HuePanel } from "./hue-panel";
import { LockButton } from "./lock-button";
import { ServicesList } from "./services-list";
import { ThemePicker } from "./theme-picker";

export const metadata: Metadata = { title: "Totem, réglages" };

const CARD = "rounded-card bg-surface p-5";

export default function SettingsPage() {
  return (
    <div className="flex min-h-dvh justify-center">
      <ThemeColorSync />
      <main className="flex w-full max-w-[1180px] flex-col gap-5 pt-[max(1.75rem,env(safe-area-inset-top))] pr-[max(1.75rem,env(safe-area-inset-right))] pb-[max(1.75rem,env(safe-area-inset-bottom))] pl-[max(1.75rem,env(safe-area-inset-left))]">
        <header className="flex items-center gap-4">
          <Link
            href="/"
            className="flex h-11 items-center gap-1 rounded-full bg-surface pr-4 pl-2.5 text-[15px] font-semibold active:bg-surface-2"
          >
            <ChevronLeft aria-hidden="true" size={20} strokeWidth={2.5} />
            Accueil
          </Link>
          <h1 className="text-[28px] leading-none font-bold tracking-tight">Réglages</h1>
        </header>

        <div className="grid grid-cols-[minmax(0,1fr)_380px] items-start gap-5">
          <section aria-labelledby="titre-apparence" className={CARD}>
            <h2 id="titre-apparence" className="text-xl font-bold tracking-tight">
              Apparence
            </h2>
            <p className="mt-1 mb-4 text-[15px] text-muted">Le style choisi est gardé sur cet appareil.</p>
            <ThemePicker />
          </section>

          <div className="flex flex-col gap-5">
            <section aria-labelledby="titre-hue" className={CARD}>
              <h2 id="titre-hue" className="text-xl font-bold tracking-tight">
                Philips Hue
              </h2>
              <Suspense fallback={null}>
                <HueFeedback />
              </Suspense>
              <HuePanel />
            </section>

            <section aria-labelledby="titre-services" className={CARD}>
              <h2 id="titre-services" className="text-xl font-bold tracking-tight">
                Services
              </h2>
              <ServicesList />
            </section>

            <LockButton />
          </div>
        </div>
      </main>
    </div>
  );
}

import { Clock } from "@/components/home/clock";
import { HeaderPills } from "@/components/home/header-pills";
import { LightsSection } from "@/components/home/lights-section";
import { NowPlayingCard } from "@/components/home/now-playing-card";
import { ScenesSection } from "@/components/home/scenes-section";
import { SelectedLightCard } from "@/components/home/selected-light-card";
import { SettingsLink } from "@/components/home/settings-link";
import { UpNextSection } from "@/components/home/up-next-section";
import { ThemeColorSync } from "@/components/theme/theme-color-sync";

/**
 * Accueil. La page est une coquille statique : chaque bloc est un composant client
 * qui charge ses donnees par /api et gere ses propres etats (chargement, erreur, vide).
 */
export default function HomePage() {
  return (
    <div className="flex min-h-dvh items-center justify-center">
      <ThemeColorSync />
      <main className="grid h-dvh max-h-[860px] min-h-[680px] w-full max-w-[1180px] grid-cols-[minmax(0,1fr)_340px] gap-5 pt-[max(1.75rem,env(safe-area-inset-top))] pr-[max(1.75rem,env(safe-area-inset-right))] pb-[max(1.75rem,env(safe-area-inset-bottom))] pl-[max(1.75rem,env(safe-area-inset-left))]">
        <div className="flex min-h-0 min-w-0 flex-col gap-[18px]">
          <header className="flex items-end justify-between gap-4">
            <Clock />
            <div className="flex min-w-0 items-end gap-2.5">
              <HeaderPills />
              <SettingsLink />
            </div>
          </header>
          <LightsSection />
          <ScenesSection />
          <UpNextSection />
        </div>
        <div className="flex min-h-0 flex-col gap-4">
          <NowPlayingCard />
          <SelectedLightCard />
        </div>
      </main>
    </div>
  );
}

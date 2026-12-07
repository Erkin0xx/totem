"use client";

import { CalendarDays, ChefHat, MessageCircle } from "lucide-react";
import type { CalendarEvent, Message, Recipe } from "@/lib/contracts";
import { useCalendar, useMessages, useNow, useRecipes } from "@/lib/client/hooks";
import { CALENDAR_DAYS, calendarResource, messagesResource, recipesResource } from "@/lib/client/stores";
import { formatEventWhen, isUpcoming, isWithinWindow } from "@/lib/format/date";
import { DemoBadge } from "@/components/ui/demo-badge";
import { ErrorNote } from "@/components/ui/error-note";
import { SectionTitle } from "@/components/ui/section-title";
import { Skeleton } from "@/components/ui/skeleton";

const MAX_EVENTS = 3;
const MAX_MESSAGES = 2;

function refreshAll() {
  void calendarResource.refresh();
  void recipesResource.refresh();
  void messagesResource.refresh();
}

function latestRecipe(recipes: readonly Recipe[]): Recipe | null {
  return recipes.reduce<Recipe | null>(
    (latest, recipe) => (latest === null || recipe.createdAt > latest.createdAt ? recipe : latest),
    null,
  );
}

function EventRow({ event, now }: { event: CalendarEvent; now: Date }) {
  return (
    <li className="flex min-h-11 items-center gap-3">
      <span className="w-[116px] shrink-0 text-[15px] text-muted tabular-nums">{formatEventWhen(event, now)}</span>
      <span className="min-w-0 flex-1">
        <span className="block truncate text-[16px] leading-5 font-semibold">{event.title}</span>
        {event.location !== null && event.location !== "" ? (
          <span className="block truncate text-[13px] leading-4 text-muted">{event.location}</span>
        ) : null}
      </span>
    </li>
  );
}

function RecipeBlock({ recipe }: { recipe: Recipe }) {
  const steps = recipe.steps.length;
  return (
    <div className="flex items-start gap-3">
      <ChefHat aria-hidden="true" size={20} className="mt-0.5 shrink-0 text-muted" />
      <div className="min-w-0">
        <p className="text-[13px] leading-4 text-muted">Dernière recette</p>
        <p className="truncate text-[16px] leading-6 font-semibold">{recipe.title}</p>
        <p className="text-[13px] leading-4 text-muted">
          {recipe.servings === 1 ? "1 personne" : `${recipe.servings} personnes`} · {steps === 1 ? "1 étape" : `${steps} étapes`}
        </p>
      </div>
    </div>
  );
}

function MessageBlock({ message }: { message: Message }) {
  return (
    <li className="flex items-start gap-3">
      <MessageCircle aria-hidden="true" size={20} className="mt-0.5 shrink-0 text-muted" />
      <p className="line-clamp-2 min-w-0 text-[15px] leading-5">
        {message.author !== null && message.author !== "" ? <span className="text-muted">{message.author} : </span> : null}
        {message.text}
      </p>
    </li>
  );
}

function Agenda({ now }: { now: Date | null }) {
  const calendar = useCalendar();

  if (calendar.status === "loading" || now === null) {
    return (
      <div aria-busy="true" className="flex flex-col gap-3 py-1.5">
        <Skeleton className="h-8 w-4/5" />
        <Skeleton className="h-8 w-3/5" />
      </div>
    );
  }
  if (calendar.data === null) {
    return <ErrorNote message="L'agenda est indisponible." onRetry={refreshAll} />;
  }

  const upcoming = calendar.data.events.filter((event) => isUpcoming(event, now)).slice(0, MAX_EVENTS);
  if (upcoming.length === 0) {
    return (
      <p className="flex min-h-11 items-center gap-3 text-[15px] text-muted">
        <CalendarDays aria-hidden="true" size={20} className="shrink-0" />
        {calendar.data.configured || calendar.data.source === "demo"
          ? `Rien de prévu dans les ${CALENDAR_DAYS} prochains jours.`
          : "L'agenda n'est pas encore relié."}
      </p>
    );
  }
  return (
    <ul className="flex flex-col">
      {upcoming.map((event) => (
        <EventRow key={event.id} event={event} now={now} />
      ))}
    </ul>
  );
}

function Notes({ now, quiet }: { now: Date | null; quiet: boolean }) {
  const recipes = useRecipes();
  const messages = useMessages();

  const recipe = recipes.data === null ? null : latestRecipe(recipes.data);
  const visible =
    messages.data === null || now === null
      ? []
      : messages.data.filter((message) => isWithinWindow(message.showFrom, message.expiresAt, now)).slice(0, MAX_MESSAGES);
  const failed = !quiet && (recipes.status === "error" || messages.status === "error");

  if (recipe === null && visible.length === 0 && !failed) return null;
  return (
    <div className="flex w-[244px] shrink-0 flex-col gap-3 border-l border-border pl-5">
      {recipe !== null ? <RecipeBlock recipe={recipe} /> : null}
      {visible.length > 0 ? (
        <ul className="flex flex-col gap-2.5">
          {visible.map((message) => (
            <MessageBlock key={message.id} message={message} />
          ))}
        </ul>
      ) : null}
      {failed ? <p className="text-[13px] text-muted">Recettes ou messages indisponibles pour l&apos;instant.</p> : null}
    </div>
  );
}

/** Ce qui arrive : prochains evenements, derniere recette recue, messages laisses a la maison. */
export function UpNextSection() {
  const calendar = useCalendar();
  const now = useNow();
  const today = now === null ? null : new Date(now);

  return (
    <section className="mt-auto flex min-h-0 flex-col gap-2.5">
      <SectionTitle title="À suivre">{calendar.data?.source === "demo" ? <DemoBadge /> : null}</SectionTitle>
      <div className="flex min-h-[76px] items-center gap-5 overflow-hidden rounded-card bg-surface px-5 py-4">
        <div className="min-w-0 flex-1">
          <Agenda now={today} />
        </div>
        <Notes now={today} quiet={calendar.status === "error"} />
      </div>
    </section>
  );
}

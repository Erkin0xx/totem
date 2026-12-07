import { useSyncExternalStore } from "react";
import type { ThemeId } from "@/lib/theme/themes";
import { AUDIO_LOADING_STATE, audioStore, type AudioViewState } from "./audio";
import { minuteClock } from "./clock";
import { lightsStore, scenesResource, type LightsState } from "./lights";
import { LOADING_STATE, type Resource, type ResourceState } from "./resource";
import { lightSelection } from "./selection";
import { calendarResource, hueStatusResource, messagesResource, recipesResource, weatherResource } from "./stores";
import { themeStore } from "./theme";

const LIGHTS_LOADING: LightsState = Object.freeze({ ...LOADING_STATE, actionError: null });

function getLoading(): ResourceState<never> {
  return LOADING_STATE;
}

function useResource<T>(resource: Resource<T>): ResourceState<T> {
  return useSyncExternalStore(resource.subscribe, resource.getState, getLoading);
}

export function useLights(): LightsState {
  return useSyncExternalStore(lightsStore.subscribe, lightsStore.getState, () => LIGHTS_LOADING);
}

export function useAudio(): AudioViewState {
  return useSyncExternalStore(audioStore.subscribe, audioStore.getState, () => AUDIO_LOADING_STATE);
}

export const useScenes = () => useResource(scenesResource);
export const useWeather = () => useResource(weatherResource);
export const useCalendar = () => useResource(calendarResource);
export const useRecipes = () => useResource(recipesResource);
export const useMessages = () => useResource(messagesResource);
export const useHueStatus = () => useResource(hueStatusResource);

/** Debut de la minute en cours (ms), ou null pendant le rendu serveur et l'hydratation. */
export function useNow(): number | null {
  return useSyncExternalStore(minuteClock.subscribe, minuteClock.getSnapshot, minuteClock.getServerSnapshot);
}

export function useSelectedLightId(): string | null {
  return useSyncExternalStore(lightSelection.subscribe, lightSelection.getSnapshot, lightSelection.getServerSnapshot);
}

/** Theme affiche, ou null tant que le navigateur n'a pas pris la main. */
export function useTheme(): ThemeId | null {
  return useSyncExternalStore(themeStore.subscribe, themeStore.getSnapshot, themeStore.getServerSnapshot);
}

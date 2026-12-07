import { z } from "zod";
import {
  CalendarResponseSchema,
  HueStatusSchema,
  MessageSchema,
  RecipeSchema,
  WeatherResponseSchema,
} from "@/lib/contracts";
import { apiGet } from "./api";
import { createResource } from "./resource";

const MINUTE = 60_000;

export const CALENDAR_DAYS = 7;

export const weatherResource = createResource((signal) => apiGet("/api/weather", WeatherResponseSchema, signal), {
  intervalMs: 10 * MINUTE,
});

export const calendarResource = createResource(
  (signal) => apiGet(`/api/calendar?days=${CALENDAR_DAYS}`, CalendarResponseSchema, signal),
  { intervalMs: 5 * MINUTE },
);

export const recipesResource = createResource((signal) => apiGet("/api/recipes", z.array(RecipeSchema), signal), {
  intervalMs: MINUTE,
});

export const messagesResource = createResource((signal) => apiGet("/api/messages", z.array(MessageSchema), signal), {
  intervalMs: MINUTE,
});

export const hueStatusResource = createResource((signal) => apiGet("/api/hue/status", HueStatusSchema, signal), {
  intervalMs: MINUTE,
});

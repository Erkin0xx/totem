import "server-only";

function read(name: string): string | undefined {
  const value = process.env[name]?.trim();
  return value ? value : undefined;
}

function readNumber(name: string, fallback: number): number {
  const raw = read(name);
  if (!raw) return fallback;
  const parsed = Number(raw);
  return Number.isFinite(parsed) ? parsed : fallback;
}

export const env = {
  isProduction: process.env.NODE_ENV === "production",
  passcode: read("TOTEM_PASSCODE"),
  sessionSecret: read("TOTEM_SESSION_SECRET"),
  forceDemo: read("TOTEM_DEMO") === "1",
  hue: {
    clientId: read("HUE_CLIENT_ID"),
    clientSecret: read("HUE_CLIENT_SECRET"),
    redirectUri: read("HUE_REDIRECT_URI"),
  },
  calendarIcsUrl: read("CALENDAR_ICS_URL"),
  weather: {
    latitude: readNumber("WEATHER_LATITUDE", 43.6045),
    longitude: readNumber("WEATHER_LONGITUDE", 1.444),
    locationName: read("WEATHER_LOCATION_NAME") ?? "Toulouse",
  },
  supabase: {
    url: read("NEXT_PUBLIC_SUPABASE_URL"),
    publishableKey: read("NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY"),
    secretKey: read("SUPABASE_SECRET_KEY"),
  },
};

export const features = {
  hueConfigured: Boolean(env.hue.clientId && env.hue.clientSecret && env.hue.redirectUri),
  calendarConfigured: Boolean(env.calendarIcsUrl),
  supabaseConfigured: Boolean(env.supabase.url && env.supabase.secretKey),
};

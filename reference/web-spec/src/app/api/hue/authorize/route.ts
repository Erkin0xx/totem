import { NextResponse, type NextRequest } from "next/server";
import { HUE_STATE_COOKIE, HUE_STATE_MAX_AGE_SEC, createOAuthState } from "@/lib/hue/oauth-state";
import { hueAuthorizeUrl, hueReturnUrl, isHueConfigured } from "@/lib/hue/service";
import { log } from "@/lib/log";

export async function GET(request: NextRequest) {
  if (!isHueConfigured()) {
    log.warn("api.hue autorisation demandee sans configuration");
    return NextResponse.redirect(hueReturnUrl("erreur", request.url), 302);
  }

  const state = createOAuthState();
  const response = NextResponse.redirect(hueAuthorizeUrl(state), 302);
  response.headers.set("Cache-Control", "no-store");
  response.cookies.set(HUE_STATE_COOKIE, state, {
    httpOnly: true,
    sameSite: "lax",
    secure: request.nextUrl.protocol === "https:",
    path: "/api/hue",
    maxAge: HUE_STATE_MAX_AGE_SEC,
  });
  return response;
}

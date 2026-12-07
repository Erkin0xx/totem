import { NextResponse, type NextRequest } from "next/server";
import { HUE_STATE_COOKIE, oauthStateMatches } from "@/lib/hue/oauth-state";
import { completeHueAuthorization, hueReturnUrl, isHueConfigured } from "@/lib/hue/service";
import { log } from "@/lib/log";

function finish(request: NextRequest, result: "ok" | "erreur"): NextResponse {
  const response = NextResponse.redirect(hueReturnUrl(result, request.url), 302);
  response.headers.set("Cache-Control", "no-store");
  response.cookies.set(HUE_STATE_COOKIE, "", { httpOnly: true, path: "/api/hue", maxAge: 0 });
  return response;
}

export async function GET(request: NextRequest) {
  const params = request.nextUrl.searchParams;
  const code = params.get("code");
  const expectedState = request.cookies.get(HUE_STATE_COOKIE)?.value;

  if (!isHueConfigured()) return finish(request, "erreur");
  if (!oauthStateMatches(expectedState, params.get("state"))) {
    log.warn("api.hue retour OAuth refuse, etat invalide");
    return finish(request, "erreur");
  }
  if (!code) {
    log.warn(
      "api.hue retour OAuth sans code",
      (params.get("error") ?? "motif inconnu").slice(0, 80),
    );
    return finish(request, "erreur");
  }

  try {
    await completeHueAuthorization(code);
  } catch (error) {
    log.error("api.hue liaison du compte", error);
    return finish(request, "erreur");
  }
  return finish(request, "ok");
}

import { NextResponse, type NextRequest } from "next/server";
import { SESSION_COOKIE, authConfig, verifySessionToken } from "@/lib/auth/session";

const PUBLIC_PATHS = new Set(["/login", "/api/auth/login", "/api/health"]);

export async function proxy(request: NextRequest) {
  const { pathname } = request.nextUrl;
  if (PUBLIC_PATHS.has(pathname)) return NextResponse.next();

  const config = authConfig();
  if (config.mode === "open") return NextResponse.next();

  const isApi = pathname.startsWith("/api/");
  if (config.mode === "misconfigured") {
    const message = "Configuration manquante : TOTEM_PASSCODE et TOTEM_SESSION_SECRET";
    return isApi
      ? NextResponse.json({ error: { code: "misconfigured", message } }, { status: 503 })
      : new NextResponse(message, { status: 503 });
  }

  const token = request.cookies.get(SESSION_COOKIE)?.value;
  if (await verifySessionToken(token, config.secret)) return NextResponse.next();

  if (isApi) {
    return NextResponse.json(
      { error: { code: "unauthorized", message: "Session requise" } },
      { status: 401 },
    );
  }
  const url = request.nextUrl.clone();
  url.pathname = "/login";
  url.search = pathname === "/" ? "" : `?next=${encodeURIComponent(pathname)}`;
  return NextResponse.redirect(url);
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|icons/|manifest.webmanifest).*)"],
};

import type { Metadata, Viewport } from "next";
import { DEFAULT_THEME, THEME_BOOT_SCRIPT } from "@/lib/theme/themes";
import "./globals.css";

export const metadata: Metadata = {
  title: "Totem",
  description: "Le tableau de bord de la maison.",
  robots: { index: false, follow: false },
  appleWebApp: { capable: true, title: "Totem", statusBarStyle: "black-translucent" },
  icons: { apple: "/icons/apple-touch-icon.png" },
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
  themeColor: "#000000",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="fr" data-theme={DEFAULT_THEME} className="h-full antialiased" suppressHydrationWarning>
      <head>
        {/* Chaine constante, sans donnee utilisateur : seule exception a l'interdiction de dangerouslySetInnerHTML. */}
        <script dangerouslySetInnerHTML={{ __html: THEME_BOOT_SCRIPT }} />
      </head>
      <body className="min-h-full">{children}</body>
    </html>
  );
}

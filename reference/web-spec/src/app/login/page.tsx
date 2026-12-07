import type { Metadata } from "next";
import { LoginForm } from "./login-form";

export const metadata: Metadata = { title: "Totem, code d'acces" };

export default function LoginPage() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center gap-8 p-6">
      <div className="text-center">
        <h1 className="text-4xl font-bold tracking-tight">Totem</h1>
        <p className="mt-2 text-muted">Entre le code de la maison.</p>
      </div>
      <LoginForm />
    </main>
  );
}

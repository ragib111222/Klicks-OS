"use client";

import Image from "next/image";
import { useState } from "react";
import { createClient } from "@/lib/supabase/client";

export default function LoginPage() {
  const [email, setEmail] = useState("");
  const [state, setState] = useState<"idle" | "sending" | "sent" | "error">("idle");
  const [message, setMessage] = useState("");

  async function sendLink(e: React.FormEvent) {
    e.preventDefault();
    setState("sending");
    const supabase = createClient();
    const { error } = await supabase.auth.signInWithOtp({
      email,
      options: {
        emailRedirectTo: `${window.location.origin}/auth/callback`,
        shouldCreateUser: false,
      },
    });
    if (error) {
      setState("error");
      setMessage("We couldn't send a link to that email. Ask your Klicks admin to invite you.");
    } else {
      setState("sent");
    }
  }

  return (
    <main className="min-h-screen bg-klicks-black flex items-center justify-center p-6">
      <div className="w-full max-w-md bg-klicks-white rounded-[32px] p-10 flex flex-col gap-6">
        <Image src="/brand/wordmark-black.svg" alt="Klicks" width={140} height={37} priority />
        <div>
          <h1 className="font-display font-extrabold text-3xl tracking-tight">Sign in to Klicks OS</h1>
          <p className="mt-2 text-sm text-klicks-muted">
            Enter your email and we&apos;ll send you a sign-in link. No password needed.
          </p>
        </div>

        {state === "sent" ? (
          <p role="status" className="rounded-2xl bg-klicks-black text-klicks-white p-4 text-sm">
            Check your inbox. The link signs you in on this device.
          </p>
        ) : (
          <form onSubmit={sendLink} className="flex flex-col gap-3">
            <label htmlFor="email" className="text-sm font-semibold">
              Work email
            </label>
            <input
              id="email"
              type="email"
              required
              autoComplete="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              className="rounded-2xl border border-klicks-line bg-white px-4 py-3 text-base outline-none focus:border-klicks-orange"
              placeholder="name@klicksmedia.com"
            />
            <button
              type="submit"
              disabled={state === "sending"}
              className="rounded-full bg-klicks-orange text-klicks-black font-semibold py-3 disabled:opacity-60"
            >
              {state === "sending" ? "Sending…" : "Send sign-in link"}
            </button>
            {state === "error" && (
              <p role="alert" className="text-sm text-status-bad-text">
                {message}
              </p>
            )}
          </form>
        )}
      </div>
    </main>
  );
}

import Image from "next/image";
import { createClient } from "@/lib/supabase/server";

export default async function Home() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const { data: profile } = await supabase
    .from("profiles")
    .select("full_name, role:roles(name, kind)")
    .eq("id", user!.id)
    .single();

  const role = profile?.role as unknown as { name: string; kind: string } | null;

  return (
    <div className="min-h-screen flex flex-wrap bg-klicks-black">
      <nav aria-label="Main" className="w-[88px] flex flex-col items-center gap-3 py-6">
        <Image src="/brand/logomark-orange.svg" alt="Klicks" width={40} height={30} />
      </nav>
      <main className="flex-1 min-w-0 bg-klicks-white rounded-l-[32px] p-8 flex flex-col gap-6">
        <header className="flex flex-wrap items-center justify-between gap-4">
          <div>
            <p className="text-xs font-semibold uppercase tracking-widest text-klicks-orange-dark">
              {role?.name ?? "No role yet"}
            </p>
            <h1 className="font-display font-extrabold text-4xl tracking-tight mt-1">
              Hi {profile?.full_name ?? user!.email}
            </h1>
          </div>
          <form action="/auth/signout" method="post">
            <button className="rounded-full bg-klicks-black text-klicks-white px-5 py-3 text-sm font-semibold">
              Sign out
            </button>
          </form>
        </header>
        <p className="text-klicks-muted max-w-xl">
          Klicks OS foundation is live. Your role controls what you can see. Modules arrive here one
          phase at a time, starting with Clients and Deliverables.
        </p>
      </main>
    </div>
  );
}

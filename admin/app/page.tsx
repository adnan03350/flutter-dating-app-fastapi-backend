"use client";
import { useEffect, useState } from "react";
import { api, ApiError, tokenStore } from "@/lib/api";
import { Btn } from "@/components/ui";
import { AuditPanel, MediaPanel, OverviewPanel, PlansPanel, ReportsPanel, UsersPanel, VerificationsPanel } from "@/components/panels";

const TABS = [
  ["overview", "Overview", OverviewPanel],
  ["users", "Users", UsersPanel],
  ["reports", "Reports", ReportsPanel],
  ["verify", "Verification", VerificationsPanel],
  ["media", "Media", MediaPanel],
  ["plans", "Plans & flags", PlansPanel],
  ["audit", "Audit log", AuditPanel],
] as const;

function Login({ onDone }: { onDone: () => void }) {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setErr(null);
    try {
      const r = await api<{ token: string }>("/auth/login", { method: "POST", json: { email, password } });
      tokenStore.set(r.token);
      await api("/admin/overview"); // staff-only endpoint: rejects regular users
      onDone();
    } catch (e) {
      tokenStore.clear();
      setErr(
        e instanceof ApiError && e.status === 403 ? "This account is not staff." : e instanceof ApiError ? e.message : "Cannot reach the API."
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="flex min-h-screen items-center justify-center bg-[radial-gradient(ellipse_at_top,#3A1648,#0B0911_60%)] p-6">
      <form onSubmit={submit} className="w-full max-w-sm space-y-4 rounded-3xl border border-white/10 bg-[#191420]/90 p-8">
        <h1 className="bg-gradient-to-r from-[#FF4778] to-[#A66BFF] bg-clip-text text-4xl font-black text-transparent">VEO Admin</h1>
        <label className="block text-sm text-white/60">
          Email
          <input
            type="email"
            required
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            className="mt-1 w-full rounded-xl bg-white/5 px-4 py-3 text-white outline-none ring-1 ring-white/10 focus:ring-[#FF4778]"
          />
        </label>
        <label className="block text-sm text-white/60">
          Password
          <input
            type="password"
            required
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className="mt-1 w-full rounded-xl bg-white/5 px-4 py-3 text-white outline-none ring-1 ring-white/10 focus:ring-[#FF4778]"
          />
        </label>
        {err && (
          <p role="alert" className="text-sm text-[#FF4778]">
            {err}
          </p>
        )}
        <button disabled={busy} className="w-full rounded-xl bg-gradient-to-r from-[#FF4778] to-[#A66BFF] py-3 font-bold disabled:opacity-50">
          {busy ? "Signing in…" : "Sign in"}
        </button>
      </form>
    </main>
  );
}

export default function Home() {
  const [authed, setAuthed] = useState<boolean | null>(null);
  const [tab, setTab] = useState<(typeof TABS)[number][0]>("overview");
  useEffect(() => {
    setAuthed(!!tokenStore.get());
  }, []);
  if (authed === null) return null;
  if (!authed) return <Login onDone={() => setAuthed(true)} />;
  const Panel = TABS.find((t) => t[0] === tab)![2];
  return (
    <div className="min-h-screen md:flex">
      <aside className="border-white/10 bg-[#191420] p-4 md:w-60 md:border-r">
        <div className="mb-6 bg-gradient-to-r from-[#FF4778] to-[#A66BFF] bg-clip-text px-2 text-2xl font-black text-transparent">VEO</div>
        <nav className="flex gap-1 overflow-x-auto md:flex-col">
          {TABS.map(([id, label]) => (
            <button
              key={id}
              onClick={() => setTab(id)}
              className={`whitespace-nowrap rounded-xl px-4 py-2.5 text-left text-sm font-medium transition ${
                tab === id ? "bg-[#FF4778]/15 text-[#FF4778]" : "text-white/70 hover:bg-white/5"
              }`}
            >
              {label}
            </button>
          ))}
        </nav>
        <div className="mt-6 hidden md:block">
          <Btn
            onClick={() => {
              tokenStore.clear();
              setAuthed(false);
            }}
          >
            Sign out
          </Btn>
        </div>
      </aside>
      <main className="flex-1 p-5 md:p-8">
        <Panel key={tab} />
      </main>
    </div>
  );
}

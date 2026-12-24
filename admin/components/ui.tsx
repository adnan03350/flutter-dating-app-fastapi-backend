"use client";
import { useCallback, useEffect, useState, type ReactNode } from "react";
import { ApiError } from "@/lib/api";

export function useLoad<T>(fn: () => Promise<T>, deps: unknown[] = []) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const run = useCallback(async () => {
    setLoading(true);
    try {
      setData(await fn());
      setError(null);
    } catch (e) {
      setError(e instanceof ApiError ? `${e.status}: ${e.message}` : String(e));
    } finally {
      setLoading(false);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  useEffect(() => {
    void run();
  }, [run]);
  return { data, error, loading, reload: run };
}

export function Card({ title, children, right }: { title?: string; children: ReactNode; right?: ReactNode }) {
  return (
    <section className="rounded-2xl border border-white/10 bg-[#191420] p-5">
      {(title || right) && (
        <div className="mb-4 flex items-center justify-between">
          <h2 className="text-sm font-semibold uppercase tracking-wider text-[#F3D7BD]">{title}</h2>
          {right}
        </div>
      )}
      {children}
    </section>
  );
}

export function Stat({ label, value, tone }: { label: string; value: ReactNode; tone?: "warn" }) {
  return (
    <div className="rounded-2xl border border-white/10 bg-[#191420] p-5">
      <div className="text-xs uppercase tracking-wider text-white/50">{label}</div>
      <div className={`mt-2 text-3xl font-extrabold ${tone === "warn" ? "text-[#FF4778]" : "text-white"}`}>{value}</div>
    </div>
  );
}

export function Btn({ children, onClick, variant = "ghost", disabled }: { children: ReactNode; onClick?: () => void; variant?: "primary" | "ghost" | "danger"; disabled?: boolean }) {
  const styles = {
    primary: "bg-gradient-to-r from-[#FF4778] to-[#A66BFF] text-white",
    ghost: "border border-white/15 text-white/80 hover:bg-white/5",
    danger: "border border-[#FF4778]/50 text-[#FF4778] hover:bg-[#FF4778]/10",
  }[variant];
  return (
    <button disabled={disabled} onClick={onClick} className={`rounded-xl px-3.5 py-2 text-sm font-semibold transition disabled:opacity-40 ${styles}`}>
      {children}
    </button>
  );
}

export function State({ loading, error, empty, children }: { loading: boolean; error: string | null; empty?: boolean; children: ReactNode }) {
  if (loading) return <p className="text-white/50">Loading…</p>;
  if (error) return <p role="alert" className="text-[#FF4778]">{error}</p>;
  if (empty) return <p className="text-white/50">Nothing here.</p>;
  return <>{children}</>;
}

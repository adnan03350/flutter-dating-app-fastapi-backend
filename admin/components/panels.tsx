"use client";
import { useState } from "react";
import { api, mediaUrl } from "@/lib/api";
import { Btn, Card, Stat, State, useLoad } from "./ui";

type Overview = {
  users: number;
  suspended: number;
  by_tier: Record<string, number>;
  open_reports: number;
  pending_verifications: number;
  pending_media: number;
  verified_purchases: number;
  messages_total: number;
};

export function OverviewPanel() {
  const { data, error, loading } = useLoad(() => api<Overview>("/admin/overview"));
  return (
    <State loading={loading} error={error}>
      {data && (
        <div className="space-y-6">
          <div className="grid grid-cols-2 gap-4 md:grid-cols-4">
            <Stat label="Users" value={data.users} />
            <Stat label="Suspended" value={data.suspended} />
            <Stat label="Open reports" value={data.open_reports} tone={data.open_reports ? "warn" : undefined} />
            <Stat label="Pending selfies" value={data.pending_verifications} tone={data.pending_verifications ? "warn" : undefined} />
            <Stat label="Pending media" value={data.pending_media} tone={data.pending_media ? "warn" : undefined} />
            <Stat label="Verified purchases" value={data.verified_purchases} />
            <Stat label="Messages" value={data.messages_total} />
          </div>
          <Card title="Users by plan">
            <div className="flex flex-wrap gap-3">
              {Object.entries(data.by_tier).map(([t, n]) => (
                <span key={t} className="rounded-full bg-white/5 px-4 py-2 text-sm">
                  <b className="capitalize">{t}</b> · {n}
                </span>
              ))}
            </div>
            <p className="mt-4 text-xs text-white/40">
              Revenue is reported by App Store Connect / Google Play Console. This panel only counts purchase records VEO has verified server-side.
            </p>
          </Card>
        </div>
      )}
    </State>
  );
}

type U = { id: number; email: string; status: string; tier: string; role: string; display_name: string | null };

export function UsersPanel() {
  const [q, setQ] = useState("");
  const [applied, setApplied] = useState("");
  const { data, error, loading, reload } = useLoad(() => api<U[]>(`/admin/users?q=${encodeURIComponent(applied)}`), [applied]);
  const act = async (path: string, json?: unknown) => {
    await api(path, { method: "POST", json });
    await reload();
  };
  return (
    <Card
      title="Users"
      right={
        <form
          onSubmit={(e) => {
            e.preventDefault();
            setApplied(q);
          }}
          className="flex gap-2"
        >
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Search email or name"
            className="rounded-xl bg-white/5 px-3 py-2 text-sm outline-none ring-1 ring-white/10 focus:ring-[#FF4778]"
          />
          <Btn onClick={() => setApplied(q)}>Search</Btn>
        </form>
      }
    >
      <State loading={loading} error={error} empty={data?.length === 0}>
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead className="text-xs uppercase text-white/40">
              <tr>
                <th className="py-2">ID</th>
                <th>Name</th>
                <th>Email</th>
                <th>Plan</th>
                <th>Status</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {data?.map((u) => (
                <tr key={u.id} className="border-t border-white/5">
                  <td className="py-3 text-white/50">{u.id}</td>
                  <td>{u.display_name}</td>
                  <td className="text-white/70">{u.email}</td>
                  <td className="capitalize">{u.tier}</td>
                  <td>
                    <span className={u.status === "active" ? "text-emerald-400" : "text-[#FF4778]"}>{u.status}</span>
                  </td>
                  <td className="space-x-2 text-right">
                    <Btn onClick={() => act(`/admin/users/${u.id}/verify`)}>Verify</Btn>
                    {u.status === "active" ? (
                      <Btn variant="danger" onClick={() => act(`/admin/users/${u.id}/status`, { status: "suspended" })}>
                        Suspend
                      </Btn>
                    ) : (
                      <Btn onClick={() => act(`/admin/users/${u.id}/status`, { status: "active" })}>Reinstate</Btn>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </State>
    </Card>
  );
}

type R = { id: number; reporter_id: number; target_user_id: number; reason: string; details: string; created_at: string };

export function ReportsPanel() {
  const { data, error, loading, reload } = useLoad(() => api<R[]>("/admin/reports?status=open"));
  const resolve = async (id: number, d: "actioned" | "dismissed") => {
    await api(`/admin/reports/${id}/${d}`, { method: "POST" });
    await reload();
  };
  const suspend = async (r: R) => {
    await api(`/admin/users/${r.target_user_id}/status`, { method: "POST", json: { status: "suspended" } });
    await resolve(r.id, "actioned");
  };
  return (
    <Card title="Open reports">
      <State loading={loading} error={error} empty={data?.length === 0}>
        <ul className="space-y-3">
          {data?.map((r) => (
            <li key={r.id} className="rounded-xl bg-white/5 p-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div>
                  <b>#{r.id}</b> · user {r.target_user_id} reported by {r.reporter_id} · <span className="text-[#F3D7BD]">{r.reason}</span>
                  {r.details && <p className="mt-1 text-sm text-white/60">{r.details}</p>}
                </div>
                <div className="flex gap-2">
                  <Btn variant="danger" onClick={() => suspend(r)}>
                    Suspend user
                  </Btn>
                  <Btn onClick={() => resolve(r.id, "actioned")}>Mark actioned</Btn>
                  <Btn onClick={() => resolve(r.id, "dismissed")}>Dismiss</Btn>
                </div>
              </div>
            </li>
          ))}
        </ul>
      </State>
    </Card>
  );
}

type V = { id: number; user_id: number; display_name: string; selfie_url: string; submitted_at: string };

export function VerificationsPanel() {
  const { data, error, loading, reload } = useLoad(() => api<V[]>("/admin/verifications"));
  const review = async (id: number, approve: boolean) => {
    await api(`/admin/verifications/${id}/review`, {
      method: "POST",
      json: { approve, note: approve ? "" : "Selfie unclear or does not match profile photos" },
    });
    await reload();
  };
  return (
    <Card title="Selfie verification queue" right={<span className="text-xs text-white/40">Images are private; links expire in 2 minutes</span>}>
      <State loading={loading} error={error} empty={data?.length === 0}>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {data?.map((v) => (
            <div key={v.id} className="rounded-xl bg-white/5 p-3">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={mediaUrl(v.selfie_url)} alt={`Selfie of ${v.display_name}`} className="aspect-square w-full rounded-lg object-cover" />
              <p className="mt-2 text-sm">
                {v.display_name} <span className="text-white/40">#{v.user_id}</span>
              </p>
              <div className="mt-2 flex gap-2">
                <Btn variant="primary" onClick={() => review(v.id, true)}>
                  Approve
                </Btn>
                <Btn variant="danger" onClick={() => review(v.id, false)}>
                  Reject
                </Btn>
              </div>
            </div>
          ))}
        </div>
      </State>
    </Card>
  );
}

type M = { id: number; user_id: number; kind: string; url: string };

export function MediaPanel() {
  const { data, error, loading, reload } = useLoad(() => api<M[]>("/admin/media/pending"));
  const decide = async (id: number, d: "approve" | "reject") => {
    await api(`/admin/media/${id}/${d}`, { method: "POST" });
    await reload();
  };
  return (
    <Card title="Media awaiting moderation">
      <State loading={loading} error={error} empty={data?.length === 0}>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {data?.map((m) => (
            <div key={m.id} className="rounded-xl bg-white/5 p-3">
              {m.kind === "photo" ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={mediaUrl(m.url)} alt={`Upload ${m.id}`} className="aspect-square w-full rounded-lg object-cover" />
              ) : (
                <video src={mediaUrl(m.url)} controls className="aspect-square w-full rounded-lg object-cover" />
              )}
              <p className="mt-2 text-xs text-white/50">
                user {m.user_id} · {m.kind}
              </p>
              <div className="mt-2 flex gap-2">
                <Btn variant="primary" onClick={() => decide(m.id, "approve")}>
                  Approve
                </Btn>
                <Btn variant="danger" onClick={() => decide(m.id, "reject")}>
                  Reject
                </Btn>
              </div>
            </div>
          ))}
        </div>
      </State>
    </Card>
  );
}

type Plan = { tier: string; limits: Record<string, number | null>; features: string[] };

export function PlansPanel() {
  const plans = useLoad(() => api<Plan[]>("/billing/plans"));
  const flags = useLoad(() => api<Record<string, boolean>>("/admin/flags"));
  const setFlag = async (k: string, enabled: boolean) => {
    await api(`/admin/flags/${k}`, { method: "PUT", json: { enabled } });
    await Promise.all([flags.reload(), plans.reload()]);
  };
  const setLimit = async (tier: string, key: string, v: number) => {
    await api(`/admin/plans/${tier}`, { method: "PUT", json: { limits: { [key]: v } } });
    await plans.reload();
  };
  return (
    <div className="space-y-6">
      <Card title="Feature flags">
        <State loading={flags.loading} error={flags.error}>
          <div className="grid gap-3 sm:grid-cols-2">
            {flags.data &&
              Object.entries(flags.data).map(([k, on]) => (
                <label key={k} className="flex items-center justify-between rounded-xl bg-white/5 px-4 py-3">
                  <span className="font-mono text-sm">{k}</span>
                  <input type="checkbox" checked={on} onChange={(e) => setFlag(k, e.target.checked)} className="h-5 w-5 accent-[#FF4778]" />
                </label>
              ))}
          </div>
          <p className="mt-3 text-xs text-white/40">
            Elite is sold only while <code>plan_elite</code> is on and the Elite plan row is enabled.
          </p>
        </State>
      </Card>
      <Card title="Sellable plans & limits">
        <State loading={plans.loading} error={plans.error}>
          <div className="grid gap-4 xl:grid-cols-3">
            {plans.data?.map((p) => (
              <div key={p.tier} className="rounded-xl bg-white/5 p-4">
                <h3 className="mb-3 text-lg font-bold capitalize">{p.tier}</h3>
                {Object.entries(p.limits).map(([k, v]) => (
                  <label key={k} className="mb-2 flex items-center justify-between gap-3 text-sm">
                    <span className="min-w-0 truncate text-white/60" title={k}>{k.replaceAll("_", " ")}</span>
                    <input
                      type="number"
                      defaultValue={v ?? 0}
                      onBlur={(e) => Number(e.target.value) !== v && setLimit(p.tier, k, Number(e.target.value))}
                      className="w-20 shrink-0 rounded-lg bg-black/30 px-2 py-1 text-right outline-none ring-1 ring-white/10 focus:ring-[#FF4778]"
                    />
                  </label>
                ))}
              </div>
            ))}
          </div>
          <p className="mt-3 text-xs text-white/40">Store prices are configured in App Store Connect / Play Console, never here.</p>
        </State>
      </Card>
    </div>
  );
}

type A = { id: number; actor_id: number | null; action: string; target: string; meta: Record<string, unknown>; at: string };

export function AuditPanel() {
  const { data, error, loading } = useLoad(() => api<A[]>("/admin/audit"));
  return (
    <Card title="Audit log">
      <State loading={loading} error={error} empty={data?.length === 0}>
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead className="text-xs uppercase text-white/40">
              <tr>
                <th className="py-2">When</th>
                <th>Actor</th>
                <th>Action</th>
                <th>Target</th>
                <th>Details</th>
              </tr>
            </thead>
            <tbody>
              {data?.map((a) => (
                <tr key={a.id} className="border-t border-white/5">
                  <td className="py-2 text-white/50">{new Date(a.at).toLocaleString()}</td>
                  <td>{a.actor_id}</td>
                  <td className="font-mono">{a.action}</td>
                  <td>{a.target}</td>
                  <td className="text-white/50">{JSON.stringify(a.meta)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </State>
    </Card>
  );
}

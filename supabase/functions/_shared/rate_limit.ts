// ============================================================
// Shared rate limiting for Edge Functions (audit 2026-09-13).
//
// Backed by public.rate_limit_take (migration 060): one atomic
// INSERT .. ON CONFLICT per check, SECURITY DEFINER. Handlers call
// `enforceRateLimit` BEFORE any expensive work and return the
// returned Response (429) when the caller's window budget is spent.
//
// IDENTITY: never derived from request headers. The gateway's handling of
// forwarded headers is NOT ESTABLISHED, so `x-forwarded-for` can be chosen
// by the caller and a per-IP bucket can be rotated at will. Endpoints with
// a verified JWT pass the verified user id. The unauthenticated Paymob
// webhook passes [serverIdentity], a fixed label owned by server code.
// It is per-endpoint, not per-caller: no trustworthy per-caller identity
// exists before the webhook body is parsed and its HMAC verified.
//
// FAILURE POSTURE: a rate-limit RPC failure is not a rate-limit violation.
// It returns 503 (service unavailable), never 429. Only the payment
// webhook opts into fail-open, because a limiter outage must not drop
// legitimate payment callbacks; its authoritative guard is the HMAC check.
// No in-memory fallback bucket: each Edge instance would enforce a
// different limit.
// ============================================================

import { jsonHeadersFor } from "./cors.ts";

/** Minimal surface of a supabase-js client this module needs. */
export interface RateLimitRpc {
  (
    fn: string,
    args: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
}

/**
 * Server-owned bucket identity. Takes no Request: no forwarded header,
 * cookie or payload value is consulted, so a client cannot choose it.
 * The label is normalised for the bucket regex in migration 070.
 */
export function serverIdentity(label: string): string {
  const safe = label.replace(/[^A-Za-z0-9._-]/g, "_");
  return safe.length === 0 ? "server" : safe;
}

/** Bucket namespacing: `<kind>:<id>` — see migration 060 docs. */
export function bucket(kind: string, id: string): string {
  return `${kind}:${id}`;
}

export interface RateLimitOptions {
  /** Trusted caller identity: verified user id or a server-owned label. */
  id: string;
  /** Bucket kind, e.g. `proof:user` (see the per-function wiring). */
  kind: string;
  /** Max takes per window. */
  limit: number;
  /** Window length in seconds. */
  windowSeconds: number;
  /** Webhook-only opt-in: keep the historical fail-open posture. */
  failOpenOnRpcError?: boolean;
}

function unavailable(req: Request): Response {
  return new Response(
    JSON.stringify({ message: "Rate limiter unavailable" }),
    { status: 503, headers: jsonHeadersFor(req) },
  );
}

/**
 * Returns a 429 Response when the caller's budget is exhausted, otherwise
 * null. An RPC outage returns 503 unless the endpoint explicitly opts into
 * fail-open (Paymob webhook only). It never returns 429 on an infra error.
 */
export async function enforceRateLimit(
  req: Request,
  rpc: RateLimitRpc,
  opts: RateLimitOptions,
): Promise<Response | null> {
  const failOpen = opts.failOpenOnRpcError === true;
  try {
    const { data, error } = await rpc("rate_limit_take", {
      p_bucket: bucket(opts.kind, opts.id),
      p_limit: opts.limit,
      p_window_seconds: opts.windowSeconds,
    });
    if (error) {
      console.error("rate_limit_take failed");
      return failOpen ? null : unavailable(req);
    }
    if (data === true) return null;
    return new Response(JSON.stringify({ message: "Too many requests" }), {
      status: 429,
      headers: jsonHeadersFor(req),
    });
  } catch (_err) {
    console.error("rate_limit_take threw");
    return failOpen ? null : unavailable(req);
  }
}

// ============================================================
// Supabase Edge Function: checkout
//
// Thin wrapper around the `create_checkout_order` PostgreSQL RPC
// (migration 013). The RPC is SECURITY DEFINER and runs the entire
// order creation in a single atomic transaction:
//   - authenticates via auth.uid()
//   - validates items, stock, and address
//   - reads DB prices (never trusts client prices)
//   - calculates shipping via calculate_shipping_fee()
//   - inserts order + order_items
//   - decrements stock atomically
//   - handles idempotency
//
// This edge function exists for backward compatibility. The Flutter
// client calls the RPC directly via `supabase.rpc()`, but this
// function can be used by other callers or for testing.
// ============================================================

import "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.110.8";
import { corsHeadersFor, jsonHeadersFor, requireCors } from "../_shared/cors.ts";

Deno.serve(async (req) => {
  // Fail closed on CORS misconfiguration.
  const corsFail = requireCors(req);
  if (corsFail) return corsFail;

  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }

  try {
    // ─── Auth check ──────────────────────────────────────────
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return new Response(
        JSON.stringify({ message: "Authentication required" }),
        { status: 401, headers: { ...corsHeadersFor(req), "Content-Type": "application/json" } }
      );
    }

    // Create a client with the user's JWT so the RPC can
    // resolve auth.uid() for authentication and authorization.
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_ANON_KEY") ?? "",
      { global: { headers: { Authorization: authHeader } } }
    );

    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();

    if (authError || !user) {
      return new Response(
        JSON.stringify({ message: "Unauthorized" }),
        { status: 401, headers: { ...corsHeadersFor(req), "Content-Type": "application/json" } }
      );
    }

    const { payment_method, address_snapshot, items, idempotency_key, coupon_code } =
      await req.json() as {
        payment_method?: unknown;
        address_snapshot?: unknown;
        items?: unknown;
        idempotency_key?: unknown;
        coupon_code?: unknown;
      };
    const address = address_snapshot && typeof address_snapshot === "object" ? address_snapshot : {};
    if (
      typeof address.recipient !== "string" || !address.recipient.trim() ||
      typeof address.line !== "string" || !address.line.trim() ||
      typeof address.city !== "string" || !address.city.trim() ||
      typeof address.phone !== "string" || !address.phone.trim()
    ) {
      return new Response(
        JSON.stringify({ message: "A complete shipping address is required" }),
        { status: 400, headers: jsonHeadersFor(req) }
      );
    }

    // Coupon is optional: trim, cap length, pass through — the RPC owns
    // validation (066 resolves after shipping+premium, invalid ⇒ no discount).
    const coupon =
      typeof coupon_code === "string" && coupon_code.trim().length > 0
        ? coupon_code.trim().slice(0, 64)
        : null;

    // ─── Call the atomic RPC ─────────────────────────────────
    // The RPC handles all validation, price lookup, stock
    // decrement, and order creation in one transaction.
    const { data, error } = await supabase.rpc("create_checkout_order", {
      p_payment_method: payment_method,
      p_address: address,
      p_items: items,
      p_idempotency_key: idempotency_key ?? null,
      p_coupon_code: coupon,
    });

    if (error) {
      // SECURITY: Never expose raw PostgREST/RPC error messages to
      // clients — they may contain SQL details, table names, or
      // constraint names. Log server-side, return generic message.
      console.error("checkout: RPC error", error.code ?? "unknown");
      const status = error.code === "PGRST301" ? 400 : 400;
      return new Response(
        JSON.stringify({ message: "Checkout failed. Please try again." }),
        { status, headers: jsonHeadersFor(req) }
      );
    }

    // ─── Return the canonical order data ────────────────────
    return new Response(
      JSON.stringify({
        order_id: data.order_id,
        subtotal: data.subtotal,
        shipping: data.shipping,
        total: data.total,
        total_cents: data.total,
        coupon_discount_minor: data.coupon_discount_minor ?? 0,
        status: data.status,
        expires_at: data.expires_at,
        idempotent: data.idempotent,
      }),
      { status: 200, headers: jsonHeadersFor(req) }
    );
  } catch (_error) {
    console.error("checkout: unhandled error");
    return new Response(
      JSON.stringify({ message: "Internal server error" }),
      { status: 500, headers: jsonHeadersFor(req) }
    );
  }
});

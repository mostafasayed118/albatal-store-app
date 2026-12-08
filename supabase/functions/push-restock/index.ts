// ============================================================
// Supabase Edge Function: push-restock
//
// Delivers queued back-in-stock notifications (migration 094).
// The stock trigger writes unsent rows into restock_notifications;
// this function drains them and sends an OneSignal push to the
// customer's Supabase user id (OneSignal external user id), then
// marks sent_at.
//
// SECURITY: internal-key model, same as push-order-status.
//   The caller MUST send `x-internal-key` matching the
//   `PUSH_RESTOCK_INTERNAL_KEY` secret. The key lives only in Edge
//   Function env vars and is never shipped to Flutter. Public callers
//   without the key receive 401; a missing secret fails closed (503).
//
// Deploy: supabase functions deploy push-restock
// Secrets: ONESIGNAL_APP_ID, ONESIGNAL_REST_API_KEY,
//          PUSH_RESTOCK_INTERNAL_KEY
// Schedule: pg_cron / external scheduler POSTs to this function with
//          the internal key header (verify_jwt = false).
// ============================================================

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { corsHeadersFor, jsonHeadersFor, requireCors } from '../_shared/cors.ts';
import { constantTimeEquals, requireSecret } from '../_shared/secrets.ts';

const ONESIGNAL_APP_ID = Deno.env.get('ONESIGNAL_APP_ID') ?? '';
const ONESIGNAL_REST_API_KEY = Deno.env.get('ONESIGNAL_REST_API_KEY') ?? '';

/// Small batch: the scheduler runs frequently; a huge batch would risk
/// the provider timeout and leave rows half-marked.
const BATCH_LIMIT = 50;

interface OutboxRow {
  id: string;
  user_id: string;
  product_id: string;
}

Deno.serve(async (req) => {
  // Fail closed on CORS misconfiguration.
  const corsFail = requireCors(req);
  if (corsFail) return corsFail;

  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeadersFor(req) });
  }

  try {
    // ─── Internal authorization ──────────────────────────────
    const keyFail = requireSecret(req, 'PUSH_RESTOCK_INTERNAL_KEY');
    if (keyFail) return keyFail;
    const expectedKey = Deno.env.get('PUSH_RESTOCK_INTERNAL_KEY') as string;

    const providedKey = req.headers.get('x-internal-key') ?? '';
    // Constant-time compare so the key cannot be timed.
    if (!constantTimeEquals(providedKey, expectedKey)) {
      return new Response(JSON.stringify({ message: 'Unauthorized' }), {
        status: 401,
        headers: jsonHeadersFor(req),
      });
    }

    const serviceRoleFail = requireSecret(req, 'SUPABASE_SERVICE_ROLE_KEY');
    if (serviceRoleFail) return serviceRoleFail;

    const supabase = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '',
    );

    // ─── Drain the outbox ────────────────────────────────────
    const { data: rows, error } = await supabase
      .from('restock_notifications')
      .select('id, user_id, product_id')
      .is('sent_at', null)
      .order('created_at', { ascending: true })
      .limit(BATCH_LIMIT);

    if (error) {
      console.error('push-restock: outbox read failed');
      return new Response(
        JSON.stringify({ message: 'Push notification failed.' }),
        { status: 500, headers: jsonHeadersFor(req) },
      );
    }

    const pending = (rows ?? []) as OutboxRow[];
    if (pending.length === 0) {
      return new Response(JSON.stringify({ ok: true, sent: 0 }), {
        status: 200,
        headers: jsonHeadersFor(req),
      });
    }

    // No provider configured: keep rows unsent and skip cleanly.
    if (!ONESIGNAL_APP_ID || !ONESIGNAL_REST_API_KEY) {
      return new Response(
        JSON.stringify({ skipped: true, reason: 'push_not_configured' }),
        { status: 200, headers: jsonHeadersFor(req) },
      );
    }

    // Product names for the push copy (one query, not one per row).
    const productIds = [...new Set(pending.map((row) => row.product_id))];
    const { data: products } = await supabase
      .from('products')
      .select('id, name')
      .in('id', productIds);
    const nameById = new Map<string, string>(
      (products ?? []).map((p: { id: string; name: string }) => [p.id, p.name]),
    );

    let sent = 0;
    const sentIds: string[] = [];
    for (const row of pending) {
      const name = nameById.get(row.product_id) ?? 'Al Batal Elite';
      let res: Response;
      try {
        res = await fetch('https://onesignal.com/api/v1/notifications', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Basic ${ONESIGNAL_REST_API_KEY}`,
          },
          body: JSON.stringify({
            app_id: ONESIGNAL_APP_ID,
            include_external_user_ids: [row.user_id],
            target_channel: 'push',
            headings: { en: 'Al Batal Elite', ar: 'البطل إيليت' },
            contents: {
              en: `${name} is back in stock`,
              ar: `${name} متوفر مرة أخرى`,
            },
            data: { product_id: row.product_id, type: 'restock' },
          }),
        });
      } catch (_error) {
        console.error('push-restock: provider request failed');
        continue;
      }
      if (!res.ok) {
        // Never log provider payloads or credentials.
        console.error(
          `push-restock: provider rejected notification (status ${res.status})`,
        );
        continue;
      }
      sent++;
      sentIds.push(row.id);
    }

    if (sentIds.length > 0) {
      const { error: markError } = await supabase
        .from('restock_notifications')
        .update({ sent_at: new Date().toISOString() })
        .in('id', sentIds);
      if (markError) {
        // Unsent rows would be re-sent by the next run; log, do not fail
        // the whole batch after pushes already went out.
        console.error('push-restock: marking sent_at failed');
      }
    }

    return new Response(JSON.stringify({ ok: true, sent }), {
      status: 200,
      headers: jsonHeadersFor(req),
    });
  } catch (_error) {
    // Never echo internal error details to the caller; log server-side.
    console.error('push-restock: unhandled error');
    return new Response(
      JSON.stringify({ message: 'Push notification failed.' }),
      { status: 500, headers: jsonHeadersFor(req) },
    );
  }
});

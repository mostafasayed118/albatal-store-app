// ============================================================
// Supabase Edge Function: ocr-instapay-proof
//
// Admin-only assist for manual InstaPay review. Downloads the private
// proof image with the service role and, ONLY when the deployment opts
// in, sends it to OCR.space (free tier, Arabic-capable Engine 2) and
// returns the money/reference candidates.
//
// It NEVER writes, approves, rejects or moves money. The admin UI shows
// the extracted values next to the proof and the admin decides.
//
// SECURITY / PRIVACY:
//   * The proof image is customer bank data and OCR.space is a third
//     party. The call is OFF by default: the deployment must set
//     OCR_INSTAPAY_ENABLED=true. While disabled nothing is downloaded
//     or sent. The disclosure is in the privacy policy copy (ARB).
//   * JWT-authenticated caller; admin checked via profiles.is_admin
//     through the service-role client (same gate as instapay-review).
//   * The API key lives in the function secret OCR_SPACE_API_KEY,
//     never in the app.
//   * The image is read from the PRIVATE instapay-proofs bucket; the
//     proof id is resolved server-side, so a caller cannot point the
//     function at an arbitrary storage path.
//   * Fail closed when the key is missing; secrets are never logged.
//
// Body: { proof_id }
// Returns: { ok, total_minor, amounts_minor, references, matches_total }
// ============================================================

import "https://deno.land/std@0.177.0/http/server.ts";
import { encode } from "https://deno.land/std@0.177.0/encoding/base64.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.110.8";
import {
  corsHeadersFor,
  jsonHeadersFor,
  requireCors,
} from "../_shared/cors.ts";
import { extractFromOcrText, ocrAssistEnabled } from "./ocr.ts";

export async function handleOcrInstapayProof(req: Request): Promise<Response> {
  const corsFail = requireCors(req);
  if (corsFail) return corsFail;

  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeadersFor(req) });
  }
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ message: "Method not allowed" }), {
      status: 405,
      headers: jsonHeadersFor(req),
    });
  }

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return new Response(
        JSON.stringify({ message: "Authentication required" }),
        { status: 401, headers: jsonHeadersFor(req) },
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const supabase = createClient(
      supabaseUrl,
      Deno.env.get("SUPABASE_ANON_KEY") ?? "",
      { global: { headers: { Authorization: authHeader } } },
    );
    const {
      data: { user },
      error: authError,
    } = await supabase.auth.getUser();
    if (authError || !user) {
      return new Response(JSON.stringify({ message: "Unauthorized" }), {
        status: 401,
        headers: jsonHeadersFor(req),
      });
    }

    const body = await req.json();
    const proofId = typeof body.proof_id === "string" ? body.proof_id : "";
    if (!proofId) {
      return new Response(
        JSON.stringify({ message: "proof_id is required" }),
        { status: 400, headers: jsonHeadersFor(req) },
      );
    }

    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!serviceKey) {
      console.error("ocr-instapay-proof: service role key missing");
      return new Response(JSON.stringify({ message: "Server misconfigured" }), {
        status: 500,
        headers: jsonHeadersFor(req),
      });
    }
    const adminClient = createClient(supabaseUrl, serviceKey);

    const { data: profile, error: profileError } = await adminClient
      .from("profiles")
      .select("is_admin")
      .eq("id", user.id)
      .single();
    if (profileError || profile?.is_admin !== true) {
      return new Response(JSON.stringify({ message: "Forbidden" }), {
        status: 403,
        headers: jsonHeadersFor(req),
      });
    }

    // Privacy gate: the proof is customer bank data and OCR.space is a
    // third party. Off unless the deployment opts in explicitly; nothing
    // is read from storage or uploaded while disabled.
    if (!ocrAssistEnabled(Deno.env.get("OCR_INSTAPAY_ENABLED"))) {
      return new Response(JSON.stringify({ message: "ocr_disabled" }), {
        status: 503,
        headers: jsonHeadersFor(req),
      });
    }

    const { data: proof, error: proofError } = await adminClient
      .from("instapay_proofs")
      .select("id, payment_id, storage_path")
      .eq("id", proofId)
      .maybeSingle();
    if (proofError || !proof) {
      return new Response(JSON.stringify({ message: "proof_not_found" }), {
        status: 404,
        headers: jsonHeadersFor(req),
      });
    }

    // Order total for the "matches transfer" hint (null when unreadable).
    let totalMinor: number | null = null;
    const { data: payment } = await adminClient
      .from("payments")
      .select("order_id")
      .eq("id", proof.payment_id)
      .maybeSingle();
    if (payment?.order_id) {
      const { data: order } = await adminClient
        .from("orders")
        .select("total")
        .eq("id", payment.order_id)
        .maybeSingle();
      if (typeof order?.total === "number") totalMinor = order.total;
    }

    const apiKey = Deno.env.get("OCR_SPACE_API_KEY") ?? "";
    if (!apiKey) {
      console.error("ocr-instapay-proof: OCR_SPACE_API_KEY missing");
      return new Response(
        JSON.stringify({ message: "OCR not configured" }),
        { status: 500, headers: jsonHeadersFor(req) },
      );
    }

    const { data: blob, error: downloadError } = await adminClient.storage
      .from("instapay-proofs")
      .download(proof.storage_path);
    if (downloadError || !blob) {
      console.error("ocr-instapay-proof: proof download failed");
      return new Response(
        JSON.stringify({ message: "proof_unavailable" }),
        { status: 404, headers: jsonHeadersFor(req) },
      );
    }

    const bytes = new Uint8Array(await blob.arrayBuffer());
    const mime = blob.type && blob.type.startsWith("image/")
      ? blob.type
      : "image/jpeg";

    const form = new FormData();
    // `encode` (std 0.177) takes an ArrayBuffer, not a view; the view here
    // covers the whole buffer, so passing the buffer is exact.
    form.append("base64Image", `data:${mime};base64,${encode(bytes.buffer)}`);
    form.append("language", "auto");
    form.append("OCREngine", "2");
    form.append("scale", "true");
    form.append("isTable", "true");

    const ocrResponse = await fetch("https://api.ocr.space/parse/image", {
      method: "POST",
      headers: { apikey: apiKey },
      body: form,
    });
    if (!ocrResponse.ok) {
      console.error("ocr-instapay-proof: OCR HTTP error");
      return new Response(JSON.stringify({ message: "OCR failed" }), {
        status: 502,
        headers: jsonHeadersFor(req),
      });
    }

    const ocrJson = await ocrResponse.json();
    if (
      ocrJson?.IsErroredOnProcessing === true ||
      (typeof ocrJson?.OCRExitCode === "number" && ocrJson.OCRExitCode > 2)
    ) {
      return new Response(JSON.stringify({ message: "OCR failed" }), {
        status: 502,
        headers: jsonHeadersFor(req),
      });
    }

    const text =
      (Array.isArray(ocrJson?.ParsedResults) ? ocrJson.ParsedResults : [])
        .map((page: { ParsedText?: string }) =>
          typeof page?.ParsedText === "string" ? page.ParsedText : ""
        )
        .join("\n");

    if (!text.trim()) {
      return new Response(
        JSON.stringify({
          ok: true,
          total_minor: totalMinor,
          amounts_minor: [],
          references: [],
          matches_total: false,
        }),
        { status: 200, headers: jsonHeadersFor(req) },
      );
    }

    const extraction = extractFromOcrText(text, totalMinor);
    return new Response(
      JSON.stringify({
        ok: true,
        total_minor: totalMinor,
        amounts_minor: extraction.amountsMinor,
        references: extraction.references,
        matches_total: extraction.matchesTotal,
      }),
      { status: 200, headers: jsonHeadersFor(req) },
    );
  } catch (_err) {
    console.error("ocr-instapay-proof: unhandled error");
    return new Response(JSON.stringify({ message: "Internal error" }), {
      status: 500,
      headers: jsonHeadersFor(req),
    });
  }
}

if (import.meta.main) {
  Deno.serve(handleOcrInstapayProof);
}

/*
 * ad-postback — Endpoint S2S (server-to-server) de anuncios de Bone Miner.
 *
 * ESTADO: PREPARADO, NO DESPLEGADO. Todavía no hay proveedor publicitario
 * seleccionado ni conectado (decisión de Ronaldo, 2026-11-13). Este
 * endpoint no acredita huesos por sí solo: tras validar la firma del
 * proveedor, registra la conversión llamando a record_ad_conversion()
 * (migración 019, solo ejecutable por service_role), que suma 1 anuncio
 * válido a las tres vías de recompensa (diaria, semanal y mensual).
 * Nunca se acreditan huesos porque el usuario pulse un botón o cierre
 * un vídeo: solo cuenta la notificación auténtica del proveedor.
 *
 * Proveedores:
 * - offerwallapi: adaptador COMPLETO según su documentación oficial
 *   (verificada el 2026-11-11 en https://offerwallapi.com/documentations):
 *   firma signature2 = HMAC-SHA256(subId+transId+reward, Secret Key);
 *   se acepta también la firma legacy signature = MD5(subId+transId+
 *   reward+secretKey) como alternativa; status 1=credit, 2=chargeback;
 *   pruebas con debug=1 y transId con prefijo TEST_ (nunca cuentan);
 *   hay que responder exactamente "ok".
 * - ayet: SIN adaptador todavía. Cuando Ronaldo elija ayeT-Studios,
 *   se implementará su verificación siguiendo la documentación
 *   oficial de ayeT en ese momento. No se adivina su formato.
 *
 * Despliegue (cuando haya proveedor aprobado):
 *   supabase functions deploy ad-postback --no-verify-jwt
 *   supabase secrets set OFFERWALLAPI_SECRET_KEY=<clave del panel>
 * (--no-verify-jwt es imprescindible: el proveedor no envía token JWT;
 *  la seguridad la da la firma de cada postback.)
 * Variables que Supabase inyecta solo: SUPABASE_URL y
 * SUPABASE_SERVICE_ROLE_KEY.
 * URL resultante para pegar en el panel del proveedor:
 *   https://<proyecto>.supabase.co/functions/v1/ad-postback?provider=offerwallapi
 */

// deno-lint-ignore-file no-explicit-any
declare const Deno: any;

// ── Utilidades criptográficas ────────────────────────────────

const K: number[] = [];
for (let i = 0; i < 64; i++) {
  K.push(Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296));
}
const S: number[] = [
  7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
  5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
  4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
  6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
];

function md5Hex(input: string): string {
  const bytes = new TextEncoder().encode(input);
  const bitLen = bytes.length * 8;
  const paddedLen = (((bytes.length + 8) >> 6) + 1) * 64;
  const buf = new Uint8Array(paddedLen);
  buf.set(bytes);
  buf[bytes.length] = 0x80;
  const dv = new DataView(buf.buffer);
  dv.setUint32(paddedLen - 8, bitLen >>> 0, true);
  dv.setUint32(paddedLen - 4, Math.floor(bitLen / 4294967296), true);

  let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;

  for (let off = 0; off < paddedLen; off += 64) {
    const M: number[] = [];
    for (let j = 0; j < 16; j++) M.push(dv.getUint32(off + j * 4, true));
    let A = a0, B = b0, C = c0, D = d0;
    for (let i = 0; i < 64; i++) {
      let F: number, g: number;
      if (i < 16) { F = (B & C) | (~B & D); g = i; }
      else if (i < 32) { F = (D & B) | (~D & C); g = (5 * i + 1) % 16; }
      else if (i < 48) { F = B ^ C ^ D; g = (3 * i + 5) % 16; }
      else { F = C ^ (B | ~D); g = (7 * i) % 16; }
      const tmp = D;
      D = C;
      C = B;
      const sum = (A + F + K[i] + M[g]) >>> 0;
      const rot = ((sum << S[i]) | (sum >>> (32 - S[i]))) >>> 0;
      B = (B + rot) >>> 0;
      A = tmp;
    }
    a0 = (a0 + A) >>> 0; b0 = (b0 + B) >>> 0; c0 = (c0 + C) >>> 0; d0 = (d0 + D) >>> 0;
  }

  const out = new Uint8Array(16);
  const odv = new DataView(out.buffer);
  odv.setUint32(0, a0, true); odv.setUint32(4, b0, true);
  odv.setUint32(8, c0, true); odv.setUint32(12, d0, true);
  return [...out].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function hmacSha256Hex(message: string, key: string): Promise<string> {
  const enc = new TextEncoder();
  const cryptoKey = await crypto.subtle.importKey(
    "raw", enc.encode(key), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", cryptoKey, enc.encode(message));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function timingSafeEqual(a: string, b: string): boolean {
  const x = a.toLowerCase();
  const y = b.toLowerCase();
  if (x.length !== y.length) return false;
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x.charCodeAt(i) ^ y.charCodeAt(i);
  return diff === 0;
}

// ── Registro en la base de datos (vía RPC interna) ───────────

async function recordConversion(payload: Record<string, unknown>): Promise<boolean> {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return false;
  const res = await fetch(`${url}/rest/v1/rpc/record_ad_conversion`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "apikey": serviceKey,
      "Authorization": `Bearer ${serviceKey}`,
    },
    body: JSON.stringify(payload),
  });
  return res.ok;
}

function ok(): Response {
  return new Response("ok", { status: 200, headers: { "Content-Type": "text/plain" } });
}
function fail(status: number, text: string): Response {
  return new Response(text, { status, headers: { "Content-Type": "text/plain" } });
}

// ── Adaptador: OfferwallApi ──────────────────────────────────
// Documentación oficial verificada el 2026-11-11.

async function handleOfferwallApi(params: URLSearchParams): Promise<Response> {
  const secret = Deno.env.get("OFFERWALLAPI_SECRET_KEY");
  if (!secret) return fail(501, "provider_not_configured");

  const subId = params.get("subId") ?? "";
  const transId = params.get("transId") ?? "";
  const reward = params.get("reward") ?? "";
  const status = params.get("status") ?? "";
  const signature = params.get("signature") ?? "";
  const signature2 = params.get("signature2") ?? "";
  const debug = params.get("debug") ?? "";

  if (!subId || !transId || !status) return fail(400, "missing_params");

  // Verificación de firma: signature2 (recomendada) o MD5 (legacy).
  const message = subId + transId + reward;
  let signatureValid = false;
  if (signature2) {
    const expected = await hmacSha256Hex(message, secret);
    signatureValid = timingSafeEqual(expected, signature2);
  } else if (signature) {
    signatureValid = timingSafeEqual(md5Hex(message + secret), signature);
  }
  if (!signatureValid) return fail(403, "invalid_signature");

  const isTest = debug === "1" || transId.startsWith("TEST_");
  const eventType = isTest ? "test" : status === "2" ? "chargeback" : "credit";

  const recorded = await recordConversion({
    p_sub_id: subId,
    p_provider: "offerwallapi",
    p_external_tx_id: transId,
    p_event_type: eventType,
    p_provider_reward: reward === "" ? null : Number(reward),
    p_payout_usd: params.get("payout") ? Number(params.get("payout")) : null,
    p_offer_name: params.get("offer_name"),
  });
  if (!recorded) return fail(500, "record_failed");
  return ok();
}

// ── Adaptador: ayeT-Studios ──────────────────────────────────
// PENDIENTE: se implementará con la documentación oficial de ayeT
// cuando Ronaldo seleccione ese proveedor. No se simula su formato.

function handleAyet(): Response {
  return fail(501, "provider_not_configured");
}

// ── Entrada principal ────────────────────────────────────────

async function handler(req: Request): Promise<Response> {
  const url = new URL(req.url);
  const params = new URLSearchParams(url.searchParams);

  if (req.method === "POST") {
    const contentType = req.headers.get("content-type") ?? "";
    try {
      if (contentType.includes("application/json")) {
        const body = await req.json();
        for (const [k, v] of Object.entries(body ?? {})) {
          if (!params.has(k)) params.set(k, String(v));
        }
      } else {
        const form = new URLSearchParams(await req.text());
        for (const [k, v] of form.entries()) {
          if (!params.has(k)) params.set(k, v);
        }
      }
    } catch {
      // Sin cuerpo legible: se sigue solo con la URL.
    }
  }

  const provider = (params.get("provider") ?? url.searchParams.get("provider") ?? "offerwallapi").toLowerCase();
  switch (provider) {
    case "offerwallapi":
      return handleOfferwallApi(params);
    case "ayet":
    case "ayet-studios":
      return handleAyet();
    default:
      return fail(400, "unknown_provider");
  }
}

if ((import.meta as any).main) {
  Deno.serve(handler);
}

export { md5Hex, hmacSha256Hex, timingSafeEqual, handler };

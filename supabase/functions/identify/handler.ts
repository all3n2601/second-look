// Pure request handling for POST /identify. No network, no Deno.serve: the
// model call is injected so every branch is testable offline.
import { type ScanContract, validateScan } from "./validate.ts";

export const MAX_BODY_BYTES = 1_500_000; // 1.5 MB cap, enforced with 413.
const ALLOWED_MIME = new Set(["image/jpeg", "image/png", "image/webp"]);
const BASE64_RE = /^[A-Za-z0-9+/_-]+={0,2}$/;

export const SAFE_UNKNOWN: ScanContract = {
  item_name: "",
  kind: "unknown",
  category_id: "unknown",
  confidence: 0,
  condition: "n/a",
  days_left: null,
  reusable: false,
};

export interface IdentifyDeps {
  callModel: (imageBase64: string, mime: string, categoryIds: string[]) => Promise<unknown>;
  /** Valid category ids; pass a Map of id -> rule kind to also enforce kind consistency. */
  knownIds: ReadonlySet<string> | ReadonlyMap<string, string>;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

/** Reads the body as text, giving up as soon as it passes the cap. Returns null if too large. */
async function readCapped(req: Request): Promise<string | null> {
  const declared = Number(req.headers.get("content-length") ?? "");
  if (Number.isFinite(declared) && declared > MAX_BODY_BYTES) return null;
  if (!req.body) return "";
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > MAX_BODY_BYTES) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  const all = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    all.set(c, off);
    off += c.byteLength;
  }
  return new TextDecoder().decode(all);
}

export async function handleIdentify(req: Request, deps: IdentifyDeps): Promise<Response> {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const text = await readCapped(req);
  if (text === null) return json({ error: "payload too large" }, 413);

  let body: unknown;
  try {
    body = JSON.parse(text);
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  if (typeof body !== "object" || body === null || Array.isArray(body)) {
    return json({ error: "invalid body" }, 400);
  }
  const { image_base64, mime } = body as Record<string, unknown>;
  if (typeof image_base64 !== "string" || image_base64.length === 0 || !BASE64_RE.test(image_base64)) {
    return json({ error: "image_base64 must be a non-empty base64 string" }, 400);
  }
  if (typeof mime !== "string" || !ALLOWED_MIME.has(mime)) {
    return json({ error: "unsupported mime" }, 400);
  }

  // From here on, nothing the model does may produce a non-200.
  try {
    const ids = deps.knownIds instanceof Map ? [...deps.knownIds.keys()] : [...(deps.knownIds as ReadonlySet<string>)];
    const raw = await deps.callModel(image_base64, mime, ids);
    const scan = validateScan(raw, deps.knownIds);
    if (scan === null) console.warn("identify: model output failed validation");
    return json(scan ?? SAFE_UNKNOWN);
  } catch (e) {
    console.error("identify: model call failed", e instanceof Error ? e.message : e);
    return json(SAFE_UNKNOWN);
  }
}

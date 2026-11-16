// Pure request handling for POST /recipes. No network, no Deno.serve: the model
// call is injected so every branch is testable offline. Once the body is valid,
// nothing the model does may produce a non-200: failures become { recipes: [] }.
import { type Recipe, validateRecipes } from "./validate.ts";

export const MAX_BODY_BYTES = 4096; // 4 KB cap, enforced with 413.
export const MAX_ITEM_NAME = 80;
export const MAX_DAYS_LEFT = 365;

export interface RecipesDeps {
  callModel: (itemName: string, daysLeft: number | null) => Promise<unknown>;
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

export async function handleRecipes(req: Request, deps: RecipesDeps): Promise<Response> {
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
  const { item_name, days_left } = body as Record<string, unknown>;
  if (typeof item_name !== "string") return json({ error: "item_name must be a string" }, 400);
  const itemName = item_name.replace(/\s+/g, " ").trim();
  if (itemName.length === 0 || itemName.length > MAX_ITEM_NAME) {
    return json({ error: `item_name must be 1 to ${MAX_ITEM_NAME} characters` }, 400);
  }
  if (
    days_left !== undefined && days_left !== null &&
    (!Number.isSafeInteger(days_left) || (days_left as number) < 0 || (days_left as number) > MAX_DAYS_LEFT)
  ) {
    return json({ error: `days_left must be an integer from 0 to ${MAX_DAYS_LEFT}, or null` }, 400);
  }
  const daysLeft = (days_left ?? null) as number | null;

  let recipes: Recipe[] = [];
  try {
    recipes = validateRecipes(await deps.callModel(itemName, daysLeft));
    if (recipes.length === 0) console.warn("recipes: model output failed validation");
  } catch (e) {
    console.error("recipes: model call failed", e instanceof Error ? e.message : e);
  }
  return json({ recipes });
}

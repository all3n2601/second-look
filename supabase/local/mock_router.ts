// *** STAND-IN MODEL SERVER, LOCAL DEMO ONLY. THIS IS NOT A VISION MODEL. ***
// It looks at no pixels. It implements POST /v1/chat/completions for the
// `identify` and `recipes` edge functions and returns canned answers, so the
// whole local stack can run without a real ROUTER_API_KEY.
//
//   deno run --allow-net --allow-read --allow-env=MOCK_ROUTER_PORT,MOCK_ROUTER_HOST,MOCK_ROUTER_DEMO_KEY supabase/local/mock_router.ts
//
// Control (what the next scan "sees"), a FIFO queue; empty queue = default:
//   POST /demo/next   {"category":"produce_fresh","confidence":0.9,"days_left":3,"name":"Bananas"}
//   GET  /demo/queue  shows the queue;  DELETE /demo/queue clears it.
// Every response carries `x-demo-stub: true`.
import rules from "../../assets/disposal_rules.json" with { type: "json" };

const PORT = Number(Deno.env.get("MOCK_ROUTER_PORT") ?? "8787");
// Loopback only by default. Docker Desktop reaches host loopback through
// host.docker.internal; set MOCK_ROUTER_HOST=0.0.0.0 only if your Docker setup needs it.
const HOST = Deno.env.get("MOCK_ROUTER_HOST") ?? "127.0.0.1";
// Optional shared secret for the /demo/* control routes (header x-demo-key).
const DEMO_KEY = Deno.env.get("MOCK_ROUTER_DEMO_KEY") ?? "";
const MAX_QUEUE = 20;
const kinds = new Map(
  (rules as { rules: { id: string; kind: string; name?: string }[] }).rules.map((r) => [r.id, r]),
);

interface Canned {
  category: string;
  confidence: number;
  days_left: number | null;
  name?: string;
}
const DEFAULT: Canned = { category: "battery_lithium", confidence: 0.93, days_left: null };
const queue: Canned[] = [];

const HEADERS = {
  "content-type": "application/json",
  "x-demo-stub": "true",
  "x-demo-warning": "STAND-IN MODEL, not a real vision model",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: HEADERS });

function identifyAnswer(c: Canned) {
  const rule = kinds.get(c.category);
  if (!rule) {
    return { item_name: "", kind: "unknown", category_id: "unknown", confidence: 0.1, condition: "n/a", days_left: null, reusable: false };
  }
  const food = rule.kind === "food";
  return {
    item_name: c.name ?? (rule.name ?? c.category.replaceAll("_", " ")).split(" (")[0],
    kind: rule.kind,
    category_id: c.category,
    confidence: c.confidence,
    condition: rule.kind === "object" ? "good" : "n/a",
    days_left: food ? Math.max(0, Math.min(365, Math.round(c.days_left ?? 3))) : null,
    reusable: rule.kind === "object",
  };
}

function recipesAnswer(userText: string) {
  let name = "the item";
  try {
    name = String(JSON.parse(userText).item_name ?? name).slice(0, 40);
  } catch { /* keep default */ }
  return {
    recipes: [
      { title: `Quick ${name} saute`, steps: [`Chop the ${name}.`, "Heat a little oil in a pan over medium heat.", "Cook for 5 minutes, season with salt and pepper, serve warm."] },
      { title: `${name} and rice bowl`, steps: ["Cook a cup of rice.", `Slice the ${name} and warm it through.`, "Pile onto the rice and add a splash of soy sauce."] },
    ],
  };
}

function completion(content: unknown) {
  return {
    id: "chatcmpl-demo-stub",
    object: "chat.completion",
    created: Math.floor(Date.now() / 1000),
    model: "demo-stand-in-NOT-A-REAL-MODEL",
    choices: [{ index: 0, finish_reason: "stop", message: { role: "assistant", content: JSON.stringify(content) } }],
    usage: { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 },
  };
}

Deno.serve({
  port: PORT,
  hostname: HOST,
  onListen: () => {
    console.warn("=".repeat(70));
    console.warn("  STAND-IN MODEL SERVER (demo stub). NOT a real vision model.");
    console.warn(`  Listening on ${HOST}:${PORT}. Answers are canned; no image is analysed.`);
    console.warn("  Set the next scan: POST /demo/next {category,confidence,days_left,name?}");
    console.warn("=".repeat(70));
  },
}, async (req) => {
  const { pathname } = new URL(req.url);
  if (pathname === "/health") return json({ ok: true, stub: true });
  if (pathname.startsWith("/demo/") && DEMO_KEY && req.headers.get("x-demo-key") !== DEMO_KEY) {
    return json({ error: "missing or wrong x-demo-key" }, 401);
  }
  if (pathname === "/demo/queue") {
    if (req.method === "DELETE") queue.length = 0;
    return json({ queue, default: DEFAULT });
  }
  if (pathname === "/demo/next" && req.method === "POST") {
    try {
      if (queue.length >= MAX_QUEUE) return json({ error: "queue full" }, 429);
      const b = await req.json();
      if (typeof b.category !== "string" || !kinds.has(b.category)) return json({ error: `unknown category ${b.category}` }, 400);
      queue.push({
        category: b.category,
        confidence: typeof b.confidence === "number" ? b.confidence : 0.93,
        days_left: typeof b.days_left === "number" ? b.days_left : null,
        name: typeof b.name === "string" ? b.name : undefined,
      });
      return json({ queued: queue.length });
    } catch {
      return json({ error: "invalid json" }, 400);
    }
  }
  if (pathname === "/v1/chat/completions" && req.method === "POST") {
    const body = await req.json().catch(() => null);
    const msgs = (body?.messages ?? []) as { role: string; content: unknown }[];
    const system = String(msgs.find((m) => m.role === "system")?.content ?? "");
    const user = msgs.find((m) => m.role === "user")?.content;
    if (system.includes("identify a single household item")) {
      const c = queue.shift() ?? DEFAULT;
      console.warn(`[STAND-IN MODEL] identify -> ${c.category} (queue left: ${queue.length})`);
      return json(completion(identifyAnswer(c)));
    }
    if (system.includes("simple household recipes")) {
      console.warn("[STAND-IN MODEL] recipes -> canned");
      return json(completion(recipesAnswer(typeof user === "string" ? user : "")));
    }
    return json({ error: "stand-in model: unrecognised prompt" }, 400);
  }
  return json({ error: "not found" }, 404);
});

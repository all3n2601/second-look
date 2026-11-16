import { assertEquals } from "jsr:@std/assert@1";
import { handleRecipes, MAX_BODY_BYTES } from "./handler.ts";

const recipes = [
  { title: "Banana bread", steps: ["Mash.", "Bake."] },
  { title: "French toast", steps: ["Dip.", "Fry."] },
];

function req(body: unknown, init: RequestInit = {}): Request {
  return new Request("http://localhost/recipes", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
    ...init,
  });
}
const ok = () => Promise.resolve({ recipes });
const EMPTY = { recipes: [] };

Deno.test("405 for non-POST", async () => {
  for (const method of ["GET", "PUT", "DELETE"]) {
    const res = await handleRecipes(new Request("http://localhost/recipes", { method }), { callModel: ok });
    assertEquals(res.status, 405);
    await res.body?.cancel();
  }
});

Deno.test("413 when body exceeds 4 KB (actual bytes and declared length)", async () => {
  let called = false;
  const callModel = () => { called = true; return ok(); };
  const big = { item_name: "x", days_left: null, pad: "A".repeat(MAX_BODY_BYTES) };
  assertEquals((await handleRecipes(req(big), { callModel })).status, 413);
  const declared = new Request("http://localhost/recipes", {
    method: "POST",
    headers: { "content-length": String(MAX_BODY_BYTES + 1) },
    body: JSON.stringify({ item_name: "x", days_left: null }),
  });
  assertEquals((await handleRecipes(declared, { callModel })).status, 413);
  assertEquals(called, false);
});

Deno.test("400 on bad bodies", async () => {
  let called = false;
  const callModel = () => { called = true; return ok(); };
  for (const bad of [
    "not json", "[]", "null", "5", {},
    { days_left: 1 },
    { item_name: 5, days_left: 1 },
    { item_name: "", days_left: 1 },
    { item_name: "   ", days_left: 1 },
    { item_name: "x".repeat(81), days_left: 1 },
    { item_name: "bananas", days_left: 1.5 },
    { item_name: "bananas", days_left: "2" },
    { item_name: "bananas", days_left: true },
    { item_name: "bananas", days_left: -1 },
    { item_name: "bananas", days_left: 366 },
    { item_name: "bananas", days_left: 1e9 },
  ]) {
    const res = await handleRecipes(req(bad), { callModel });
    assertEquals(res.status, 400, JSON.stringify(bad));
    await res.body?.cancel();
  }
  assertEquals(called, false);
});

Deno.test("200 with validated recipes; model gets trimmed name and days", async () => {
  let args: unknown[] = [];
  const callModel = (name: string, days: number | null) => { args = [name, days]; return ok(); };
  const res = await handleRecipes(req({ item_name: "  Bananas ", days_left: 2 }), { callModel });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { recipes });
  assertEquals(args, ["Bananas", 2]);
});

Deno.test("days_left 0 and 365 are accepted (inclusive bounds)", async () => {
  const seen: unknown[] = [];
  const callModel = (_n: string, d: number | null) => { seen.push(d); return ok(); };
  for (const d of [0, 365]) {
    assertEquals((await handleRecipes(req({ item_name: "rice", days_left: d }), { callModel })).status, 200);
  }
  assertEquals(seen, [0, 365]);
});

Deno.test("days_left null or missing is accepted and passed as null", async () => {
  const seen: unknown[] = [];
  const callModel = (_n: string, d: number | null) => { seen.push(d); return ok(); };
  assertEquals((await handleRecipes(req({ item_name: "rice", days_left: null }), { callModel })).status, 200);
  assertEquals((await handleRecipes(req({ item_name: "rice" }), { callModel })).status, 200);
  assertEquals(seen, [null, null]);
});

Deno.test("200 with [] when the model throws", async () => {
  const callModel = () => Promise.reject(new Error("anthropic 500"));
  const res = await handleRecipes(req({ item_name: "bananas", days_left: 1 }), { callModel });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), EMPTY);
});

Deno.test("200 with [] when the model returns invalid output", async () => {
  for (const raw of [null, "text", 5, {}, { recipes: [{ title: "", steps: [] }] }, { recipes: [recipes[0]] }]) {
    const res = await handleRecipes(req({ item_name: "bananas", days_left: 1 }), {
      callModel: () => Promise.resolve(raw),
    });
    assertEquals(res.status, 200, JSON.stringify(raw));
    assertEquals(await res.json(), EMPTY, JSON.stringify(raw));
  }
});

Deno.test("a callModel that throws synchronously is also handled", async () => {
  const callModel = () => { throw new Error("boom"); };
  const res = await handleRecipes(req({ item_name: "bananas", days_left: 1 }), { callModel });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), EMPTY);
});

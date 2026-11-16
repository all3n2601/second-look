import { assertEquals } from "jsr:@std/assert@1";
import { handleIdentify, MAX_BODY_BYTES, SAFE_UNKNOWN } from "./handler.ts";

const knownIds = new Set(["battery_alkaline", "textile"]);
const good = {
  item_name: "AA batteries",
  kind: "object",
  category_id: "battery_alkaline",
  confidence: 0.9,
  condition: "n/a",
  days_left: null,
  reusable: false,
};

function req(body: unknown, init: RequestInit = {}): Request {
  return new Request("http://localhost/identify", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
    ...init,
  });
}
const okBody = { image_base64: "aGVsbG8=", mime: "image/jpeg" };

Deno.test("413 when body exceeds 1.5 MB", async () => {
  let called = false;
  const callModel = () => { called = true; return Promise.resolve(good); };
  const big = { image_base64: "A".repeat(MAX_BODY_BYTES + 10), mime: "image/jpeg" };
  const res = await handleIdentify(req(big), { callModel, knownIds });
  assertEquals(res.status, 413);
  assertEquals(called, false);
});

Deno.test("413 when content-length header declares an oversized body", async () => {
  const r = new Request("http://localhost/identify", {
    method: "POST",
    headers: { "content-length": String(MAX_BODY_BYTES + 1) },
    body: JSON.stringify(okBody),
  });
  const res = await handleIdentify(r, { callModel: () => Promise.resolve(good), knownIds });
  assertEquals(res.status, 413);
});

Deno.test("400 on bad bodies", async () => {
  const deps = { callModel: () => Promise.resolve(good), knownIds };
  for (const bad of ["not json", "[]", "null", {}, { image_base64: "", mime: "image/jpeg" },
    { image_base64: 5, mime: "image/jpeg" }, { image_base64: "aGk=" },
    { image_base64: "aGk=", mime: "text/html" }, { image_base64: "not base64!!", mime: "image/jpeg" }]) {
    const res = await handleIdentify(req(bad), deps);
    assertEquals(res.status, 400, JSON.stringify(bad));
  }
});

Deno.test("success returns the validated contract", async () => {
  let args: unknown[] = [];
  const callModel = (b: string, m: string, ids: string[]) => {
    args = [b, m, ids.sort()];
    return Promise.resolve(good);
  };
  const res = await handleIdentify(req(okBody), { callModel, knownIds });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), good);
  assertEquals(args, ["aGVsbG8=", "image/jpeg", ["battery_alkaline", "textile"]]);
});

Deno.test("model throws -> safe unknown 200", async () => {
  const callModel = () => Promise.reject(new Error("upstream 529"));
  const res = await handleIdentify(req(okBody), { callModel, knownIds });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), SAFE_UNKNOWN);
});

Deno.test("invalid model output -> safe unknown 200", async () => {
  for (const out of ["just text", null, { ...good, confidence: 3 }, { foo: 1 }]) {
    const res = await handleIdentify(req(okBody), { callModel: () => Promise.resolve(out), knownIds });
    assertEquals(res.status, 200);
    assertEquals(await res.json(), SAFE_UNKNOWN);
  }
});

Deno.test("unknown category id from model -> safe unknown 200", async () => {
  const callModel = () => Promise.resolve({ ...good, category_id: "plutonium" });
  const res = await handleIdentify(req(okBody), { callModel, knownIds });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), SAFE_UNKNOWN);
});

Deno.test("405 for non-POST", async () => {
  let called = false;
  const callModel = () => { called = true; return Promise.resolve(good); };
  for (const method of ["GET", "PUT", "DELETE"]) {
    const res = await handleIdentify(new Request("http://localhost/identify", { method }), { callModel, knownIds });
    assertEquals(res.status, 405, method);
  }
  assertEquals(called, false);
});

Deno.test("kind/category mismatch with an id->kind map -> safe unknown 200", async () => {
  const kinds = new Map([["battery_alkaline", "object"], ["food_packaged", "food"]]);
  const callModel = () => Promise.resolve({ ...good, kind: "hazardous", category_id: "food_packaged" });
  const res = await handleIdentify(req(okBody), { callModel, knownIds: kinds });
  assertEquals(res.status, 200);
  assertEquals(await res.json(), SAFE_UNKNOWN);
  const ok = await handleIdentify(req(okBody), { callModel: () => Promise.resolve(good), knownIds: kinds });
  assertEquals(await ok.json(), good);
});

Deno.test("safe unknown matches the documented shape", () => {
  assertEquals(SAFE_UNKNOWN, {
    item_name: "", kind: "unknown", category_id: "unknown", confidence: 0,
    condition: "n/a", days_left: null, reusable: false,
  });
});

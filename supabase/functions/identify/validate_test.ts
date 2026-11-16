import { assertEquals } from "jsr:@std/assert@1";
import { validateScan } from "./validate.ts";

const known = new Set(["battery_alkaline", "textile", "ewaste_charger_cable"]);

const valid: Record<string, unknown> = {
  item_name: "AA batteries",
  kind: "object",
  category_id: "battery_alkaline",
  confidence: 0.92,
  condition: "n/a",
  days_left: null,
  reusable: false,
};

Deno.test("accepts a valid contract", () => {
  assertEquals(validateScan(valid, known) as unknown, valid);
  const food = { ...valid, kind: "food", category_id: "textile", days_left: 3, condition: "good" };
  assertEquals(validateScan(food, known)?.days_left, 3);
});

Deno.test("rejects category_id not in known ids", () => {
  assertEquals(validateScan({ ...valid, category_id: "made_up_thing" }, known), null);
});

Deno.test("rejects confidence 1.2 and -0.1", () => {
  assertEquals(validateScan({ ...valid, confidence: 1.2 }, known), null);
  assertEquals(validateScan({ ...valid, confidence: -0.1 }, known), null);
  assertEquals(validateScan({ ...valid, confidence: NaN }, known), null);
  assertEquals(validateScan({ ...valid, confidence: "0.9" }, known), null);
  assertEquals(validateScan({ ...valid, confidence: 0 }, known)?.confidence, 0);
  assertEquals(validateScan({ ...valid, confidence: 1 }, known)?.confidence, 1);
});

Deno.test("rejects missing fields and non-object input", () => {
  for (const bad of [null, undefined, "x", 42, [], [valid], true]) {
    assertEquals(validateScan(bad, known), null);
  }
  for (const key of Object.keys(valid)) {
    const copy: Record<string, unknown> = { ...valid };
    delete copy[key];
    assertEquals(validateScan(copy, known), null, `missing ${key}`);
  }
  assertEquals(validateScan({ ...valid, kind: "gadget" }, known), null);
  assertEquals(validateScan({ ...valid, condition: "great" }, known), null);
  assertEquals(validateScan({ ...valid, reusable: "yes" }, known), null);
  assertEquals(validateScan({ ...valid, days_left: -1 }, known), null);
  assertEquals(validateScan({ ...valid, days_left: "3" }, known), null);
  assertEquals(validateScan({ ...valid, item_name: 5 }, known), null);
});

Deno.test("accepts category_id 'unknown' with kind 'unknown'", () => {
  const unk: Record<string, unknown> = { ...valid, item_name: "", kind: "unknown", category_id: "unknown", confidence: 0.2, condition: "n/a" };
  assertEquals(validateScan(unk, known) as unknown, unk);
});

Deno.test("rejects non-integer days_left", () => {
  assertEquals(validateScan({ ...valid, kind: "food", days_left: 2.5 }, known), null);
  assertEquals(validateScan({ ...valid, days_left: 0 }, known)?.days_left, 0);
});

Deno.test("days_left above 365 is off-contract (matches recipes): null", () => {
  assertEquals(validateScan({ ...valid, kind: "food", days_left: 365 }, known)?.days_left, 365);
  assertEquals(validateScan({ ...valid, kind: "food", days_left: 366 }, known), null);
  assertEquals(validateScan({ ...valid, kind: "food", days_left: 1e9 }, known), null);
});

const kinds = new Map([
  ["battery_alkaline", "object"],
  ["battery_lithium", "hazardous"],
  ["food_packaged", "food"],
]);

Deno.test("with an id->kind map, kind must equal the rule's kind", () => {
  assertEquals(validateScan(valid, kinds) as unknown, valid);
  // hazardous kind + food category, and food kind + hazardous category
  assertEquals(validateScan({ ...valid, kind: "hazardous", category_id: "food_packaged" }, kinds), null);
  assertEquals(validateScan({ ...valid, kind: "food", category_id: "battery_lithium" }, kinds), null);
  // kind "unknown" with a real category is a mismatch too
  assertEquals(validateScan({ ...valid, kind: "unknown" }, kinds), null);
});

Deno.test("category 'unknown' requires kind 'unknown'", () => {
  assertEquals(validateScan({ ...valid, kind: "food", category_id: "unknown" }, known), null);
  assertEquals(validateScan({ ...valid, kind: "hazardous", category_id: "unknown" }, kinds), null);
});

Deno.test("item_name is trimmed and capped at 80 characters", () => {
  const long = "x".repeat(200);
  assertEquals(validateScan({ ...valid, item_name: `  ${long}  ` }, known)?.item_name, "x".repeat(80));
  assertEquals(validateScan({ ...valid, item_name: "  AA batteries  " }, known)?.item_name, "AA batteries");
});

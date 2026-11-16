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

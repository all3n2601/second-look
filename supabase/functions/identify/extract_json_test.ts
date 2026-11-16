import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { extractJson } from "./extract_json.ts";

Deno.test("parses bare JSON", () => {
  assertEquals(extractJson('{"a":1}'), { a: 1 });
});

Deno.test("strips a markdown code fence", () => {
  assertEquals(extractJson('```json\n{"a":1,"b":null}\n```'), { a: 1, b: null });
  assertEquals(extractJson('```\n{"a":2}\n```'), { a: 2 });
});

Deno.test("finds JSON inside surrounding prose", () => {
  assertEquals(extractJson('Sure! Here you go: {"a":{"b":3}} Hope that helps.'), { a: { b: 3 } });
});

Deno.test("throws when there is no JSON object", () => {
  assertThrows(() => extractJson("I cannot identify this."));
  assertThrows(() => extractJson(""));
  assertThrows(() => extractJson("{not valid json}"));
});

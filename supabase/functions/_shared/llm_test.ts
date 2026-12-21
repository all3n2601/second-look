import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { completionText } from "./llm.ts";

Deno.test("completionText reads the first choice message", () => {
  assertEquals(completionText({ choices: [{ message: { content: '{"a":1}' } }] }), '{"a":1}');
});

Deno.test("completionText throws on a body without text", () => {
  assertThrows(() => completionText({}));
  assertThrows(() => completionText({ choices: [] }));
  assertThrows(() => completionText({ choices: [{ message: { content: null } }] }));
});

import { assertEquals } from "jsr:@std/assert@1";
import { MAX_STEP, MAX_TITLE, validateRecipes } from "./validate.ts";

const r = (title: string, steps: unknown[] = ["Mash it.", "Bake it."]) => ({ title, steps });

Deno.test("valid output passes through, trimmed", () => {
  const out = validateRecipes({ recipes: [r(" Banana bread "), r("French toast", [" Dip. ", "Fry."])] });
  assertEquals(out, [
    { title: "Banana bread", steps: ["Mash it.", "Bake it."] },
    { title: "French toast", steps: ["Dip.", "Fry."] },
  ]);
});

Deno.test("caps at 3 recipes", () => {
  const out = validateRecipes({ recipes: [r("a"), r("b"), r("c"), r("d"), r("e")] });
  assertEquals(out.map((x) => x.title), ["a", "b", "c"]);
});

Deno.test("non-objects and missing recipes give []", () => {
  for (const bad of [null, undefined, 5, "x", [], {}, { recipes: "no" }, { recipes: {} }]) {
    assertEquals(validateRecipes(bad), [], JSON.stringify(bad));
  }
});

Deno.test("invalid recipes are dropped, valid ones kept", () => {
  const out = validateRecipes({
    recipes: [
      r(""),
      r("   "),
      r("x".repeat(MAX_TITLE + 1)),
      r("One step", ["only one"]),
      r("Long step", ["ok", "y".repeat(MAX_STEP + 1)]),
      r("Empty step", ["ok", "  "]),
      r("Non-string step", ["ok", 5]),
      { title: 7, steps: ["a", "b"] },
      { title: "No steps" },
      { title: "Steps not array", steps: "a, b" },
      null,
      "string",
      r("Good one"),
      r("Good two"),
    ],
  });
  assertEquals(out.map((x) => x.title), ["Good one", "Good two"]);
});

Deno.test("limits are looser than the prompt: title 80, step 240", () => {
  assertEquals(MAX_TITLE, 80);
  assertEquals(MAX_STEP, 240);
});

Deno.test("more than 6 steps are cut to the first 6, not dropped", () => {
  const out = validateRecipes({
    recipes: [r("Seven steps", ["1", "2", "3", "4", "5", "6", "7", "8"]), r("B")],
  });
  assertEquals(out.length, 2);
  assertEquals(out[0].steps, ["1", "2", "3", "4", "5", "6"]);
});

Deno.test("a sliced-off step is not validated, but kept steps still are", () => {
  const out = validateRecipes({
    recipes: [
      r("Bad tail ignored", ["1", "2", "3", "4", "5", "6", 7]),
      r("Bad kept step", ["1", "2", "3", "4", "5", "z".repeat(MAX_STEP + 1), "7"]),
      r("B"),
    ],
  });
  assertEquals(out.map((x) => x.title), ["Bad tail ignored", "B"]);
});

Deno.test("boundary lengths and step counts are accepted", () => {
  const out = validateRecipes({
    recipes: [
      r("t".repeat(MAX_TITLE), ["s".repeat(MAX_STEP), "b"]),
      r("six", ["1", "2", "3", "4", "5", "6"]),
    ],
  });
  assertEquals(out.length, 2);
});

Deno.test("fewer than 2 valid recipes gives []", () => {
  assertEquals(validateRecipes({ recipes: [r("Only one")] }), []);
  assertEquals(validateRecipes({ recipes: [r("Good"), r("")] }), []);
});

Deno.test("extra keys are stripped", () => {
  const out = validateRecipes({
    recipes: [{ title: "A", steps: ["1", "2"], url: "http://x", calories: 5 }, r("B")],
  });
  assertEquals(Object.keys(out[0]).sort(), ["steps", "title"]);
});

Deno.test("whitespace inside titles and steps is collapsed", () => {
  const out = validateRecipes({ recipes: [r("Banana\n\n  bread", ["Mash\tit.", "Bake."]), r("B")] });
  assertEquals(out[0], { title: "Banana bread", steps: ["Mash it.", "Bake."] });
});

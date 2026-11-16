// Validates the model's recipe JSON. Pure and I/O free. A recipe is kept only
// if it fully conforms (a recipe with a bad step is dropped whole rather than
// patched, so steps are never silently missing from the middle). Anything off
// contract yields [], which the client shows as a plain tip.

export interface Recipe {
  title: string;
  steps: string[];
}

export const MAX_RECIPES = 3;
export const MIN_RECIPES = 2;
// Looser than the prompt (60 / 160) so a model that runs slightly long is not
// punished with an empty result.
export const MAX_TITLE = 80;
export const MAX_STEP = 240;
export const MIN_STEPS = 2;
export const MAX_STEPS = 6;

const clean = (s: string): string => s.replace(/\s+/g, " ").trim();

function validateRecipe(raw: unknown): Recipe | null {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return null;
  const r = raw as Record<string, unknown>;
  if (typeof r.title !== "string") return null;
  const title = clean(r.title);
  if (title.length === 0 || title.length > MAX_TITLE) return null;
  if (!Array.isArray(r.steps)) return null;
  if (r.steps.length < MIN_STEPS) return null;
  const steps: string[] = [];
  // More than MAX_STEPS: keep the first MAX_STEPS rather than drop the recipe.
  for (const s of r.steps.slice(0, MAX_STEPS)) {
    if (typeof s !== "string") return null;
    const step = clean(s);
    if (step.length === 0 || step.length > MAX_STEP) return null;
    steps.push(step);
  }
  return { title, steps };
}

/** Returns 2 to 3 valid recipes, or [] when fewer than 2 are valid. */
export function validateRecipes(raw: unknown): Recipe[] {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return [];
  const list = (raw as Record<string, unknown>).recipes;
  if (!Array.isArray(list)) return [];
  const out: Recipe[] = [];
  for (const item of list) {
    const recipe = validateRecipe(item);
    if (recipe) out.push(recipe);
    if (out.length === MAX_RECIPES) break;
  }
  return out.length >= MIN_RECIPES ? out : [];
}

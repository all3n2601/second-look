// Validates the model's JSON against the LLM output contract in the design spec.
// Pure and I/O free. Anything off-contract returns null; the caller then falls
// back to the safe "unknown" response so the app opens its manual picker.

export type ScanKind = "food" | "object" | "hazardous" | "unknown";
export type ScanCondition = "good" | "fair" | "poor" | "n/a";

export interface ScanContract {
  item_name: string;
  kind: ScanKind;
  category_id: string;
  confidence: number;
  condition: ScanCondition;
  days_left: number | null;
  reusable: boolean;
}

const KINDS: readonly string[] = ["food", "object", "hazardous", "unknown"];
const CONDITIONS: readonly string[] = ["good", "fair", "poor", "n/a"];

export const MAX_ITEM_NAME = 80;

/** Same bound as the recipes function: a larger value is off-contract. */
export const MAX_DAYS_LEFT = 365;

/**
 * `knownIds` is either a plain Set of valid category ids, or (as index.ts passes)
 * a Map of category id -> rule kind. With a Map, the model's `kind` must equal
 * the rule's kind, so a model cannot label a hazardous category as food.
 * Category "unknown" is accepted only together with kind "unknown".
 */
export function validateScan(
  raw: unknown,
  knownIds: ReadonlySet<string> | ReadonlyMap<string, string>,
): ScanContract | null {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return null;
  const r = raw as Record<string, unknown>;

  if (typeof r.item_name !== "string") return null;
  if (typeof r.kind !== "string" || !KINDS.includes(r.kind)) return null;
  if (typeof r.category_id !== "string") return null;
  if (r.category_id === "unknown") {
    if (r.kind !== "unknown") return null;
  } else {
    if (!knownIds.has(r.category_id)) return null;
    if (knownIds instanceof Map && knownIds.get(r.category_id) !== r.kind) return null;
  }
  if (typeof r.confidence !== "number" || !Number.isFinite(r.confidence)) return null;
  if (r.confidence < 0 || r.confidence > 1) return null;
  if (typeof r.condition !== "string" || !CONDITIONS.includes(r.condition)) return null;
  if (r.days_left !== null) {
    if (typeof r.days_left !== "number" || !Number.isInteger(r.days_left) || r.days_left < 0 || r.days_left > MAX_DAYS_LEFT) {
      return null;
    }
  }
  if (typeof r.reusable !== "boolean") return null;

  return {
    item_name: r.item_name.trim().slice(0, MAX_ITEM_NAME),
    kind: r.kind as ScanKind,
    category_id: r.category_id,
    confidence: r.confidence,
    condition: r.condition as ScanCondition,
    days_left: r.days_left as number | null,
    reusable: r.reusable,
  };
}

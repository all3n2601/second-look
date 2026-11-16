// Thin edge wiring: loads the shared rules for the id list, calls Anthropic,
// and delegates everything else to handleIdentify. The model only identifies;
// disposal rules never come from it.
import rules from "../_shared/disposal_rules.json" with { type: "json" };
import { handleIdentify } from "./handler.ts";

const MODEL = "claude-haiku-5-5";

interface RuleRef {
  id: string;
  kind: string;
}
const ruleList = (rules as { rules: RuleRef[] }).rules;
const knownIds = new Set(ruleList.map((r) => r.id));

function buildPrompt(categoryIds: string[]): string {
  const kindById = new Map(ruleList.map((r) => [r.id, r.kind]));
  const lines = categoryIds.map((id) => `- ${id} (kind: ${kindById.get(id) ?? "object"})`).join("\n");
  return [
    "You identify a single household item from a photo for a waste-diversion app.",
    "Reply with ONLY one JSON object, no prose, no markdown fences, with exactly these keys:",
    '{"item_name": string, "kind": "food"|"object"|"hazardous"|"unknown", "category_id": string, "confidence": number 0..1, "condition": "good"|"fair"|"poor"|"n/a", "days_left": number|null, "reusable": boolean}',
    "category_id MUST be exactly one of these ids, or \"unknown\" if none fits or you are unsure:",
    lines,
    "Use the kind shown next to the chosen id. If unsure, use kind \"unknown\", category_id \"unknown\" and a low confidence.",
    "days_left is only for food (estimated whole days until it is no longer good), otherwise null.",
    "condition is \"n/a\" for hazardous items and food. reusable is true only if someone else could use the item as is.",
    "Never give disposal instructions. Never guess silently: lower confidence when unsure.",
  ].join("\n");
}

function extractJson(text: string): unknown {
  const trimmed = text.trim().replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/, "");
  const start = trimmed.indexOf("{");
  const end = trimmed.lastIndexOf("}");
  if (start < 0 || end <= start) throw new Error("no JSON object in model output");
  return JSON.parse(trimmed.slice(start, end + 1));
}

async function callModel(imageBase64: string, mime: string, categoryIds: string[]): Promise<unknown> {
  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  if (!apiKey) throw new Error("ANTHROPIC_API_KEY is not set");
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    signal: AbortSignal.timeout(20_000),
    headers: {
      "content-type": "application/json",
      "x-api-key": apiKey,
      "anthropic-version": "2023-06-01",
    },
    body: JSON.stringify({
      model: MODEL,
      max_tokens: 300,
      system: buildPrompt(categoryIds),
      messages: [{
        role: "user",
        content: [
          { type: "image", source: { type: "base64", media_type: mime, data: imageBase64 } },
          { type: "text", text: "Identify the item. JSON only." },
        ],
      }],
    }),
  });
  if (!res.ok) throw new Error(`anthropic ${res.status}`);
  const data = await res.json();
  const text = (data.content ?? []).find((b: { type: string }) => b.type === "text")?.text;
  if (typeof text !== "string") throw new Error("no text block in model response");
  return extractJson(text);
}

Deno.serve((req) => handleIdentify(req, { callModel, knownIds }));

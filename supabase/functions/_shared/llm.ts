// The one place the edge functions talk to a model: an OpenAI-compatible
// chat-completions endpoint (our hosted 9router). Base URL, key and model are
// function secrets, so none of them ship in the app binary.
import { extractJson } from "./extract_json.ts";

const DEFAULT_MODEL = "cc/claude-haiku-4-5-20251001";

export type UserContent =
  | string
  | Array<
    | { type: "text"; text: string }
    | { type: "image_url"; image_url: { url: string } }
  >;

/** Pulls the assistant text out of a chat-completions body, or throws. */
export function completionText(data: unknown): string {
  const text = (data as { choices?: Array<{ message?: { content?: unknown } }> })
    ?.choices?.[0]?.message?.content;
  if (typeof text !== "string") throw new Error("no text in model response");
  return text;
}

export async function chatJson(opts: {
  system: string;
  user: UserContent;
  maxTokens: number;
}): Promise<unknown> {
  const baseUrl = Deno.env.get("ROUTER_BASE_URL");
  const apiKey = Deno.env.get("ROUTER_API_KEY");
  if (!baseUrl) throw new Error("ROUTER_BASE_URL is not set");
  if (!apiKey) throw new Error("ROUTER_API_KEY is not set");
  const res = await fetch(`${baseUrl.replace(/\/+$/, "")}/chat/completions`, {
    method: "POST",
    signal: AbortSignal.timeout(20_000),
    headers: {
      "content-type": "application/json",
      "authorization": `Bearer ${apiKey}`,
    },
    body: JSON.stringify({
      model: Deno.env.get("ROUTER_MODEL") ?? DEFAULT_MODEL,
      max_tokens: opts.maxTokens,
      stream: false,
      messages: [
        { role: "system", content: opts.system },
        { role: "user", content: opts.user },
      ],
    }),
  });
  if (!res.ok) throw new Error(`model router ${res.status}`);
  return extractJson(completionText(await res.json()));
}

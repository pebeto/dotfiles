import { StringEnum } from "@earendil-works/pi-ai";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

// web_search through the local SearXNG (searxng.service). DuckDuckGo answers this
// machine with a bot challenge, so its MCP server only fetches pages now.
const SEARXNG = process.env.SEARXNG_URL ?? "http://127.0.0.1:8888";

interface Result {
	title?: string;
	url?: string;
	content?: string;
	publishedDate?: string;
}

export default function (pi: ExtensionAPI) {
	pi.registerTool({
		name: "web_search",
		label: "Web search",
		description:
			"Search the web. Returns titles, URLs and snippets; read a page in full with mcp__duckduckgo__fetch_content.",
		promptSnippet: "Search the web for current facts, releases, docs and news",
		promptGuidelines: [
			"Use web_search for anything current or that you aren't sure of, then read the most relevant pages with mcp__duckduckgo__fetch_content before answering.",
		],
		parameters: Type.Object({
			query: Type.String({ description: "What to search for" }),
			count: Type.Optional(Type.Integer({ minimum: 1, maximum: 20, description: "How many results, 8 by default" })),
			time_range: Type.Optional(StringEnum(["day", "month", "year"] as const, { description: "Only results from this recent period" })),
		}),

		async execute(_toolCallId, params, signal) {
			const url = new URL("/search", SEARXNG);
			url.searchParams.set("q", params.query);
			url.searchParams.set("format", "json");
			if (params.time_range) url.searchParams.set("time_range", params.time_range);

			let data: { results?: Result[]; unresponsive_engines?: unknown[] };
			try {
				const res = await fetch(url, { signal: AbortSignal.any([signal ?? new AbortController().signal, AbortSignal.timeout(20_000)]) });
				if (!res.ok) throw new Error(`HTTP ${res.status}`);
				data = await res.json();
			} catch (err) {
				throw new Error(`SearXNG at ${SEARXNG} didn't answer (${(err as Error).message}). Is searxng.service running?`);
			}

			const results = (data.results ?? []).slice(0, params.count ?? 8);
			if (results.length === 0) {
				const down = (data.unresponsive_engines ?? []).map(String).join(", ");
				return { content: [{ type: "text", text: `No results.${down ? ` Unresponsive engines: ${down}` : ""}` }], details: { count: 0 } };
			}
			const text = results
				.map((r, i) => {
					const date = r.publishedDate ? ` (${r.publishedDate.slice(0, 10)})` : "";
					return `${i + 1}. ${r.title ?? "(no title)"}${date}\n   ${r.url ?? ""}\n   ${(r.content ?? "").replace(/\s+/g, " ").trim()}`;
				})
				.join("\n\n");
			return { content: [{ type: "text", text }], details: { count: results.length } };
		},
	});
}

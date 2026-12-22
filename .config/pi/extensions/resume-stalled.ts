import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// A turn can end with nothing but thinking: no answer and no tool call. With Glimmer on
// vLLM that happens when the server drops a tool call it failed to parse while streaming,
// and pi then stops as if the model were done. A real final answer always has text, so
// this asks the model to carry on, at most twice in a row.
const LIMIT = 2;

const NUDGE = "Your last turn ended without a reply or a tool call, so nothing ran. Continue from where you stopped.";

interface Part {
	type?: string;
	text?: string;
}

export function stalled(message: unknown): boolean {
	const m = message as { role?: string; stopReason?: string; content?: unknown };
	if (m?.role !== "assistant" || m.stopReason !== "stop") return false;
	const parts = Array.isArray(m.content) ? (m.content as Part[]) : [];
	return !parts.some((p) => (p.type === "text" && p.text?.trim()) || p.type === "toolCall");
}

export default function (pi: ExtensionAPI) {
	let nudges = 0;

	pi.on("agent_before_settle", async (event) => {
		if (event.outcome !== "completed") return;
		const last = [...event.context.contextMessages].reverse().find((m) => (m as { role?: string }).role === "assistant");
		if (!stalled(last) || nudges >= LIMIT) {
			nudges = 0;
			return;
		}
		nudges++;
		return {
			entries: [...event.entries, { type: "custom_message", customType: "resume-stalled", content: NUDGE, display: true }],
			continue: true,
		};
	});
}

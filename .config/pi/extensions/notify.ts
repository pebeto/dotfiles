import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { execFile } from "node:child_process";
import { basename } from "node:path";

// Desktop notification when a run finishes or an extension asks a question (plan mode's
// "what next?"). It sends OSC 777, which Ghostty turns into a notification even while its
// window has focus, so on sway it first checks that you aren't looking at this session.

// Model text goes inside an escape sequence, so control characters and the separator are
// stripped first.
function clean(text: string, max: number): string {
	const flat = text
		.replace(/[\x00-\x1f\x7f-\x9f]+/g, " ")
		.replace(/[*_`#>]+/g, "")
		.replace(/;/g, ",")
		.replace(/\s+/g, " ")
		.trim();
	return flat.length > max ? `${flat.slice(0, max - 1)}…` : flat;
}

function lastAssistantText(messages: unknown[]): string | undefined {
	for (let i = messages.length - 1; i >= 0; i--) {
		const m = messages[i] as { role?: string; content?: unknown };
		if (m?.role !== "assistant") continue;
		const parts = Array.isArray(m.content) ? m.content : [{ type: "text", text: m.content }];
		const text = parts
			.filter((p: { type?: string; text?: unknown }) => p?.type === "text" && typeof p.text === "string")
			.map((p: { text: string }) => p.text)
			.join("\n")
			.split("\n")
			.find((line: string) => line.trim());
		if (text) return text;
	}
	return undefined;
}

// Whether sway's focused window is a terminal showing this session. Every Ghostty window
// shares one process, so the title tells them apart: pi sets it to "π - <dir>", or
// "π - <session> - <dir>" for a named session.
function watched(cwd: string): Promise<boolean> {
	if (!process.env.SWAYSOCK) return Promise.resolve(false);
	const dir = basename(cwd);
	return new Promise((resolve) => {
		execFile("swaymsg", ["-t", "get_tree", "-r"], { timeout: 2000, maxBuffer: 8 << 20 }, (err, out) => {
			if (err) return resolve(false);
			try {
				const stack = [JSON.parse(out)];
				while (stack.length) {
					const node = stack.pop();
					if (node.focused) {
						const title: string = node.name ?? "";
						return resolve(title === `π - ${dir}` || (title.startsWith("π - ") && title.endsWith(` - ${dir}`)));
					}
					stack.push(...(node.nodes ?? []), ...(node.floating_nodes ?? []));
				}
			} catch {}
			resolve(false);
		});
	});
}

export default function (pi: ExtensionAPI) {
	let summary: string | undefined;

	const notify = async (cwd: string, body: string) => {
		if (await watched(cwd)) return;
		process.stdout.write(`\x1b]777;notify;${clean(`pi · ${basename(cwd)}`, 60)};${clean(body, 140)}\x1b\\`);
	};

	pi.on("agent_end", async (event) => {
		summary = lastAssistantText(event.messages ?? []) ?? summary;
	});

	pi.on("agent_settled", async (event, ctx) => {
		if (ctx.mode !== "tui" || event.aborted) return;
		const body = summary ?? "Ready for input";
		summary = undefined;
		await notify(ctx.cwd, body);
	});

	pi.on("ui_prompt_start", async (event, ctx) => {
		if (ctx.mode !== "tui") return;
		await notify(ctx.cwd, event.title ? `Waiting: ${event.title}` : "Waiting for your answer");
	});
}

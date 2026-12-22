import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// The instructions every agent shares, ~/.agents/AGENTS.md, ahead of pi's own AGENTS.md, and
// the project skills Claude Code keeps in .claude/skills folders. Global skills reach pi
// through ~/.agents/skills (.config/llm/agent-skills.sh). The eval sets PI_NO_SHARED so
// pi's AGENTS.md stays its only prompt.

export function projectSkillDirs(cwd: string, home = homedir()): string[] {
	const dirs: string[] = [];
	for (let dir = cwd; ; dir = dirname(dir)) {
		const skills = join(dir, ".claude", "skills");
		// ~/.claude/skills holds Claude's global skills, which agent-skills.sh filters.
		if (dir !== home && existsSync(skills)) dirs.push(skills);
		if (dirname(dir) === dir) return dirs;
	}
}

export default function (pi: ExtensionAPI) {
	if (process.env.PI_NO_SHARED) return;
	const shared = join(homedir(), ".agents", "AGENTS.md");

	pi.on("before_agent_start", async (event) => {
		if (!existsSync(shared)) return;
		const files = event.systemPromptOptions.contextFiles;
		if (files.some((f) => f.path === shared)) return;
		files.unshift({ path: shared, content: readFileSync(shared, "utf8") });
	});

	pi.on("resources_discover", async (event) => ({ skillPaths: projectSkillDirs(event.cwd) }));
}

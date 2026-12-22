import { afterAll, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { projectSkillDirs } from "../extensions/shared.ts";

const root = mkdtempSync(join(tmpdir(), "claude-skills-"));
const home = join(root, "home");
const repo = join(home, "git", "site");
const sub = join(repo, "src", "pages");
mkdirSync(join(home, ".claude", "skills"), { recursive: true });
mkdirSync(join(repo, ".claude", "skills"), { recursive: true });
mkdirSync(join(repo, "src", ".claude", "skills"), { recursive: true });
mkdirSync(sub, { recursive: true });
afterAll(() => rmSync(root, { recursive: true }));

describe("projectSkillDirs", () => {
	test("finds .claude/skills from the cwd up, nearest first", () => {
		expect(projectSkillDirs(sub, home)).toEqual([join(repo, "src", ".claude", "skills"), join(repo, ".claude", "skills")]);
	});
	test("leaves out the global ~/.claude/skills", () => {
		expect(projectSkillDirs(home, home)).toEqual([]);
	});
	test("returns nothing where no project has skills", () => {
		expect(projectSkillDirs(join(root, "elsewhere"), home)).toEqual([]);
	});
});

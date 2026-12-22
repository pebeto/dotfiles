import { describe, expect, test } from "bun:test";
import { stalled } from "../extensions/resume-stalled.ts";

const assistant = (stopReason: string, content: unknown[]) => ({ role: "assistant", stopReason, content });

describe("stalled", () => {
	test("a turn with only thinking is stalled", () => {
		expect(stalled(assistant("stop", [{ type: "thinking", thinking: "Add it to the other loops too." }]))).toBe(true);
	});
	test("an empty turn is stalled", () => {
		expect(stalled(assistant("stop", []))).toBe(true);
		expect(stalled(assistant("stop", [{ type: "text", text: "   " }]))).toBe(true);
	});
	test("a final answer is not stalled", () => {
		expect(stalled(assistant("stop", [{ type: "thinking", thinking: "done" }, { type: "text", text: "All 24 months match." }]))).toBe(false);
	});
	test("a tool call is not stalled", () => {
		expect(stalled(assistant("toolUse", [{ type: "toolCall", name: "bash", arguments: {} }]))).toBe(false);
		expect(stalled(assistant("stop", [{ type: "toolCall", name: "bash", arguments: {} }]))).toBe(false);
	});
	test("aborted, errored and truncated turns are left to pi", () => {
		expect(stalled(assistant("aborted", []))).toBe(false);
		expect(stalled(assistant("error", []))).toBe(false);
		expect(stalled(assistant("length", [{ type: "thinking", thinking: "..." }]))).toBe(false);
	});
	test("other messages are not stalled", () => {
		expect(stalled({ role: "user", content: [] })).toBe(false);
		expect(stalled(undefined)).toBe(false);
	});
});

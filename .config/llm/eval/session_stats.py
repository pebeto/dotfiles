"""Turn, tool and token counts for one run: a pi or omp session file (both write the same
format), or the JSON event log of `opencode run --format json`."""
import json
import sys

turns = tools = thinking = out_tokens = last_input = 0
for line in open(sys.argv[1]):
    try:
        entry = json.loads(line)
    except json.JSONDecodeError:
        continue
    if not isinstance(entry, dict):
        continue
    part = entry.get("part") or {}
    if entry.get("type") == "tool_use":
        tools += 1
        continue
    if entry.get("type") == "step_finish":
        # opencode counts reasoning apart from output; vLLM's completion count, which pi
        # and omp report, includes it.
        tokens = part.get("tokens") or {}
        turns += 1
        thinking += (tokens.get("reasoning") or 0) > 0
        out_tokens += (tokens.get("output") or 0) + (tokens.get("reasoning") or 0)
        last_input = (tokens.get("input") or 0) + ((tokens.get("cache") or {}).get("read") or 0) or last_input
        continue
    message = entry.get("message") or {}
    if message.get("role") != "assistant":
        continue
    turns += 1
    parts = message.get("content")
    if not isinstance(parts, list):
        parts = []
    tools += sum(p.get("type") == "toolCall" for p in parts)
    thinking += sum(p.get("type") == "thinking" for p in parts)
    usage = message.get("usage") or {}
    out_tokens += usage.get("output", 0)
    last_input = usage.get("input", 0) or last_input
print(f"turns={turns} tools={tools} thinking_blocks={thinking} out_tokens={out_tokens} last_input={last_input}")

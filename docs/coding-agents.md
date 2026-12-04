# Coding agents

[pi](https://github.com/earendil-works/pi) is the one I use day to day, with [omp](https://github.com/can1357/oh-my-pi) and opencode as fallbacks. All three talk to the local server on port 8000 ([llm.md](llm.md)), which serves one model at a time.

## pi

`.config/pi/` has five entries. `install.sh` links them into `~/.pi/agent/`, where pi also keeps its install, auth store and sessions.

| File | Contents |
|------|----------|
| `models.json` | The `vllm` provider at `localhost:8000/v1` and its models. `qwen4-35b-a3b` maps pi's thinking levels onto the only `reasoning_effort` values its tokenizer accepts: `minimal` and `low` become `low`, `medium` becomes `high`, `high` becomes `xhigh`, and `off` stays `off`. It samples at temperature 1.0, top-p 0.95 and top-k 20, Qwen's settings for thinking mode. gpt-oss takes `reasoning_effort` directly. |
| `settings.json` | Starts on `vllm/qwen4-35b-a3b` at pi's default medium thinking and limits model selection to the `vllm` models. No cloud provider is signed in. pi writes `lastChangelogVersion` here after an update, so that change can show up in the repo. |
| `mcp.json` | context7 for current library documentation, and page fetching through `duckduckgo-mcp-server`, which needs no API key and is pinned so `uvx` doesn't update it on its own. Its search tool is hidden, because DuckDuckGo answers this machine with a bot challenge; `web_search` below replaces it. Both servers are declared directly, since pi's default `codemode` exposure would have the model call them from scripts. |
| `AGENTS.md` | Instructions for the local model, loaded in every directory. |
| `extensions/bash-timeout.ts` | Gives every `bash` call a 300-second timeout unless the model sets its own. |
| `extensions/guard.ts` | Blocks the model's commands that change git state (`uv init` without `--vcs none` and deleting a `.git` directory count too), `sudo`, `pkill`/`killall` and killing by looked-up name, `rm` on variable or overly broad paths, and stopping or removing Docker containers, images, volumes or compose stacks or the `llm-*` units. The model gets the reason back and tells me what to run. |
| `extensions/websearch.ts` | The `web_search` tool, which queries the local SearXNG and returns titles, URLs and snippets, optionally limited to the last day, month or year. |
| `extensions/notify.ts` | Sends a desktop notification with the first line of the answer when a run finishes, and another when an extension waits on a question such as plan mode's "what next?". It uses the OSC 777 escape sequence, which Ghostty turns into a notification. Ghostty does that even for the focused window, so on sway the extension first asks sway which window has focus and skips it when that's a terminal titled with this session (pi sets `π - <dir>`). Nothing is sent in print or RPC mode. |
| `extensions/plan-mode/` | pi's plan-mode example: `/plan` or `Ctrl+Alt+P` makes the session read-only and raises thinking to high, and leaving it or executing the plan sets it back to medium. |

On five coding tasks with hidden tests it finished about twice as fast as omp running the same model, and ended with about half the context: its base prompt is 4.7k tokens with context7 and web search included, against omp's 6.9k. It starts with four tools (read, bash, edit and write). `defaultTools` can add grep, find and ls, and subagents or web search come as extensions or packages when they're needed.

`AGENTS.md` is not a copy of `~/.claude/CLAUDE.md`. That file is written for Claude Code, and with it the model stopped as soon as the provided tests passed, failing a spec-driven task in 4 runs out of 6. The local version keeps the rules about scope, git, code and machine safety, drops the Claude-only parts, and tells the model to treat the spec as the source of truth and to cover what the tests don't with throwaway checks: boundaries, wrap-around, invalid input, and a brute-force version to compare against when one is easy to write. In 16 paired runs on that task this wording passed 14 times, against 7 for a vaguer "check the spec and its edge cases", at a median of 36 seconds per run instead of 19. omp passed it 6 times out of 6. Qwen4 at medium thinking passes it 4 times out of 6, and both failures are runs that skip the brute-force check.

SearXNG runs in Docker as `searxng.service`, a systemd user unit, on `localhost:8888` only, with the settings in `.config/searxng/settings.yml`. It aggregates several engines and needs no account or key, and omp searches through it too. `install.sh` links the unit but doesn't start it, so on a new machine run `systemctl --user enable --now searxng` once. Without it, `web_search` fails with a message saying so, and page fetching still works.

pi's `bash` tool waits forever when the model gives no timeout, and a test run stuck in a loop once hung a session for 20 minutes. The extension's 300 seconds matches omp's default.

pi has no permission system, so `guard.ts` is what enforces the git and machine-safety rules from `AGENTS.md`. It splits a command line the way the shell would: quoted text, comments and heredoc bodies are data, while `$(...)`, backticks, `bash -c`, `eval`, `find -exec` and wrappers such as `timeout` or `xargs` are checked as commands. Replayed over the 1,541 bash commands in my pi and omp sessions, it blocked 52, all real violations, and none that only mentioned a command in a string or a heredoc. It is still a guardrail rather than a sandbox, and my own `!` commands are not checked. `bun test ./.config/pi/tests/guard.test.ts` runs its tests; bun skips dot directories unless the path starts with `./`.

To start a session in plan mode, write `pi --plan=true` or put `--plan` after the prompt: pi reads the word after a bare `--plan` as its value, so `pi -p --plan "prompt"` runs with no prompt and exits silently.

## Comparing harnesses and models

`.config/llm/eval/` holds the five coding tasks behind the numbers above. `run.sh <pi|omp|opencode> <provider/model> <task> [rep] [extra args]` runs one task through a harness against the running server, then grades it on the task's tests plus hidden cases, so editing the tests or satisfying only the visible ones fails. It prints one line per run, and `summarize.py` turns a file of them into pass rates, times and token counts. pi and omp each get an agent directory under `~/.cache/llm-eval` linked to their real config, so eval sessions stay out of the normal history, and opencode's runs are archived. All three get pi's `AGENTS.md` as their only global instructions: omp and opencode would otherwise also load `~/.claude/CLAUDE.md`, and a difference in results would come from the prompt instead of the harness. To try a different `AGENTS.md`, point `EVAL_AGENTS_MD` at it and set `EVAL_TAG` to a short name, which keeps that variant's runs and sessions apart.

```sh
for rep in 1 2 3; do ~/.config/llm/eval/run.sh pi vllm/qwen4-35b-a3b cron $rep; done | tee runs.txt
python3 ~/.config/llm/eval/summarize.py runs.txt
```

The tasks are small Python projects: two bug fixes, one feature, and two harder ones, a cron calculator built from a spec and an interpreter with four planted bugs. Only the hard ones separate setups, and results vary from run to run, so compare at least six runs per task.

## omp (oh-my-pi)

The first fallback, with subagents, LSP, web search and many more tools built in. `.config/omp/` has four files. `install.sh` links them into `~/.omp/agent/`, since omp keeps its auth and session state there instead of under XDG.

| File | Contents |
|------|----------|
| `models.yml` | The `vllm` provider at `localhost:8000/v1` with `auth: none`, Qwen4 and gpt-oss with their real context windows, and each model's sampling settings in `compat.extraBody`, since there's no dedicated field for them. omp only passes the thinking effort into Qwen's chat template for ids shaped like `qwen3.8`, so Qwen4 sets `qwenTemplateReasoningEffort` itself, with a `reasoningEffortMap` that turns omp's levels into the four values its tokenizer accepts. It's called `vllm` because omp v18 reserves `local` for its own on-device models. |
| `config.yml` | `modelRoles`: every role uses `qwen4-35b-a3b`, with a thinking level after the colon: `plan` and `slow` at `high`, `smol`, `commit` and `tiny` at `low`, and the rest at omp's default. `searxng.endpoint` and `providers.webSearchOrder` send its web search to the local SearXNG first; when that's down, omp falls back to its built-in providers. omp rewrites this file, so it has no comments. |
| `lsp.json` | Only Julia. |
| `mcp.json` | context7 and Hugging Face's MCP server, which authenticates with `HUGGING_FACE_HUB_TOKEN` from the environment. |

The files are small because omp finds most things on its own:

- Besides its own `mcp.json`, it reads the MCP servers in `~/.config/opencode/opencode.json`, so it also gets `serena` from there.
- It loads skills from `~/.claude/skills`, the same library Claude Code uses. It only looks one level deep, so a nested collection of skills has to be added to `skills.customDirectories`.
- It has built-in LSP setups for clangd, pyright and typescript-language-server, found through root markers and `$PATH`. Julia is the only one it doesn't know, and adding it extends the built-ins instead of replacing them.
- Every role points at the Qwen server on purpose. The GPU serves one model at a time, so a role aimed at the other model would only work while that server is running. To switch, restart `run.sh` with the other model and run `omp --model vllm/gpt-oss-20b`.

omp rewrites `config.yml` itself, from `omp config set`, `/settings` or role changes in `/models`. The change lands in the repo through the symlink and drops any comments, which is why the table above documents that file instead. `omp config path` prints the active directory. `models.yml` also sets `thinkingFormat` per model, because Qwen turns thinking on through its chat template while gpt-oss takes `reasoning_effort` directly.

## opencode

The second fallback. `.config/opencode/opencode.json` points opencode at `localhost:8000`, registers both models and defines three agents: `plan` writes a plan and can't edit code, `build` carries it out, and `research` does web search and cited answers with no code or shell access. The MCP servers are `context7` and `serena`, and LSPs are set up for Julia, C/C++, Python and TypeScript.

# Local LLM server

The workstation runs a local LLM server from `.config/llm`. `run.sh` starts a model from its config in `configs/`, and the `llm` function in `.zshrc` wraps it:

```sh
llm --list             # list configured models
llm muse-glimmer-1.5   # the model: research, reasoning, coding, tools (NVFP4)
```

Models run in the vLLM OpenAI server in Docker on port 8000. Each config is flat YAML where `flag: value` becomes `vllm serve --flag value`, plus three special keys: `image:`, `model:` and `env-NAME:`. Weights download to `~/.cache/huggingface`, which `run.sh` mounts into the container.

The bar's [LLM panel](quickshell.md#llm-panel) does the same as `llm <model>`, but runs it as a systemd user unit, `llm-<model>`, so it keeps going without a terminal. The panel polls `/v1/models` and `/metrics` every three seconds, so the config keeps those two endpoints out of the access log. The launcher's `?` also asks this server while it runs ([quickshell.md](quickshell.md#launcher)).

There is one model, Meta's Muse Glimmer 1.5: a dense 30B with a vision encoder, text and images in, 131K context, no video. On the five coding tasks in `.config/llm/eval/` through pi it passed the two hard ones 12 times out of 12, with a median of 33 seconds a run and no run over a minute. Inkling 2 Mini also passed 12 of 12 but more slowly, with one run stuck for five minutes on its own check, and Qwen4-35B-A3B passed 10 of 12.

## The Glimmer config

Each setting in `configs/muse-glimmer-1.5.yaml` has a comment with the measurements behind it. In short:

- Glimmer 1.5 support reached vLLM after the v0.35.0 release, so the image is a vLLM nightly pinned by commit.
- The weights are Meta's own NVFP4 build, trained for the format rather than quantized afterwards, with Meta's DFlash-2 drafter for speculative decoding. Together they take 18.5 GiB of the card, and nothing sits in system RAM. Both are pinned to the revisions that were tested.
- Only 13 of its 52 layers attend to the whole context; the other 39 see the last 2048 tokens. The KV cache is NVFP4 for the first and FP8 for the second, and the pool holds 228,505 tokens next to a 131072 window. It recalled 3 of 3 keys hidden in 120k tokens, and a cold 120k prompt prefills in about 19 seconds.
- The chat template takes `reasoning_effort` `low`, `medium`, `high` or `xhigh` and rejects anything else, so thinking can't be turned off. The clients send `high`, Meta's recommendation for coding, for their medium level and `xhigh` for high.
- Video is off because it needs several GiB this card doesn't have. A conversation can hold up to 6 images.

Each client's context setting has to match the server, so they all use 131072. After changing anything here, check `GPU KV cache size` in the startup log; vLLM refuses to start if the settings don't fit.

Three tools use this server: pi day to day, with omp and opencode as fallbacks. [coding-agents.md](coding-agents.md) covers them.

## On the Mac

The Mac has no local model. Glimmer's 17.4 GB of weights don't leave room for its KV cache in the 18.2 GB that Metal allows on the 24 GB MacBook, so the agents use the workstation's server through an SSH tunnel on port 8000 ([macos.md](macos.md#coding-agents)). `run.sh` still knows how to run llama.cpp's `llama-server` there: a config in `configs/macos/` with `engine: llamacpp` turns every other `flag: value` into `llama-server --flag value`.

If an SSH tunnel to the workstation already holds port 8000, `llm` refuses to start.

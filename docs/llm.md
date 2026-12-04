# Local LLM server

The workstation runs a local LLM server from `.config/llm`. `run.sh` starts a model from its config in `configs/`, and the `llm` function in `.zshrc` wraps it:

```sh
llm --list             # list configured models
llm qwen4-35b-a3b      # main: research, reasoning, coding, tools (NVFP4/MXFP8)
llm gpt-oss-20b        # lighter reasoning + tools (MXFP4)
```

Models run in the official vLLM OpenAI server in Docker, one at a time, on port 8000. Each config is flat YAML where `flag: value` becomes `vllm serve --flag value`, plus three special keys: `image:`, `model:` and `env-NAME:`. Weights download to `~/.cache/huggingface`, which `run.sh` mounts into the container.

The bar's [LLM panel](quickshell.md#llm-panel) does the same as `llm <model>`, but runs it as a systemd user unit, `llm-<model>`, so it keeps going without a terminal. The panel polls `/v1/models` and `/metrics` every three seconds, so both configs keep those two endpoints out of the access log. The launcher's `?` also asks this server while it runs ([quickshell.md](quickshell.md#launcher)).

| Model | Quant | Use |
|-------|-------|-----|
| `qwen4-35b-a3b` | NVFP4/MXFP8 | The main model: research, reasoning, coding and tools. A 35B MoE with 3B active. Text and images, 131K context, no video. |
| `gpt-oss-20b` | MXFP4 | Faster and lighter (a 21B MoE with 3.6B active). Text only, 131K context, and `reasoning_effort` sets how hard it thinks per request. |

gpt-oss comes from OpenAI's own repo because the mirrors ship a `generation_config.json` without the `</call>` stop token, which breaks tool calling. Its MXFP4 weights run natively on Blackwell and the checkpoint declares them, so its config doesn't set `--quantization`.

## The Qwen config

Each setting in `configs/qwen4-35b-a3b.yaml` has a comment with the measurements behind it. In short:

- No numbered vLLM release serves Qwen4 yet, so the config uses vLLM's `qwen4` image, pinned by digest.
- The weights are local-inference-lab's ModelOpt build, with NVFP4 experts and MXFP8 elsewhere, which takes 23.6 GiB of the card. Qwen's own FP8 build needs 39.7 GiB. The build runs Python from its repo (`trust-remote-code`), and those files are identical to Qwen's.
- The model also has a 20B n-gram embedding, a 19.1 GiB table that vLLM keeps off the GPU. By default vLLM pins the whole table in RAM, which fails on this machine, so `disk_offload` reads the rows each step needs from the checkpoint files through the page cache. About 20 GiB of RAM stays available while it serves.
- Only 10 of its 40 layers keep a KV cache, so an fp8 cache holds 153,933 tokens next to a 131072 window. It recalled 3 of 3 keys hidden in 117k tokens, and a cold 117k prompt prefills in 7.5 seconds.
- Speculative decoding through the checkpoint's MTP layer is on, and decode runs at about 176 tokens per second.
- The tokenizer accepts `reasoning_effort` `xhigh`, `high`, `low` or `off`, and any other value fails the request. The clients send `high`, the template's default, for their medium level and `xhigh` for high.
- The recipe's Rust frontend is on. It rejects `mm-processor-cache-gb` and never logs "Application startup complete", so `/v1/models` is the way to tell it's up.
- Video is off because it needs several GiB this card doesn't have. A conversation can hold up to 6 images.

Each client's context setting has to match the server, so they all use 131072. After changing anything here, check `GPU KV cache size` in the startup log; vLLM refuses to start if the settings don't fit.

Three tools use this server: pi day to day, with omp and opencode as fallbacks. [coding-agents.md](coding-agents.md) covers them. Only one model is loaded at a time, so start the one you want first.

## On the Mac

On macOS, `run.sh` reads `configs/macos/` instead and runs each model on llama.cpp's `llama-server` with Metal (`brew install llama.cpp`). Those configs set `engine: llamacpp`, and every other `flag: value` becomes `llama-server --flag value`. The first run of each model downloads it into `~/.cache/huggingface`.

Only gpt-oss-20b runs there. It has the same served name, port and context window as on the workstation, so every agent config already lists it. All three agents start on `qwen4-35b-a3b`, which only the workstation serves, so on the Mac switch to gpt-oss (`--model vllm/gpt-oss-20b` in pi and omp, the model picker in opencode) or tunnel port 8000 to the workstation ([macos.md](macos.md#coding-agents)):

```sh
llm gpt-oss-20b        # ~80 tok/s, 56 at 25k tokens of context
```

It runs as shipped (MXFP4) at the full 131072 context and wires about 15 GB of the MacBook's 24, which leaves about 10% of its memory free under a normal app load.

If an SSH tunnel to the workstation already holds port 8000, `llm` refuses to start.

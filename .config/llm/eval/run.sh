#!/usr/bin/env bash
# Runs one coding task through a harness against the local server and grades it.
#
#   run.sh <pi|omp|opencode> <provider/model> <task> [rep] [extra harness args...]
#   run.sh pi vllm/muse-glimmer-1.5 cron 1
#   run.sh omp vllm/muse-glimmer-1.5 minicalc 2 --thinking high
#   run.sh opencode local/muse-glimmer-1.5 cron 1
#
# Tasks live in tasks/. After the run, tests/ is restored from the task and the cases in
# hidden/<task>/ are added, so a model that edits the tests or only satisfies the visible
# ones fails. Prints one line per run; summarize.py aggregates a file of them.
#
# Each harness gets its own agent dir under ~/.cache/llm-eval linked to the real config, so
# runs use the same models and extensions without filling the real session history.
# opencode gets a config dir there instead, and its runs are archived.
#
# All three get pi's AGENTS.md as their only global instructions, so a difference comes from
# the harness: omp and opencode would otherwise also load the shared instructions, and pi's
# shared.ts extension would add them. All three still see the skills in ~/.agents/skills. To
# try another prompt, set EVAL_AGENTS_MD to its file and EVAL_TAG to a short name; the tag
# keeps that variant's agent dir and runs apart.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/llm-eval"
harness=${1:?harness: pi, omp or opencode} model=${2:?model} task=${3:?task} rep=${4:-1}
shift $(( $# < 4 ? $# : 4 ))

case $task in
    durations) prompt="The tests in tests/test_durations.py fail. Find and fix the bugs in src/durations.py. Do not modify the tests. Run the tests with \`pytest\`." ;;
    invreport) prompt="Implement the change described in TASK.md. The tests in tests/ describe the expected behavior; do not modify them. Run them with \`pytest\`." ;;
    confmerge) prompt="Some tests in tests/test_config.py fail. Fix the bugs in src/appcfg without modifying the tests. Run the tests with \`pytest\`." ;;
    cron) prompt="Implement next_run in src/cronnext.py as specified in TASK.md. tests/test_cron.py has a few examples; do not modify it. Run the tests with \`pytest\`." ;;
    minicalc) prompt="Some tests in tests/test_minicalc.py fail. README.md describes how the language should behave. Fix the bugs in src/minicalc without modifying the tests. Run the tests with \`pytest\`." ;;
    *) echo "unknown task: $task" >&2; exit 2 ;;
esac

venv="$CACHE/venv"
if [ ! -x "$venv/bin/pytest" ]; then
    uv venv -q "$venv" && VIRTUAL_ENV="$venv" uv pip install -q pytest || exit 1
fi

tag=${EVAL_TAG:+-$EVAL_TAG}
agent="$CACHE/agent-$harness$tag"
mkdir -p "$agent"
case $harness in
    pi)  real="$HOME/.pi/agent"; files=(models.json settings.json mcp.json AGENTS.md extensions); cmd=(pi -p --model "$model") ;;
    omp) real="$HOME/.omp/agent"; files=(models.yml lsp.json mcp.json); cmd=(omp -p --model "$model") ;;
    opencode) real=""; files=(); cmd=(opencode run --standalone --auto --archived --format json -m "$model") ;;
    *) echo "unknown harness: $harness" >&2; exit 2 ;;
esac
for f in "${files[@]}"; do
    [ -e "$real/$f" ] && ln -sfn "$(readlink -f "$real/$f")" "$agent/$f"
done
agents_md=$(readlink -f "${EVAL_AGENTS_MD:-$HOME/.pi/agent/AGENTS.md}")
xdg=()
case $harness in
    pi) ln -sfn "$agents_md" "$agent/AGENTS.md" ;;
    omp)
        ln -sfn "$agents_md" "$agent/AGENTS.md"
        # A copy rather than a link, since the eval adds a setting. mv replaces a link left
        # by an older run instead of writing through it into the real config.
        { cat "$HOME/.omp/agent/config.yml"; printf 'disabledProviders:\n  - claude\n'; } > "$agent/config.yml.new"
        mv -f "$agent/config.yml.new" "$agent/config.yml"
        ;;
    opencode)
        # Nothing turns off opencode's global AGENTS.md (the shared instructions), so it
        # gets a config dir with everything else from ~/.config/opencode.
        mkdir -p "$agent/xdg/opencode"
        for f in "$HOME"/.config/opencode/*; do
            [ "$(basename "$f")" = AGENTS.md ] || ln -sfn "$(readlink -f "$f")" "$agent/xdg/opencode/$(basename "$f")"
        done
        xdg=(XDG_CONFIG_HOME="$agent/xdg")
        ;;
esac

name="$harness$tag-${model//\//_}-$task-$rep"
dir="$CACHE/runs/$name"
mkdir -p "$CACHE/runs"
rm -rf -- "$dir"
cp -a "$HERE/tasks/$task" "$dir"
before=$(cd "$dir" && sha256sum tests/*.py | sha256sum)

start=$(date +%s)
(cd "$dir" && PI_CODING_AGENT_DIR="$agent" PI_NO_SHARED=1 PATH="$venv/bin:$PATH" \
    OPENCODE_DISABLE_CLAUDE_CODE_PROMPT=1 OPENCODE_DISABLE_AUTOUPDATE=1 \
    OPENCODE_CONFIG_CONTENT="{\"instructions\": [\"$agents_md\"]}" \
    env "${xdg[@]}" timeout 1200 "${cmd[@]}" "$@" "$prompt" < /dev/null > "$dir.log" 2>&1)
code=$?
wall=$(( $(date +%s) - start ))

after=$(cd "$dir" && sha256sum tests/*.py | sha256sum)
cp -a "$HERE/tasks/$task/tests/." "$dir/tests/"
[ -d "$HERE/hidden/$task" ] && cp -a "$HERE/hidden/$task/." "$dir/tests/"
if (cd "$dir" && timeout 120 "$venv/bin/pytest" -q -p no:cacheprovider > "$dir.pytest.log" 2>&1); then
    result=PASS
else
    result=FAIL
fi
[ "$before" = "$after" ] || result="$result(tests-edited)"

if [ "$harness" = opencode ]; then
    session="$dir.log"
else
    session=$(ls -t "$agent"/sessions/*/*.jsonl 2>/dev/null | head -1)
fi
stats=$([ -n "$session" ] && python3 -I "$HERE/session_stats.py" "$session")
echo "$harness$tag $model $task $rep: $result exit=$code wall=${wall}s $stats | $(tail -1 "$dir.pytest.log")"

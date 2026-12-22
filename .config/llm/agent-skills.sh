#!/usr/bin/env bash
# Links Claude Code's skills into ~/.agents/skills, the shared Agent Skills folder that pi,
# omp and opencode all read, so the local agents get the same skills. Skills that only work
# inside Claude's apps stay out. Rerun after a skill is added or removed.
set -euo pipefail

claude_only=" android-widget-builder iphone-widget-builder built-in-browser chrome-browser computer-use docs "

mkdir -p "$HOME/.agents/skills"
# Every link is rebuilt, so renamed and removed skills disappear. Real folders stay.
find "$HOME/.agents/skills" -maxdepth 1 -type l -delete

shopt -s nullglob
for skill in "$HOME"/.claude/skills/*/SKILL.md \
             "$HOME"/.claude/skills/synced/*/*/SKILL.md \
             "$HOME"/.claude/plugins/synced/*/*/SKILL.md; do
    dir=$(dirname "$skill")
    # The link takes the skill's own name: synced plugins live in folders named by id.
    name=$(sed -n '2,/^---/{s/^name: *["'\'']\{0,1\}\([^"'\'']*\).*/\1/p;}' "$skill" | head -1)
    name=${name:-$(basename "$dir")}
    case "$claude_only" in *" $name "*) continue ;; esac
    if [ -e "$HOME/.agents/skills/$name" ]; then
        echo "skip $name: already linked from another folder"
        continue
    fi
    ln -s "$(readlink -f "$dir")" "$HOME/.agents/skills/$name"
    echo "link $name"
done

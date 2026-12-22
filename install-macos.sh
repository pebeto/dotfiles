#!/usr/bin/env bash
# install-macos.sh -- deploy the macOS-relevant subset of these dotfiles as symlinks.
#
# Companion to install.sh (which is Linux/sway-specific). Like install.sh, this ONLY
# creates symlinks -- it installs no packages. It deliberately links just the configs
# that are actually used on macOS; the Wayland desktop (sway/quickshell/swappy/
# xdg-desktop-portal-wlr), the systemd user units and the sway host-profile machinery
# are all skipped -- none of them apply on a Mac.
#
# Edit the arrays below to match what you actually use on this Mac. Idempotent; rerun
# safely. Existing non-symlink files, or symlinks pointing elsewhere, are reported and
# left alone (never overwritten).
#
#   ./install-macos.sh [-n|--dry-run]
set -euo pipefail

[ "$(uname -s)" = "Darwin" ] || {
    echo "install-macos.sh is for macOS. On Linux use ./install.sh" >&2; exit 1; }

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DST="${XDG_CONFIG_HOME:-$HOME/.config}"

DRY=0
case "${1:-}" in
    -n|--dry-run) DRY=1 ;;
    "") ;;
    *) echo "usage: $(basename "$0") [-n|--dry-run]" >&2; exit 2 ;;
esac

# --- What to deploy on macOS (curate to taste) -----------------------------
# Top-level dotfiles          ->  ~/.<name>
TOP=( .zshrc .gitconfig .gitignore_global )
# .config dirs (whole-dir symlink) ->  ~/.config/<name>
CONFIGS=( nvim emacs sioyek ghostty swiftbar bin llm )
# Per-file *.json configs (the tool writes its own state into the dir, so link
# individual files, not the whole dir). Set to 0 to skip.
LINK_OPENCODE=1   # -> ~/.config/opencode/*.json
LINK_OMP=1        # -> ~/.omp/agent/*.{yml,json}  (omp keeps its auth store there)
LINK_PI=1         # -> ~/.pi/agent/{*.json,*.md,extensions}  (pi keeps its install there)
# ---------------------------------------------------------------------------
# Intentionally NOT linked (Linux/Wayland-only):
#   quickshell swappy sway systemd searxng xdg-desktop-portal-wlr wallpaper.jpeg
# ~/.miscrc is per-machine and lives OUTSIDE the repo -- create a Mac-specific one by
# hand (.zshrc sources it). llm/run.sh serves configs/macos/ through llama-server.

n_ok=0 n_link=0 n_warn=0

link() {
    local src=$1 dst=$2 current
    if [ -L "$dst" ]; then
        current=$(readlink "$dst")
        if [ "$current" = "$src" ]; then
            printf '  ok      %s\n' "$dst"; n_ok=$((n_ok + 1)); return
        fi
        printf '  WARN    %s -> %s (expected %s); leaving alone\n' "$dst" "$current" "$src"
        n_warn=$((n_warn + 1)); return
    fi
    if [ -e "$dst" ]; then
        printf '  WARN    %s exists and is not a symlink; leaving alone\n' "$dst"
        n_warn=$((n_warn + 1)); return
    fi
    [ "$DRY" = 1 ] || ln -s "$src" "$dst"
    printf '  link    %s -> %s\n' "$dst" "$src"; n_link=$((n_link + 1))
}

echo "Dotfiles: $DOTFILES"
[ "$DRY" = 1 ] && echo "(dry run, no changes)"
[ "$DRY" = 1 ] || mkdir -p "$CONFIG_DST"

echo
echo "Top-level dotfiles -> \$HOME"
for name in "${TOP[@]}"; do
    link "$DOTFILES/$name" "$HOME/$name"
done

echo
echo "Configs -> $CONFIG_DST"
for name in "${CONFIGS[@]}"; do
    src="$DOTFILES/.config/$name"
    if [ -e "$src" ]; then
        link "$src" "$CONFIG_DST/$name"
    else
        printf '  WARN    %s missing in repo\n' "$src"; n_warn=$((n_warn + 1))
    fi
done

echo
echo "Ghostty's Mac overrides"
# Ghostty reads ~/.config/ghostty/config (linked above) and then this file, so the Mac's
# font size, titlebar and Option-as-Alt win over the shared settings.
dst="$HOME/Library/Application Support/com.mitchellh.ghostty"
[ "$DRY" = 1 ] || mkdir -p "$dst"
link "$DOTFILES/.config/ghostty/macos" "$dst/config"

if [ "$LINK_OPENCODE" = 1 ]; then
    echo
    echo "opencode config (per-file *.json)"
    src="$DOTFILES/.config/opencode"; dst="$CONFIG_DST/opencode"
    [ "$DRY" = 1 ] || mkdir -p "$dst"
    shopt -s nullglob
    for f in "$src"/*.json; do link "$f" "$dst/$(basename "$f")"; done
    shopt -u nullglob
fi

if [ "$LINK_OMP" = 1 ]; then
    echo
    echo "omp config (per-file into ~/.omp/agent)"
    # models.yml points at localhost:8000: `llm <model>` on the Mac, or an SSH tunnel to
    # the workstation. With neither, omp falls back to a cloud provider and asks for a key.
    src="$DOTFILES/.config/omp"; dst="$HOME/.omp/agent"
    [ "$DRY" = 1 ] || mkdir -p "$dst"
    shopt -s nullglob
    for f in "$src"/*.yml "$src"/*.json; do link "$f" "$dst/$(basename "$f")"; done
    shopt -u nullglob
fi

if [ "$LINK_PI" = 1 ]; then
    echo
    echo "pi config (per-file into ~/.pi/agent)"
    # Same as omp: models.json points at localhost:8000, `llm <model>` on the Mac or an SSH
    # tunnel to the workstation.
    src="$DOTFILES/.config/pi"; dst="$HOME/.pi/agent"
    [ "$DRY" = 1 ] || mkdir -p "$dst"
    shopt -s nullglob
    for f in "$src"/*.json "$src"/*.md "$src"/extensions; do link "$f" "$dst/$(basename "$f")"; done
    shopt -u nullglob
fi

echo
echo "Agent instructions and skills (shared by Claude Code, pi, omp and opencode)"
# The shared AGENTS.md is private, so it lives in ~/Sync (Syncthing) rather than this repo.
# Claude Code's CLAUDE.md imports it; opencode and pi's shared.ts read it from here.
if [ -f "$HOME/Sync/agents/AGENTS.md" ]; then
    [ "$DRY" = 1 ] || mkdir -p "$HOME/.agents" "$CONFIG_DST/opencode"
    link "$HOME/Sync/agents/AGENTS.md" "$HOME/.agents/AGENTS.md"
    link "$HOME/.agents/AGENTS.md" "$CONFIG_DST/opencode/AGENTS.md"
else
    printf '  WARN    ~/Sync/agents/AGENTS.md missing; has Syncthing synced it yet?\n'
    n_warn=$((n_warn + 1))
fi
if [ "$DRY" = 1 ]; then
    echo "  would run .config/llm/agent-skills.sh"
else
    "$DOTFILES/.config/llm/agent-skills.sh" | sed 's/^/  /'
fi

echo
echo "Dependency check (informational only -- installs nothing; use brew/npm/juliaup)"
# CLI tools the deployed configs expect. GUI-only casks (emacs/sioyek if installed as
# an .app) may show MISSING here even when present -- check /Applications for those.
for cmd in nvim opencode omp pi node npm bun uv julia clangd pyright \
           typescript-language-server git gh rg fd fzf jq llama-server; do
    if command -v "$cmd" >/dev/null 2>&1; then
        printf '  ok      %s\n' "$cmd"
    else
        printf '  MISSING %s\n' "$cmd"
    fi
done

echo
printf 'Done. linked=%d ok=%d warn=%d\n' "$n_link" "$n_ok" "$n_warn"

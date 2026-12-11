#!/usr/bin/env bash
# Keep bat's compiled syntax/theme cache in sync with the installed bat version.
#
# bat invalidates the whole cache whenever the binary version changes, so a plain
# `brew upgrade bat` breaks every `bat` invocation with:
#   [bat error]: The binary caches ... are not compatible with this version of bat
# Rebuilding is cheap, so run this from bootstrap (and any time bat is upgraded).
set -euo pipefail

force=0
if [[ "${1:-}" == "--force" ]]; then
	force=1
fi

config_dir="$(bat --config-dir)"
cache_dir="$(bat --cache-dir)"
metadata="$cache_dir/metadata.yaml"
theme_dir="$config_dir/themes"
theme_file="$theme_dir/Catppuccin Mocha.tmTheme"

mkdir -p "$theme_dir" "$cache_dir"

if [[ ! -f "$theme_file" ]]; then
	curl -fsSL "https://github.com/catppuccin/bat/raw/main/themes/Catppuccin%20Mocha.tmTheme" -o "$theme_file"
fi

# Hide syntax files that break bat (ref: https://hynek.me/til/bat-justfile/).
# Sparse checkout keeps the clone clean, so `mise bootstrap` can still update it;
# deleting the files left it dirty and stuck on the next upstream change.
just_repo="$config_dir/syntaxes/just_sublime"
if [[ -d "$just_repo/.git" ]]; then
	git -C "$just_repo" sparse-checkout set --no-cone \
		'/*' \
		'!/Syntax/Embeddings/Python (for Just).sublime-syntax' \
		'!/Syntax/Embeddings/ShellScript (for Just).sublime-syntax'
fi

bat_version="$(bat --version | awk '{print $2}')"
cached_version=""
if [[ -f "$metadata" ]]; then
	cached_version="$(awk '/^bat_version:/ {print $2}' "$metadata")"
fi

rebuild=0
reason=""

if [[ "$force" -eq 1 ]]; then
	rebuild=1
	reason="forced"
elif [[ ! -f "$cache_dir/syntaxes.bin" || ! -f "$metadata" ]]; then
	rebuild=1
	reason="cache missing"
elif [[ "$cached_version" != "$bat_version" ]]; then
	rebuild=1
	reason="bat ${cached_version:-unknown} -> ${bat_version}"
elif [[ -n "$(find "$config_dir/syntaxes" "$theme_dir" -type f -newer "$metadata" -print -quit 2>/dev/null)" ]]; then
	rebuild=1
	reason="custom syntaxes/themes changed"
fi

if [[ "$rebuild" -eq 0 ]]; then
	echo "bat cache is current (bat ${bat_version})"
	exit 0
fi

echo "rebuilding bat cache (${reason})"
bat cache --build

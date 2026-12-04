#!/usr/bin/env bash
set -euo pipefail

bat_dir="$(bat --config-dir)"
theme_dir="$bat_dir/themes"
theme_file="$theme_dir/Catppuccin Mocha.tmTheme"

mkdir -p "$theme_dir"

if [[ ! -f "$theme_file" ]]; then
	curl -fsSL "https://github.com/catppuccin/bat/raw/main/themes/Catppuccin%20Mocha.tmTheme" -o "$theme_file"
fi

# Remove syntax files that break bat
# ref: https://hynek.me/til/bat-justfile/
rm -f \
	"$bat_dir/syntaxes/just_sublime/Syntax/Embeddings/Python (for Just).sublime-syntax" \
	"$bat_dir/syntaxes/just_sublime/Syntax/Embeddings/ShellScript (for Just).sublime-syntax"

bat cache --build

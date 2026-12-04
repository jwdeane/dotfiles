#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" || "$(uname -m)" != "arm64" ]]; then
	echo "This bootstrap script requires Apple Silicon macOS." >&2
	exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
	NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

eval "$(/opt/homebrew/bin/brew shellenv)"

if ! command -v mise >/dev/null 2>&1; then
	curl -fsSL https://mise.run | sh
	export PATH="$HOME/.local/bin:$PATH"
fi

if [[ ! -d "$HOME/.dotfiles/.git" ]]; then
	git clone https://github.com/jwdeane/dotfiles.git "$HOME/.dotfiles"
fi

mkdir -p "$HOME/.config/mise/conf.d"
ln -sfn "$HOME/.dotfiles/home/.config/mise/config.toml" "$HOME/.config/mise/config.toml"

exec mise bootstrap

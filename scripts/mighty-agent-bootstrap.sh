#!/usr/bin/env bash
set -euo pipefail

if [[ "$(id -un)" != "${MIGHTY_AGENT_USER:-agent}" || "$(id -u)" == 0 ]]; then
	echo "Run this from the agent account without sudo." >&2
	exit 1
fi

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
if [[ "$repo" != "$(cd -- "$HOME" && pwd -P)/.dotfiles" ]]; then
	echo "Run this from the agent account's ~/.dotfiles checkout." >&2
	exit 1
fi

profile="$repo/profiles/agent/config.toml"
config="$HOME/.config/mise/config.toml"
if [[ -e "$config" || -L "$config" ]]; then
	if [[ ! "$config" -ef "$profile" ]]; then
		echo "Existing mise config at $config. Move it aside before applying the agent profile." >&2
		exit 1
	fi
else
	mkdir -p -- "$(dirname -- "$config")"
	ln -s -- "$profile" "$config"
fi

mise_data="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}"
export PATH="$HOME/.local/bin:$mise_data/shims:/opt/homebrew/bin:/usr/local/bin:$PATH"
cd -- "$HOME"

if [[ ! -x "$HOME/.local/bin/mise" ]]; then
	curl -fsSL https://mise.run | MISE_INSTALL_HELP=0 MISE_INSTALL_PATH="$HOME/.local/bin/mise" sh
fi

# Migrate the old links so shell installers can edit startup files in place.
for startup_file in "$HOME/.zshenv" "$HOME/.zprofile"; do
	if [[ -L "$startup_file" && "$startup_file" -ef "$repo/profiles/agent/path.zsh" ]]; then
		unlink "$startup_file"
	fi
done

# Keep the unattended confirmation from granting trust to project configs.
MISE_PARANOID=config mise bootstrap --only dotfiles,tools --yes

# Terminal font used by Rex and Zed (not available as a Homebrew cask).
"$repo/scripts/openmono-fonts.sh"

# Reuse the shared app when available. Otherwise install without admin access.
if [[ ! -d /Applications/ChatGPT.app && ! -d "$HOME/Applications/ChatGPT.app" ]]; then
	MISE_PARANOID=config MISE_BREW_CASK_OPT_APPDIR="$HOME/Applications" \
		mise bootstrap packages apply macos-app:chatgpt --yes
fi

if [[ ! -x "$HOME/.local/bin/codex" ]]; then
	curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 CODEX_INSTALL_DIR="$HOME/.local/bin" sh
fi
if [[ ! -x "$HOME/.local/bin/claude" ]]; then
	curl -fsSL https://claude.ai/install.sh | bash
fi
if [[ ! -x "$HOME/.local/bin/agy" ]]; then
	curl -fsSL https://antigravity.google/cli/install.sh | bash
fi
if [[ ! -x "$HOME/.local/bin/amp" ]]; then
	curl -fsSL https://ampcode.com/install.sh | bash
fi
if [[ ! -x "$HOME/.opencode/bin/opencode" ]]; then
	curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
fi
if [[ ! -x "$HOME/.local/bin/pi" ]]; then
	# Without a controlling terminal, the installer skips its menu and launch prompt.
	curl -fsSL https://pi.dev/install.sh |
		/usr/bin/perl -MPOSIX=setsid -e 'defined setsid() or die "setsid: $!"; exec "/bin/sh" or die "sh: $!"'
fi
pi install npm:@plannotator/pi-extension

skills install --frozen-lockfile --agent claude-code codex antigravity-cli gemini-cli amp

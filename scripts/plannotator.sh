#!/usr/bin/env bash
# Ensure the Plannotator CLI and shared agent skills are installed, and refresh
# the Amp command-palette plugin. Per-agent config lives in home/ and merge/.
set -euo pipefail

plannotator_bin="$HOME/.local/bin/plannotator"

# The full installer writes the binary, shared core skills under ~/.agents/skills,
# and native command/hook files that the installer owns. Run it when the binary or
# shared skills are missing; plannotator updates itself afterward.
if ! command -v plannotator >/dev/null 2>&1 && [[ ! -x "$plannotator_bin" ]]; then
	curl -fsSL https://plannotator.ai/install.sh | bash
elif [[ ! -d "$HOME/.agents/skills/plannotator" ]]; then
	curl -fsSL https://plannotator.ai/install.sh | bash
fi

# Amp has no installer integration: copy its command-palette plugin.
amp_plugin_dir="$HOME/.config/amp/plugins"
amp_plugin="$amp_plugin_dir/plannotator.ts"
amp_tmp="$(mktemp "${TMPDIR:-/tmp}/plannotator-amp.XXXXXX")"
trap 'rm -f "$amp_tmp"' EXIT
curl -fsSL https://raw.githubusercontent.com/backnotprop/plannotator/main/apps/amp-plugin/plannotator.ts -o "$amp_tmp"
mkdir -p "$amp_plugin_dir"
if [[ ! -f "$amp_plugin" ]] || ! cmp -s "$amp_tmp" "$amp_plugin"; then
	mv "$amp_tmp" "$amp_plugin"
else
	rm -f "$amp_tmp"
fi
trap - EXIT

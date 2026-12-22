#!/usr/bin/env bash
# Ensure the Pi Roam server is installed via its native installer.
# With --upgrade, also upgrade an existing install to the latest build.
set -euo pipefail

pi_roam_bin="$HOME/.local/bin/pi-roam"
upgrade=0
if [[ "${1:-}" == "--upgrade" ]]; then
	upgrade=1
elif [[ $# -gt 0 ]]; then
	echo "usage: pi-roam.sh [--upgrade]" >&2
	exit 2
fi

installed() {
	command -v pi-roam >/dev/null 2>&1 || [[ -x "$pi_roam_bin" ]]
}

# The installer uses --yes so bootstrap never blocks on its menu or PATH prompt;
# without a terminal (or with --yes) it installs or upgrades the server and leaves
# Radius enrollment alone. home/.zshrc already puts ~/.local/bin on PATH.
if [[ "$upgrade" == 1 ]] || ! installed; then
	curl -fsSL https://pi.dev/roam/install.sh | sh -s -- --yes
fi

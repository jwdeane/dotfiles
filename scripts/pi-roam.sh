#!/usr/bin/env bash
# Ensure the Pi Roam server is installed via its native installer.
# With --upgrade, also upgrade an existing install to the latest build.
set -euo pipefail

if [[ $(scutil --get LocalHostName) != mighty || $EUID == 0 ]]; then
	echo 'Run as the regular user on mighty only.' >&2
	exit 1
fi

pi_roam_bin="$HOME/.local/bin/pi-roam"
upgrade=0
boot=0
if [[ "${1:-}" == "--upgrade" ]]; then
	upgrade=1
elif [[ "${1:-}" == "--boot" ]]; then
	boot=1
elif [[ $# -gt 0 ]]; then
	echo "usage: pi-roam.sh [--upgrade|--boot]" >&2
	exit 2
fi

# The installer uses --yes so bootstrap never blocks on its menu or PATH prompt;
# without a terminal (or with --yes) it installs or upgrades the server and leaves
# Radius enrollment alone. home/.zshrc already puts ~/.local/bin on PATH.
if [[ "$upgrade" == 1 || ! -x "$pi_roam_bin" ]]; then
	curl -fsSL https://pi.dev/roam/install.sh | sh -s -- --yes
fi

# The native supervisor handles crashes. Don't mint a new owner link on every bootstrap.
if ! "$pi_roam_bin" list --json | jq -e 'any(.pis[]; .name == "default" and .state == "running")' >/dev/null; then
	"$pi_roam_bin" start >/dev/null
fi
"$pi_roam_bin" status
[[ $boot == 1 ]] || exit 0

# One launch per boot. Let the native supervisor survive the launcher's exit.
label=com.dotfiles.pi-roam
job="/Library/LaunchDaemons/$label.plist"
tmp=$(mktemp -d)
trap 'rm -f "$tmp/job.plist"; rmdir "$tmp"' EXIT
plist="$tmp/job.plist"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert UserName -string "$(id -un)" "$plist"
plutil -insert WorkingDirectory -string "$HOME" "$plist"
plutil -insert EnvironmentVariables -dictionary "$plist"
plutil -insert EnvironmentVariables.HOME -string "$HOME" "$plist"
plutil -insert EnvironmentVariables.PATH -string "$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$plist"
plutil -insert ProgramArguments -array "$plist"
plutil -insert ProgramArguments.0 -string "$pi_roam_bin" "$plist"
plutil -insert ProgramArguments.1 -string start "$plist"
plutil -insert RunAtLoad -bool YES "$plist"
plutil -insert AbandonProcessGroup -bool YES "$plist"
plutil -lint "$plist"
if ! cmp -s "$plist" "$job"; then
	sudo install -o root -g wheel -m 644 "$plist" "$job"
	if launchctl print "system/$label" >/dev/null 2>&1; then
		sudo launchctl bootout "system/$label"
	fi
fi
if ! launchctl print "system/$label" >/dev/null 2>&1; then
	sudo launchctl bootstrap system "$job"
fi
launchctl print "system/$label" | grep -E 'state =|last exit code|program ='
sfltool dumpbtm | grep -i -B 8 "$label" || echo 'Check Pi Roam in Login Items & Extensions.'

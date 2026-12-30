#!/usr/bin/env bash
# Install and run the CLI server on mighty only.
# With --upgrade, reinstall the existing install from the latest release.
# With --boot (mighty only), register the server at boot.
set -euo pipefail

usage() {
	echo "usage: ${0##*/} [--upgrade|--boot]" >&2
}

if [[ $EUID == 0 ]]; then
	echo 'Run as the regular user, not root.' >&2
	exit 1
fi

upgrade=0
boot=0
if [[ $# -gt 1 ]]; then
	usage
	exit 2
fi
case "${1:-}" in
"") ;;
--upgrade) upgrade=1 ;;
--boot) boot=1 ;;
*)
	usage
	exit 2
	;;
esac

if [[ $(scutil --get LocalHostName) != mighty ]]; then
	echo 'Pi Roam runs only on mighty. Use the Tailscale HTTPS address instead.' >&2
	exit 2
fi

pi_roam_bin="$HOME/.local/bin/pi-roam"
pi_config="$HOME/.config/pi/server/default/pi.json"

# The installer uses --yes so bootstrap never blocks on its menu or PATH prompt;
# without a terminal (or with --yes) it installs or upgrades the server and leaves
# Radius enrollment alone. home/.zshrc already puts ~/.local/bin on PATH.
if [[ "$upgrade" == 1 || ! -x "$pi_roam_bin" ]]; then
	curl -fsSL https://pi.dev/roam/install.sh | sh -s -- --yes
fi

# Declaratively converge loopback binding, port, and Radius disabled state while
# preserving any other user keys in pi.json.
mkdir -p "$(dirname "$pi_config")"
tmp_cfg=$(mktemp "${TMPDIR:-/tmp}/pi-config.XXXXXX")
trap 'rm -f "$tmp_cfg"' EXIT
if [[ -f "$pi_config" ]]; then
	jq '.host = "127.0.0.1" | .port = 8799 | .plugins.off = ((.plugins.off // []) + ["pi.radius"] | unique)' "$pi_config" >"$tmp_cfg"
else
	jq -n '{host: "127.0.0.1", port: 8799, plugins: {off: ["pi.radius"]}}' >"$tmp_cfg"
fi
if [[ ! -f "$pi_config" ]] || ! cmp -s "$tmp_cfg" "$pi_config"; then
	mv "$tmp_cfg" "$pi_config"
fi
rm -f "$tmp_cfg"
trap - EXIT

# Derive the node's MagicDNS name at runtime (keep private tailnet names out of
# this public repo). Dedicate :443 exclusively to Pi Roam; keep ad-hoc
# previews on high ports to preserve origin isolation.
ts_dns=""
public_host=""
if command -v tailscale >/dev/null 2>&1; then
	ts_dns=$(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName // empty | sub("\\.$"; "")' || true)
fi
if [[ -n "$ts_dns" ]]; then
	public_host="$ts_dns"
	serve_key="${ts_dns}:443"
	if ! tailscale serve status --json 2>/dev/null | jq -e --arg key "$serve_key" '.Web[$key].Handlers["/"].Proxy == "http://127.0.0.1:8799"' >/dev/null 2>&1; then
		tailscale serve --bg --https=443 http://127.0.0.1:8799
	fi
fi

# The native supervisor handles crashes. Don't mint a new owner link on every bootstrap.
if ! "$pi_roam_bin" list --json | jq -e 'any(.pis[]; .name == "default" and .state == "running")' >/dev/null; then
	if [[ -n "$public_host" ]]; then
		"$pi_roam_bin" start --public-host "$public_host" >/dev/null
	else
		"$pi_roam_bin" start >/dev/null
	fi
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
if [[ -n "$public_host" ]]; then
	plutil -insert ProgramArguments.2 -string --public-host "$plist"
	plutil -insert ProgramArguments.3 -string "$public_host" "$plist"
fi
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

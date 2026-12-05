#!/usr/bin/env bash
# Login hook: open Rex, wait for its server, and serve it over Rex's built-in
# Tailscale node. `rex server tailscale on` lasts only until the server
# restarts, so this runs at every login (LaunchAgent dev.dotfiles.rex-tailscale).
#
# First enrollment: if REX_TS_AUTHKEY_FILE exists it holds a one-time auth key,
# used and then deleted. Without it the node needs an interactive sign-in:
# `rex server tailscale login` (URL also shown in `rex server status`).
#
# Usage: rex-tailscale-on [--hostname NAME] [--tag TAG]
#   --hostname  tailnet device name (applied when the node starts)
#   --tag       ACL tag to advertise at enrollment. A tagged node has no owner,
#               so this also admits tailnet members (--allow-tailnet-members);
#               the tailnet policy decides who can actually reach it.
set -euo pipefail

support="${HOME}/Library/Application Support"
key_file="${REX_TS_AUTHKEY_FILE:-${support}/rex/tailscale-authkey}"
args=(server tailscale on --json)

while [[ $# -gt 0 ]]; do
	case "$1" in
	--hostname)
		args+=(--hostname "$2")
		shift 2
		;;
	--tag)
		args+=(--advertise-tag "$2" --allow-tailnet-members)
		shift 2
		;;
	*)
		echo "Unknown option: $1" >&2
		exit 1
		;;
	esac
done

# Prefer the app-updated CLI in the user's home, else the copy bundled in the app.
rex="${support}/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
[[ -x "$rex" ]] || rex="/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"

# The app starts its own server; don't let the CLI autostart a different one.
open -gja Rex
for _ in $(seq 90); do
	"$rex" --autostart=false server status >/dev/null 2>&1 && break
	sleep 2
done

date
if [[ -s "$key_file" ]]; then
	"$rex" --autostart=false "${args[@]}" --auth-key-file "$key_file"
	rm -f "$key_file"
else
	"$rex" --autostart=false "${args[@]}"
fi

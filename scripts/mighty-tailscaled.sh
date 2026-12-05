#!/usr/bin/env bash
# Migrate mighty from the Tailscale standalone app (runs only inside a logged-in
# user's session) to the open-source tailscaled system daemon (runs at boot,
# before/independent of login), so the tailnet stays up when the auto-login
# `agent` user is the console session.
#
# Captures the app's prefs (accept-routes, advertised routes) and Serve config,
# removes the app, installs the `tailscale` formula as a LaunchDaemon, logs in,
# and restores both. Run LOCALLY on mighty (not over the tailnet: it drops).
#
# Optional: TS_AUTHKEY (e.g. via fnox) for a non-interactive `tailscale up`.
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/mighty-tailscaled"
HOSTNAME_TS="${MIGHTY_TS_HOSTNAME:-mighty}"
DAEMON_LABEL="com.tailscale.tailscaled"

# Refuse to run over a tailnet SSH session (CGNAT 100.64.0.0/10 client).
if [[ -n "${SSH_CONNECTION:-}" && -z "${FORCE:-}" ]]; then
	client_ip="${SSH_CONNECTION%% *}"
	if [[ "$client_ip" =~ ^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\. ]]; then
		echo "Connected over the tailnet; this will cut the connection. Run locally (or FORCE=1)." >&2
		exit 1
	fi
fi

daemon_running() { sudo launchctl print "system/${DAEMON_LABEL}" >/dev/null 2>&1; }

mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR"

# --- 1. capture app state (skip if already migrated) -------------------------
if [[ -d /Applications/Tailscale.app ]]; then
	echo "Capturing Tailscale app prefs and Serve config to ${STATE_DIR}..."
	tailscale debug prefs >"${STATE_DIR}/prefs.json"
	tailscale serve status --json >"${STATE_DIR}/serve.json"
	jq '{RouteAll, AdvertiseRoutes, CorpDNS, RunSSH}' "${STATE_DIR}/prefs.json"
	jq -r '.Web // {} | to_entries[].value.Handlers | to_entries[] | "  \(.key) -> \(.value.Proxy // .value.Path // .value.Text)"' \
		"${STATE_DIR}/serve.json"

	cat <<EOF

About to log out and remove the Tailscale app; the tailnet drops until tailscaled is up.
After logout, delete the old '${HOSTNAME_TS}' machine in the admin console
(https://login.tailscale.com/admin/machines) so the new node keeps the name.
EOF
	read -rp "Continue? [y/N] " ok
	[[ "$ok" == [yY] ]] || exit 1

	tailscale logout || true
	osascript -e 'quit app "Tailscale"' 2>/dev/null || true
	brew uninstall --cask tailscale-app
fi

[[ -f "${STATE_DIR}/prefs.json" ]] || {
	echo "No captured prefs at ${STATE_DIR}/prefs.json" >&2
	exit 1
}

# --- 2. install tailscaled as a system daemon --------------------------------
brew list --formula tailscale >/dev/null 2>&1 || brew install tailscale
if daemon_running; then
	echo "tailscaled daemon already installed"
else
	echo "Installing tailscaled LaunchDaemon..."
	sudo "$(brew --prefix)/bin/tailscaled" install-system-daemon
	for _ in {1..20}; do
		tailscale status --json >/dev/null 2>&1 && break
		sleep 0.5
	done
fi

# --- 3. log in with the captured prefs ----------------------------------------
accept_routes="$(jq -r '.RouteAll // false' "${STATE_DIR}/prefs.json")"
accept_dns="$(jq -r '.CorpDNS // true' "${STATE_DIR}/prefs.json")"
routes="$(jq -r '(.AdvertiseRoutes // []) | join(",")' "${STATE_DIR}/prefs.json")"

up_args=(--hostname="$HOSTNAME_TS" --accept-routes="$accept_routes" --accept-dns="$accept_dns"
	--advertise-routes="$routes" --operator="$USER" --reset
	# mighty is the agent host (gubbins D35): keep the tag across re-logins.
	--advertise-tags="${MIGHTY_TS_TAGS:-tag:agent-host}")
if [[ -n "${TS_AUTHKEY:-}" ]]; then
	up_args+=(--auth-key="$TS_AUTHKEY")
fi

if tailscale status --json 2>/dev/null | jq -e '.BackendState == "Running"' >/dev/null; then
	echo "tailscaled already logged in"
else
	echo "Bringing tailscaled up (open the printed URL to authenticate if prompted)..."
	sudo tailscale up "${up_args[@]}"
fi

# --- 4. restore Serve routes ---------------------------------------------------
echo "Restoring Serve routes..."
jq -r '.Web // {} | to_entries[].value.Handlers | to_entries[] | select(.value.Proxy) | "\(.key)\t\(.value.Proxy)"' \
	"${STATE_DIR}/serve.json" | while IFS=$'\t' read -r path target; do
	tailscale serve --bg --set-path="$path" "$target" >/dev/null
	echo "  ${path} -> ${target}"
done

tailscale status --self --peers=false
tailscale serve status
echo
echo "Done. tailscaled runs at boot regardless of which user is logged in."

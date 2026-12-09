#!/usr/bin/env bash
# Mostly hands-off setup of a dedicated remote-work user on mighty:
#   - creates the user as a standard (non-admin) user, demoting an existing one
#     (no Apple ID / Wallet, so screen lock can be disabled)
#   - grants it a FileVault secure token
#   - pre-seeds its home: Setup Assistant done, no screen lock, no screen saver,
#     plus desktop prefs from mighty-agent-prefs.sh (dark mode, Rex, Dock, widgets)
#   - installs voxl system-wide + a LaunchAgent that streams its session at login
#   - a login LaunchAgent that opens Rex and serves it over Rex's own Tailscale node
#   - disables system sleep, disables FileVault, then enables auto-login
# so mighty comes back to a streamable desktop unattended after any reboot.
#
# Trust is one-way: you can reach the agent, the agent can't reach you.
#   - standard user: no sudo, no writes to /Applications
#   - your home is made 0700, so the agent can't read your dotfiles, keys or tokens
#   - the tailnet decides the rest: mighty's node is tag:agent-host, which may
#     only Tailscale-SSH to servers (gubbins D35), and the agent's Rex node is
#     tag:rex, which initiates nothing
#   - pf refuses the agent's TCP to LAN addresses, so it can't go around the
#     tailnet (LaunchDaemon dev.dotfiles.agent-lan, reloaded if pf drops it),
#     except SSH to the hosts in MIGHTY_AGENT_LAN_SSH (below)
#
# Not automatable (verified in a Lume VM, macOS 27): one console session as the
# new user to dismiss the "Sign in to your Apple Account" Setup Assistant and
# grant voxl Screen Recording + Accessibility (TCC grants are per user). The
# Apple Account window may reappear at later logins; voxl still streams.
#
# Run as your normal admin user. Idempotent: re-run until it reports complete
# (FileVault decryption must finish before auto-login can be set).
#
# Passwords come from MIGHTY_ADMIN_PASSWORD / MIGHTY_AGENT_PASSWORD (e.g. via
# varlock or fnox); if unset they are prompted for. They are never written to
# disk, but are briefly visible in `ps` as sysadminctl arguments.
#
# Rex's Tailscale node (per user, separate from tailscaled) enrolls at the
# agent's first login with a one-time auth key tagged MIGHTY_REX_TS_TAG (default
# tag:rex): MIGHTY_REX_TS_AUTHKEY, or a file at MIGHTY_REX_TS_AUTHKEY_FILE
# (consumed; mighty-agent-user-remote.sh mints and hands one over), else
# prompted (blank = sign in later). It is staged 0600 in the agent's home and
# deleted once used. Node name: MIGHTY_REX_HOSTNAME.
#
# LAN SSH fallback for when Tailscale is down (e.g. servers' poweroff accounts):
# MIGHTY_AGENT_LAN_SSH lists LAN addresses the agent may still reach on tcp:22.
# Their host keys are copied from your known_hosts into the agent's (else
# ssh-keyscan, trust on first use). MIGHTY_AGENT_SSH_KEY, a private key (e.g.
# from fnox, like the passwords), is installed as ~agent/.ssh/
# MIGHTY_AGENT_SSH_KEY_NAME (default id_ed25519); unset leaves the agent's as is.
#
# MIGHTY_AGENT_OP_TOKEN, a 1Password service-account token (read-only, for the
# agent's tools), is written as OP_SERVICE_ACCOUNT_TOKEN=... to ~agent/
# MIGHTY_AGENT_OP_TOKEN_PATH (default .config/op/service-account.env), mode 0600
# in a 0700 directory; unset leaves the agent's as is.
#
# sudo never uses Touch ID here: the console is the agent's desktop, where a
# Touch ID prompt would wait for a finger that never comes.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# Commands run as the agent inherit the cwd, and the agent can't read your home.
cd /
LIBEXEC="/usr/local/libexec/dotfiles"
AGENT_USER="${MIGHTY_AGENT_USER:-agent}"
AGENT_NAME="${MIGHTY_AGENT_FULLNAME:-$AGENT_USER}"
ADMIN_USER="${USER}"
VOXL_SRC="${VOXL_BIN:-$HOME/.cargo/bin/voxl}"
VOXL="/usr/local/bin/voxl"
VOXL_PORT="6901"
LABEL="dev.voxl.server"
REX_TS_LABEL="dev.dotfiles.rex-tailscale"
REX_TS_HOSTNAME="${MIGHTY_REX_HOSTNAME:-mighty-${AGENT_USER}-rex}"
REX_TS_TAG="${MIGHTY_REX_TS_TAG:-tag:rex}"

if [[ -n "${MIGHTY_REX_TS_AUTHKEY_FILE:-}" && -f "$MIGHTY_REX_TS_AUTHKEY_FILE" ]]; then
	MIGHTY_REX_TS_AUTHKEY="$(<"$MIGHTY_REX_TS_AUTHKEY_FILE")"
	rm -f "$MIGHTY_REX_TS_AUTHKEY_FILE"
fi

read_secret() {
	local var="$1" prompt="$2"
	if [[ -z "${!var:-}" ]]; then
		read -rsp "$prompt: " "${var?}"
		echo
	fi
	[[ -n "${!var}" ]] || {
		echo "$var is empty" >&2
		exit 1
	}
}

read_secret MIGHTY_ADMIN_PASSWORD "Password for ${ADMIN_USER}"
read_secret MIGHTY_AGENT_PASSWORD "Password for ${AGENT_USER}"
ADMIN_PW="$MIGHTY_ADMIN_PASSWORD"
AGENT_PW="$MIGHTY_AGENT_PASSWORD"

sudo -S -p '' -v <<<"$ADMIN_PW"

# --- no Touch ID for sudo -------------------------------------------------------
if grep -Eq '^[[:space:]]*auth[[:space:]].*pam_tid\.so' /etc/pam.d/sudo_local 2>/dev/null; then
	echo "Turning off Touch ID for sudo (passwords only on mighty)..."
	sudo sed -i '' -E 's/^([[:space:]]*auth[[:space:]].*pam_tid\.so)/#\1/' /etc/pam.d/sudo_local
	sudo chmod 444 /etc/pam.d/sudo_local
fi

if [[ ! -x "$VOXL_SRC" ]]; then
	echo "voxl not found at ${VOXL_SRC}; run 'mise run mighty:voxl-setup' first" >&2
	exit 1
fi

# --- user -------------------------------------------------------------------
if id "$AGENT_USER" >/dev/null 2>&1; then
	echo "User '${AGENT_USER}' already exists"
else
	echo "Creating standard user '${AGENT_USER}'..."
	sudo sysadminctl -addUser "$AGENT_USER" -fullName "$AGENT_NAME" \
		-password "$AGENT_PW" -adminUser "$ADMIN_USER" -adminPassword "$ADMIN_PW"
	# sysadminctl exits 0 even on failure (e.g. duplicate full name)
	id "$AGENT_USER" >/dev/null 2>&1 || {
		echo "Failed to create user '${AGENT_USER}'" >&2
		exit 1
	}
fi

# Earlier versions created an admin: demote it (sudo, /Applications writes).
if dsmemberutil checkmembership -U "$AGENT_USER" -G admin | grep -q 'is a member'; then
	echo "Removing '${AGENT_USER}' from admin..."
	sudo dseditgroup -o edit -d "$AGENT_USER" -t user admin
fi

# The agent must not read your dotfiles, keys or tokens (macOS homes are
# group-readable by staff, which every user is in).
if [[ "$(stat -f %Lp "$HOME")" != 700 ]]; then
	echo "Making ${HOME} private (0700)..."
	chmod 700 "$HOME"
fi

if sysadminctl -secureTokenStatus "$AGENT_USER" 2>&1 | grep -q 'ENABLED'; then
	echo "Secure token already enabled for '${AGENT_USER}'"
else
	echo "Granting secure token to '${AGENT_USER}'..."
	sudo sysadminctl -secureTokenOn "$AGENT_USER" -password "$AGENT_PW" \
		-adminUser "$ADMIN_USER" -adminPassword "$ADMIN_PW"
	sysadminctl -secureTokenStatus "$AGENT_USER" 2>&1 | grep -q ENABLED || {
		echo "Failed to grant secure token to '${AGENT_USER}'" >&2
		exit 1
	}
fi

AGENT_HOME="$(dscl . -read "/Users/${AGENT_USER}" NFSHomeDirectory | awk '{print $2}')"
AGENT_UID="$(id -u "$AGENT_USER")"
AGENT_GID="$(id -g "$AGENT_USER")"
if [[ ! -d "$AGENT_HOME" ]]; then
	sudo createhomedir -c -u "$AGENT_USER" >/dev/null
fi

# --- pre-seed agent prefs (as files, before first login) --------------------
echo "Seeding ${AGENT_HOME} preferences..."
prefs="${AGENT_HOME}/Library/Preferences"
hw_uuid="$(ioreg -rd1 -c IOPlatformExpertDevice | awk -F'"' '/IOPlatformUUID/{print $4}')"
sudo mkdir -p "${prefs}/ByHost" "${AGENT_HOME}/Library/LaunchAgents" "${AGENT_HOME}/Library/Logs/voxl"

for key in DidSeeCloudSetup DidSeePrivacy DidSeeSiriSetup DidSeeTouchIDSetup \
	DidSeeTrueToneSetup DidSeeAppearanceSetup DidSeeScreenTime DidSeeAccessibility \
	DidSeeIntelligence DidSeeTermsOfAddress DidSeeiCloudLoginForStorageServices \
	SkipFirstLoginOptimization; do
	sudo defaults write "${prefs}/com.apple.SetupAssistant" "$key" -bool true
done
# Mirrors what Setup Assistant writes after a manual click-through (macOS 27):
# version-stamped "seen" markers per pane. Skips most panes, but not the Apple
# Account mini Setup Assistant, which loginwindow triggers itself at first login.
os_ver="$(sw_vers -productVersion)"
os_build="$(sw_vers -buildVersion)"
sa="${prefs}/com.apple.SetupAssistant"
for key in LastSeenCloudProductVersion LastSeenAgeRangeSelectionProductVersion \
	LastSeenDiagnosticsProductVersion LastSeenGlassTintUpsellProductVersion \
	LastPreLoginTasksPerformedVersion InitialSetupProductVersion; do
	sudo defaults write "$sa" "$key" "$os_ver"
done
for key in LastSeenBuddyBuildVersion LastPreLoginTasksPerformedBuild InitialSetupBuildVersion; do
	sudo defaults write "$sa" "$key" "$os_build"
done
sudo defaults write "$sa" InitialAccountSetupDate -date "$(date -u '+%Y-%m-%d %H:%M:%S +0000')"
sudo defaults write "$sa" MiniBuddyLaunchReason -int 0
sudo defaults write "$sa" MiniBuddyShouldLaunchToResumeSetup -bool false
sudo defaults write "$sa" selectedFDEEscrowType DeclinedFDE

# Best-effort: Lume notes a stale FirstLogins entry can force Setup Assistant.
sudo /usr/libexec/PlistBuddy -c "Delete :AccountInfo:FirstLogins:${AGENT_USER}" \
	/Library/Preferences/com.apple.loginwindow.plist 2>/dev/null || true

# Best-effort: MiniBuddyLaunch drives the Apple Account mini Setup Assistant
# (loginwindow still re-sets it at first login on macOS 27).
sudo defaults delete "${prefs}/com.apple.loginwindow" MiniBuddyLaunch 2>/dev/null || true
# Don't reopen windows at login: otherwise any app open at reboot (incl. a stray
# Setup Assistant) is relaunched in front of the stream.
sudo defaults write "${prefs}/com.apple.loginwindow" TALLogoutSavesState -bool false
sudo defaults write "${prefs}/ByHost/com.apple.loginwindow.${hw_uuid}" TALLogoutSavesState -bool false
sudo /usr/libexec/PlistBuddy -c "Delete :TALAppsToRelaunchAtLogin" \
	"${prefs}/ByHost/com.apple.loginwindow.${hw_uuid}.plist" 2>/dev/null || true

sudo defaults write "${prefs}/com.apple.screensaver" askForPassword -int 0
sudo defaults write "${prefs}/com.apple.screensaver" askForPasswordDelay -int 0
sudo defaults write "${prefs}/com.apple.screensaver" idleTime -int 0

# Desktop prefs (dark mode, Rex, Dock, widgets) via the agent's own cfprefsd, so
# a logged-in session doesn't serve stale cached values. Installed outside your
# (private) home so the agent can also run it by hand.
sudo install -d -m 755 "$LIBEXEC"
sudo install -m 755 "${HERE}/mighty-agent-prefs.sh" "${HERE}/rex-defaults.sh" "$LIBEXEC/"
sudo launchctl asuser "$AGENT_UID" sudo -u "$AGENT_USER" NONINTERACTIVE=1 \
	"${LIBEXEC}/mighty-agent-prefs.sh"
sudo defaults write "${prefs}/ByHost/com.apple.screensaver.${hw_uuid}" idleTime -int 0

# Exclude agent dev/repo/workspace dirs from Spotlight indexing (skip with a
# warning when running over SSH/Rex without macOS Full Disk Access).
if ! "${HERE}/spotlight-exclusions.sh" --home "$AGENT_HOME"; then
	echo "Warning: skipped Spotlight exclusions for ${AGENT_HOME} (requires Full Disk Access)." >&2
fi

# --- voxl -------------------------------------------------------------------
echo "Installing voxl to ${VOXL}..."
sudo mkdir -p "$(dirname "$VOXL")"
sudo install -m 755 "$VOXL_SRC" "$VOXL"

tailscale_bin="$(command -v tailscale || echo /Applications/Tailscale.app/Contents/MacOS/Tailscale)"
host="${VOXL_HOST:-$("$tailscale_bin" status --json 2>/dev/null | jq -r '.Self.DNSName // empty' | sed 's/\.$//' || true)}"
if [[ -z "$host" ]]; then
	echo "Unable to determine Tailscale DNSName; set VOXL_HOST" >&2
	exit 1
fi

# voxl runs directly (not under caffeinate) so TCC attributes Screen Recording /
# Accessibility to voxl itself; sleep is disabled system-wide via pmset below.
# Shipped Disabled so it doesn't spam permission prompts (KeepAlive respawns)
# before the grants exist; `voxl-enable` (as the agent) flips launchd's
# persistent override on and starts it, surviving later re-runs of this script.
plist="${AGENT_HOME}/Library/LaunchAgents/${LABEL}.plist"
sudo tee "$plist" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${LABEL}</string>
	<key>Disabled</key>
	<true/>
	<key>ProgramArguments</key>
	<array>
		<string>${VOXL}</string>
		<string>--port=${VOXL_PORT}</string>
		<string>--allowed-hosts</string>
		<string>${host}</string>
		<string>--enable-basic-auth=false</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>ThrottleInterval</key>
	<integer>10</integer>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>StandardOutPath</key>
	<string>${AGENT_HOME}/Library/Logs/voxl/voxl.log</string>
	<key>StandardErrorPath</key>
	<string>${AGENT_HOME}/Library/Logs/voxl/voxl.log</string>
</dict>
</plist>
EOF

sudo tee /usr/local/bin/voxl-enable >/dev/null <<EOF
#!/bin/sh
# Run as '${AGENT_USER}' after granting ${VOXL} its Privacy permissions.
set -e
domain="gui/\$(id -u)"
launchctl enable "\${domain}/${LABEL}"
launchctl bootstrap "\${domain}" "\${HOME}/Library/LaunchAgents/${LABEL}.plist" 2>/dev/null ||
	launchctl kickstart -k "\${domain}/${LABEL}"
launchctl print "\${domain}/${LABEL}" | grep -E '^\s+state ='
EOF
sudo chmod 755 /usr/local/bin/voxl-enable

# --- Rex over Tailscale -------------------------------------------------------
# `rex server tailscale on` lasts only until Rex's server restarts, so a login
# LaunchAgent re-runs it each session (and does the first enrollment).
echo "Installing Rex Tailscale login hook..."
sudo install -m 755 "${HERE}/rex-tailscale-on.sh" /usr/local/bin/rex-tailscale-on
rex_plist="${AGENT_HOME}/Library/LaunchAgents/${REX_TS_LABEL}.plist"
sudo tee "$rex_plist" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${REX_TS_LABEL}</string>
	<key>ProgramArguments</key>
	<array>
		<string>/usr/local/bin/rex-tailscale-on</string>
		<string>--hostname</string>
		<string>${REX_TS_HOSTNAME}</string>
		<string>--tag</string>
		<string>${REX_TS_TAG}</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>StandardOutPath</key>
	<string>${AGENT_HOME}/Library/Logs/rex-tailscale.log</string>
	<key>StandardErrorPath</key>
	<string>${AGENT_HOME}/Library/Logs/rex-tailscale.log</string>
</dict>
</plist>
EOF

rex_dir="${AGENT_HOME}/Library/Application Support/rex"
if sudo test -s "${rex_dir}/tsnet/node/tailscaled.state"; then
	echo "Rex Tailscale node already enrolled for '${AGENT_USER}'"
else
	if [[ -z "${MIGHTY_REX_TS_AUTHKEY:-}" && -t 0 ]]; then
		read -rsp "One-time ${REX_TS_TAG} auth key for Rex as ${AGENT_USER} (blank: sign in later): " MIGHTY_REX_TS_AUTHKEY
		echo
	fi
	if [[ -n "${MIGHTY_REX_TS_AUTHKEY:-}" ]]; then
		echo "Staging Rex Tailscale auth key for first login..."
		sudo mkdir -p "$rex_dir"
		sudo chown "${AGENT_UID}:${AGENT_GID}" "${AGENT_HOME}/Library/Application Support" "$rex_dir"
		sudo chmod 700 "$rex_dir"
		printf '%s' "$MIGHTY_REX_TS_AUTHKEY" |
			sudo sh -c 'umask 077; cat >"$1"; chown "$2" "$1"' sh "${rex_dir}/tailscale-authkey" "${AGENT_UID}:${AGENT_GID}"
	fi
fi

# Only chown what we wrote: parts of ~/Library are SIP/container-protected.
sudo chown "${AGENT_UID}:${AGENT_GID}" "${AGENT_HOME}/Library" "$prefs" "${prefs}/ByHost" \
	"${AGENT_HOME}/Library/Logs"
sudo chown -R "${AGENT_UID}:${AGENT_GID}" \
	"${prefs}/com.apple.SetupAssistant.plist" \
	"${prefs}/com.apple.loginwindow.plist" \
	"${prefs}/com.apple.screensaver.plist" \
	"${prefs}/ByHost/com.apple.screensaver.${hw_uuid}.plist" \
	"${prefs}/ByHost/com.apple.loginwindow.${hw_uuid}.plist" \
	"${AGENT_HOME}/Library/LaunchAgents" \
	"${AGENT_HOME}/Library/Logs/voxl"

# Agent already logged in (re-run): load the Rex hook now instead of at next login.
if sudo launchctl print "gui/${AGENT_UID}" >/dev/null 2>&1; then
	sudo launchctl bootout "gui/${AGENT_UID}/${REX_TS_LABEL}" 2>/dev/null || true
	sudo launchctl bootstrap "gui/${AGENT_UID}" "$rex_plist"
fi

# --- no LAN for the agent (except SSH to MIGHTY_AGENT_LAN_SSH) ------------------
# pf matches sockets by local user. TCP to LAN and link-local addresses is
# refused for the agent (including this Mac's own LAN address); UDP stays open
# for DNS and direct WireGuard paths of its Rex node; the tailnet (100.64/10)
# is left to the policy. Undo: sudo launchctl bootout system/dev.dotfiles.agent-lan;
# sudo pfctl -a com.apple/250.dotfiles.agent-lan -F all
LAN_LABEL="dev.dotfiles.agent-lan"
LAN_ANCHOR="com.apple/250.dotfiles.agent-lan"
LAN_LOADER="${LIBEXEC}/agent-lan"
read -ra LAN_SSH <<<"${MIGHTY_AGENT_LAN_SSH:-}"
lan_pass=""
if ((${#LAN_SSH[@]})); then
	lan_pass="pass out quick proto tcp to { ${LAN_SSH[*]} } port 22 user ${AGENT_UID}"
	echo "Blocking '${AGENT_USER}' from LAN TCP, except SSH to ${LAN_SSH[*]}..."
else
	echo "Blocking '${AGENT_USER}' from LAN TCP..."
fi
sudo tee "$LAN_LOADER" >/dev/null <<EOF
#!/bin/sh
# Load the agent's LAN block into pf anchor ${LAN_ANCHOR} if missing, and keep
# pf enabled (LaunchDaemon ${LAN_LABEL}, from mighty-agent-user.sh). --force reloads.
if [ "\$1" = --force ] || [ -z "\$(/sbin/pfctl -a ${LAN_ANCHOR} -s rules 2>/dev/null)" ]; then
	/sbin/pfctl -a ${LAN_ANCHOR} -f - 2>&1 <<'RULES' | grep -v -e ALTQ -e 'flushing of rules' -e 'startup' -e pf.conf -e '^$'
${lan_pass}
block return out quick proto tcp to { 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 fc00::/7 fe80::/10 } user ${AGENT_UID}
RULES
fi
/sbin/pfctl -s info 2>/dev/null | grep -q 'Status: Enabled' || /sbin/pfctl -E >/dev/null 2>&1
exit 0
EOF
sudo chmod 755 "$LAN_LOADER"
lan_plist="/Library/LaunchDaemons/${LAN_LABEL}.plist"
sudo tee "$lan_plist" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>${LAN_LABEL}</string>
	<key>ProgramArguments</key>
	<array>
		<string>${LAN_LOADER}</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>StartInterval</key>
	<integer>300</integer>
	<key>StandardOutPath</key>
	<string>/var/log/${LAN_LABEL}.log</string>
	<key>StandardErrorPath</key>
	<string>/var/log/${LAN_LABEL}.log</string>
</dict>
</plist>
EOF
sudo chown root:wheel "$lan_plist"
sudo chmod 644 "$lan_plist"
sudo launchctl bootout "system/${LAN_LABEL}" 2>/dev/null || true
sudo launchctl bootstrap system "$lan_plist"
sudo "$LAN_LOADER" --force
# Check it bites: you reach this Mac's own sshd on its LAN address, the agent doesn't.
lan_ip="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
if [[ -n "$lan_ip" ]] && /usr/bin/nc -z -G 3 "$lan_ip" 22 >/dev/null 2>&1; then
	if sudo -u "$AGENT_USER" /usr/bin/nc -z -G 3 "$lan_ip" 22 >/dev/null 2>&1; then
		echo "  WARNING: '${AGENT_USER}' still reaches ${lan_ip}:22 (pf rule not active?)" >&2
	else
		echo "  ok: '${AGENT_USER}' refused on ${lan_ip}:22"
	fi
fi
for h in "${LAN_SSH[@]}"; do
	if sudo -u "$AGENT_USER" /usr/bin/nc -z -G 3 "$h" 22 >/dev/null 2>&1; then
		echo "  ok: '${AGENT_USER}' reaches ${h}:22"
	else
		echo "  WARNING: '${AGENT_USER}' can't reach ${h}:22" >&2
	fi
done

# --- LAN SSH key and host keys -------------------------------------------------
ssh_dir="${AGENT_HOME}/.ssh"
if ((${#LAN_SSH[@]})) || [[ -n "${MIGHTY_AGENT_SSH_KEY:-}" ]]; then
	sudo install -d -m 700 -o "$AGENT_UID" -g "$AGENT_GID" "$ssh_dir"
fi
if [[ -n "${MIGHTY_AGENT_SSH_KEY:-}" ]]; then
	key_dest="${ssh_dir}/${MIGHTY_AGENT_SSH_KEY_NAME:-id_ed25519}"
	sudo touch "$key_dest"
	sudo chmod 600 "$key_dest"
	sudo chown "${AGENT_UID}:${AGENT_GID}" "$key_dest"
	printf '%s\n' "$MIGHTY_AGENT_SSH_KEY" | sudo tee "$key_dest" >/dev/null
	sudo ssh-keygen -y -f "$key_dest" | sudo tee "${key_dest}.pub" >/dev/null
	sudo chown "${AGENT_UID}:${AGENT_GID}" "${key_dest}.pub"
	echo "Installed '${AGENT_USER}' SSH key ${key_dest} ($(sudo ssh-keygen -lf "${key_dest}.pub" | awk '{print $2}'))"
fi
known="${ssh_dir}/known_hosts"
for h in "${LAN_SSH[@]}"; do
	sudo test -f "$known" && sudo ssh-keygen -F "$h" -f "$known" >/dev/null 2>&1 && continue
	entry="$(ssh-keygen -F "$h" -f "${HOME}/.ssh/known_hosts" 2>/dev/null | grep -v '^#' || true)"
	if [[ -z "$entry" ]]; then
		entry="$(ssh-keyscan -T 5 "$h" 2>/dev/null || true)"
		[[ -n "$entry" ]] && echo "  ${h}: host key from ssh-keyscan (trust on first use)"
	fi
	if [[ -n "$entry" ]]; then
		printf '%s\n' "$entry" | sudo tee -a "$known" >/dev/null
		sudo chown "${AGENT_UID}:${AGENT_GID}" "$known"
		sudo chmod 644 "$known"
	else
		echo "  WARNING: no host key for ${h}" >&2
	fi
done

# --- 1Password service account for the agent ----------------------------------
if [[ -n "${MIGHTY_AGENT_OP_TOKEN:-}" ]]; then
	op_env="${AGENT_HOME}/${MIGHTY_AGENT_OP_TOKEN_PATH:-.config/op/service-account.env}"
	op_dir="$(dirname "$op_env")"
	sudo -u "$AGENT_USER" mkdir -p "$op_dir"
	sudo chmod 700 "$op_dir"
	if printf 'OP_SERVICE_ACCOUNT_TOKEN=%s\n' "$MIGHTY_AGENT_OP_TOKEN" | sudo cmp -s - "$op_env" 2>/dev/null; then
		echo "'${AGENT_USER}' 1Password service-account token up to date (${op_env})"
	else
		sudo touch "$op_env"
		sudo chmod 600 "$op_env"
		sudo chown "${AGENT_UID}:${AGENT_GID}" "$op_env"
		printf 'OP_SERVICE_ACCOUNT_TOKEN=%s\n' "$MIGHTY_AGENT_OP_TOKEN" | sudo tee "$op_env" >/dev/null
		echo "Installed '${AGENT_USER}' 1Password service-account token (${op_env})"
	fi
fi

echo "Disabling system and display sleep..."
sudo pmset -a sleep 0 displaysleep 0 disksleep 0 autorestart 1

# --- FileVault + auto-login ---------------------------------------------------
complete=false
fv_status="$(fdesetup status)"
case "$fv_status" in
*"FileVault is Off"*)
	if sudo sysadminctl -autologin status 2>&1 | grep -qE "user: ${AGENT_USER}$"; then
		echo "Auto-login already set to '${AGENT_USER}'"
	else
		echo "Enabling auto-login for '${AGENT_USER}'..."
		sudo sysadminctl -autologin set -userName "$AGENT_USER" -password "$AGENT_PW" 2>&1 || true
	fi
	# sysadminctl can fail to write /etc/kcpassword (SACSetAutoLoginPassword
	# error:22, e.g. over SSH), so always (re)write it: NUL-pad the plaintext to
	# a multiple of 12, then XOR with the fixed loginwindow key.
	KCPW="$AGENT_PW" perl -e '
		my @k = (0x7d, 0x89, 0x52, 0x23, 0xd2, 0xbc, 0xdd, 0xea, 0xa3, 0xb9, 0x1f);
		my $p = $ENV{KCPW};
		my $n = (int(length($p) / 12) + 1) * 12;
		$p .= "\0" x ($n - length $p);
		print join "", map { chr(ord(substr($p, $_, 1)) ^ $k[$_ % 11]) } 0 .. $n - 1;
	' | sudo sh -c 'umask 077; cat >/etc/kcpassword; chown root:wheel /etc/kcpassword'
	sudo defaults write /Library/Preferences/com.apple.loginwindow autoLoginUser "$AGENT_USER"
	complete=true
	;;
*"Decryption in progress"*)
	echo "$fv_status"
	;;
*)
	echo "Disabling FileVault..."
	sudo fdesetup disable -inputplist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Username</key>
	<string>${ADMIN_USER}</string>
	<key>Password</key>
	<string>${ADMIN_PW}</string>
</dict>
</plist>
EOF
	fdesetup status
	;;
esac

echo
if [[ "$complete" != true ]]; then
	echo "Not complete: re-run after FileVault decryption finishes (fdesetup status)."
	exit 0
fi

# Report what is actually live, so a re-run lists only the steps still needed.
echo "Complete: after a reboot mighty auto-logs in '${AGENT_USER}'."
if pgrep -u "$AGENT_USER" -f "${VOXL} --port" >/dev/null; then
	echo "  - voxl: streaming as '${AGENT_USER}' at https://${host}/"
else
	cat <<EOF
  - voxl: not running as '${AGENT_USER}'. One-time, as '${AGENT_USER}' at the console
    (vnc://): skip Apple Account sign-in (Other Sign-In Options -> Skip), decline
    FileVault, then in System Settings -> Privacy & Security add ${VOXL} ("+",
    Cmd-Shift-G) to Device Control and Data Access + Screen & System Audio
    Recording (authenticate as ${ADMIN_USER}: ${AGENT_USER} is not an admin), and
    run: voxl-enable
EOF
fi
if pgrep -u "$ADMIN_USER" -f "voxl --port" >/dev/null; then
	echo "  - ${ADMIN_USER}'s voxl holds :${VOXL_PORT}: run voxlctl stop before rebooting."
fi
rex_name="${REX_TS_HOSTNAME}.${host#*.}"
if sudo test -s "${rex_dir}/tsnet/node/tailscaled.state"; then
	echo "  - Rex: on the tailnet as ${rex_name}"
elif sudo test -s "${rex_dir}/tailscale-authkey"; then
	echo "  - Rex: joining as ${rex_name} (now if '${AGENT_USER}' is logged in, else at next login)"
else
	echo "  - Rex: not on the tailnet. As '${AGENT_USER}': rex server tailscale login"
fi
echo "    (log: ~${AGENT_USER}/Library/Logs/rex-tailscale.log)"
# mighty-agent-user-remote.sh points the Rex host itself.
[[ -n "${MIGHTY_REMOTE:-}" ]] ||
	echo "    From your other Mac: rex hosts add mighty-${AGENT_USER} https://${rex_name}"

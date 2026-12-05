#!/usr/bin/env bash
# Mostly hands-off setup of a dedicated remote-work admin user on mighty:
#   - creates the user (no Apple ID / Wallet, so screen lock can be disabled)
#   - grants it a FileVault secure token
#   - pre-seeds its home: Setup Assistant done, no screen lock, no screen saver,
#     dark mode, Rex prefs, Dock (Safari, Rex, System Settings), no desktop widgets
#   - installs voxl system-wide + a LaunchAgent that streams its session at login
#   - disables system sleep, disables FileVault, then enables auto-login
# so mighty comes back to a streamable desktop unattended after any reboot.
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
set -euo pipefail

AGENT_USER="${MIGHTY_AGENT_USER:-agent}"
AGENT_NAME="${MIGHTY_AGENT_FULLNAME:-$AGENT_USER}"
ADMIN_USER="${USER}"
VOXL_SRC="${VOXL_BIN:-$HOME/.cargo/bin/voxl}"
VOXL="/usr/local/bin/voxl"
VOXL_PORT="6901"
LABEL="dev.voxl.server"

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

if [[ ! -x "$VOXL_SRC" ]]; then
	echo "voxl not found at ${VOXL_SRC}; run 'mise run mighty:voxl-setup' first" >&2
	exit 1
fi

# --- user -------------------------------------------------------------------
if id "$AGENT_USER" >/dev/null 2>&1; then
	echo "User '${AGENT_USER}' already exists"
else
	echo "Creating admin user '${AGENT_USER}'..."
	sudo sysadminctl -addUser "$AGENT_USER" -fullName "$AGENT_NAME" -admin \
		-password "$AGENT_PW" -adminUser "$ADMIN_USER" -adminPassword "$ADMIN_PW"
	# sysadminctl exits 0 even on failure (e.g. duplicate full name)
	id "$AGENT_USER" >/dev/null 2>&1 || {
		echo "Failed to create user '${AGENT_USER}'" >&2
		exit 1
	}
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

# Rex: skip first-run onboarding, shared appearance (same as `mise run dot:rex`).
sudo "$(dirname "$0")/rex-defaults.sh" "${prefs}/com.superlogical.rex"

# Dark mode (Rex follows the system appearance for its dark/light theme).
sudo defaults write "${prefs}/.GlobalPreferences" AppleInterfaceStyle -string Dark

# Dock + desktop widgets. Written through the agent's own cfprefsd (asuser) so
# a logged-in session doesn't serve stale cached values; then restart its Dock.
as_agent() { sudo launchctl asuser "$AGENT_UID" sudo -u "$AGENT_USER" "$@"; }
dock_tile() {
	printf '<dict><key>tile-data</key><dict><key>file-data</key><dict>'
	printf '<key>_CFURLString</key><string>file://%s/</string>' "${1// /%20}"
	printf '<key>_CFURLStringType</key><integer>15</integer></dict></dict>'
	printf '<key>tile-type</key><string>file-tile</string></dict>'
}
as_agent defaults write com.apple.dock persistent-apps -array \
	"$(dock_tile /Applications/Safari.app)" \
	"$(dock_tile /Applications/Rex.app)" \
	"$(dock_tile "/System/Applications/System Settings.app")"
as_agent defaults write com.apple.dock show-recents -bool false
as_agent defaults write com.apple.WindowManager StandardHideWidgets -bool true
as_agent defaults write com.apple.WindowManager StageManagerHideWidgets -bool true
as_agent killall Dock 2>/dev/null || true
sudo defaults write "${prefs}/ByHost/com.apple.loginwindow.${hw_uuid}" TALLogoutSavesState -bool false
sudo /usr/libexec/PlistBuddy -c "Delete :TALAppsToRelaunchAtLogin" \
	"${prefs}/ByHost/com.apple.loginwindow.${hw_uuid}.plist" 2>/dev/null || true

sudo defaults write "${prefs}/com.apple.screensaver" askForPassword -int 0
sudo defaults write "${prefs}/com.apple.screensaver" askForPasswordDelay -int 0
sudo defaults write "${prefs}/com.apple.screensaver" idleTime -int 0
sudo defaults write "${prefs}/ByHost/com.apple.screensaver.${hw_uuid}" idleTime -int 0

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

# Only chown what we wrote: parts of ~/Library are SIP/container-protected.
sudo chown "${AGENT_UID}:${AGENT_GID}" "${AGENT_HOME}/Library" "$prefs" "${prefs}/ByHost" \
	"${AGENT_HOME}/Library/Logs"
sudo chown -R "${AGENT_UID}:${AGENT_GID}" \
	"${prefs}/com.apple.SetupAssistant.plist" \
	"${prefs}/com.apple.loginwindow.plist" \
	"${prefs}/com.apple.screensaver.plist" \
	"${prefs}/com.superlogical.rex.plist" \
	"${prefs}/.GlobalPreferences.plist" \
	"${prefs}/ByHost/com.apple.screensaver.${hw_uuid}.plist" \
	"${prefs}/ByHost/com.apple.loginwindow.${hw_uuid}.plist" \
	"${AGENT_HOME}/Library/LaunchAgents" \
	"${AGENT_HOME}/Library/Logs/voxl"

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
if [[ "$complete" == true ]]; then
	cat <<EOF
Complete. On next reboot mighty auto-logs in '${AGENT_USER}' and streams at https://${host}/
  - Only one voxl can bind :${VOXL_PORT}: stop ${ADMIN_USER}'s stream (voxlctl stop) before rebooting.
  - One-time, as '${AGENT_USER}' at the console (vnc://): skip Apple Account sign-in
    (Other Sign-In Options -> Skip), decline FileVault, then in System Settings ->
    Privacy & Security add ${VOXL} ("+", Cmd-Shift-G) to Device Control and
    Data Access + Screen & System Audio Recording, and run: voxl-enable
EOF
else
	echo "Not complete: re-run after FileVault decryption finishes (fdesetup status)."
fi

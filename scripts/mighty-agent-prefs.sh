#!/usr/bin/env bash
# Desktop prefs for the mighty `agent` user: dark mode, Rex prefs, minimal Dock,
# no desktop widgets. Runs as the target user (no sudo), so it can be run from
# the agent's own login:
#   ~<admin>/.dotfiles/scripts/mighty-agent-prefs.sh   (the admin home is group-readable)
# mighty-agent-user.sh runs it for the agent via `launchctl asuser`.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"

# Dark mode (Rex follows the system appearance for its dark/light theme).
defaults write -g AppleInterfaceStyle -string Dark

# Rex: skip first-run onboarding, shared appearance (same as `mise run dot:rex`).
"${here}/rex-defaults.sh"

# Dock: Safari, Rex, System Settings only; no recent apps.
dock_tile() {
	printf '<dict><key>tile-data</key><dict><key>file-data</key><dict>'
	printf '<key>_CFURLString</key><string>file://%s/</string>' "${1// /%20}"
	printf '<key>_CFURLStringType</key><integer>15</integer></dict></dict>'
	printf '<key>tile-type</key><string>file-tile</string></dict>'
}
defaults write com.apple.dock persistent-apps -array \
	"$(dock_tile /Applications/Safari.app)" \
	"$(dock_tile /Applications/Rex.app)" \
	"$(dock_tile "/System/Applications/System Settings.app")"
defaults write com.apple.dock show-recents -bool false

# Hide desktop widgets (normal desktop and Stage Manager).
defaults write com.apple.WindowManager StandardHideWidgets -bool true
defaults write com.apple.WindowManager StageManagerHideWidgets -bool true

# Apply now if logged in (no-ops before first login).
killall Dock 2>/dev/null || true
# Switching the live appearance needs an Automation grant, so only when run by hand.
if [[ -z "${NONINTERACTIVE:-}" ]]; then
	osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' \
		>/dev/null 2>&1 || true
fi

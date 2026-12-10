#!/usr/bin/env bash
# Desktop prefs for the mighty `agent` user: dark mode, Rex prefs, minimal Dock,
# no widgets/hot corners/UI sounds/Siri/Tips, reduced motion, plain wallpaper.
# Runs as the target user (no sudo). mighty-agent-user.sh installs it (with
# rex-defaults.sh) outside the admin's private home and runs it for the agent via
# `launchctl asuser`; the agent can re-run it from its own login:
#   /usr/local/libexec/dotfiles/mighty-agent-prefs.sh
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
# Clicking the wallpaper doesn't sweep windows away (easy to hit remotely).
defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false

# Hot corners off (1 = no action).
for corner in tl tr bl br; do
	defaults write com.apple.dock "wvous-${corner}-corner" -int 1
	defaults write com.apple.dock "wvous-${corner}-modifier" -int 0
done

# Fewer changing pixels to stream: no animations or translucency. macOS only lets
# System Settings (or a Full Disk Access app) write this domain, so anything not
# already on is listed as a manual step at the end.
manual=()
for item in "reduceMotion:Motion:Reduce motion" "reduceTransparency:Display:Reduce transparency"; do
	IFS=: read -r key pane label <<<"$item"
	[[ "$(defaults read com.apple.universalaccess "$key" 2>/dev/null)" == 1 ]] && continue
	defaults write com.apple.universalaccess "$key" -bool true 2>/dev/null ||
		manual+=("System Settings -> Accessibility -> ${pane} -> turn on '${label}'")
done

# Silence UI sounds and alerts for the unattended desktop.
defaults write -g com.apple.sound.uiaudio.enabled -int 0
defaults write -g com.apple.sound.beep.feedback -int 0
defaults write -g com.apple.sound.beep.volume -float 0

# Siri and Siri Suggestions off.
defaults write com.apple.assistant.support "Assistant Enabled" -bool false
defaults write com.apple.Siri StatusMenuVisible -bool false
defaults write com.apple.Siri VoiceTriggerUserEnabled -bool false
defaults write com.apple.lookup.shared LookupSuggestionsDisabled -bool true

# Tips: no welcome/notification nags.
defaults write com.apple.tipsd TPSWaitingToShowWelcomeNotification -int 0
launchctl disable "gui/$(id -u)/com.apple.tipsd" 2>/dev/null || true

# Apply now if logged in (no-ops before first login).
killall Dock 2>/dev/null || true
# Switching the live appearance needs an Automation grant, so only when run by hand.
if [[ -z "${NONINTERACTIVE:-}" ]]; then
	osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' \
		>/dev/null 2>&1 || true
	# Plain wallpaper streams far cheaper than a photo.
	osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Black.png"' \
		>/dev/null 2>&1 || true
fi

echo "Agent desktop prefs applied."
if ((${#manual[@]})); then
	echo
	echo "macOS doesn't allow scripts to change these; please set them by hand once:"
	printf '  - %s\n' "${manual[@]}"
fi

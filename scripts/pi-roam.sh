#!/usr/bin/env bash
# Ensure Pi Roam is installed.
# On mighty: install and start the command-line server via its native installer.
# On other Macs (mair): install and verify the signed macOS desktop app, which
# bundles its own runtime and runs its own Pi (no CLI on PATH).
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

if [[ $(scutil --get LocalHostName) == mighty ]]; then
	pi_roam_bin="$HOME/.local/bin/pi-roam"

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
	exit 0
fi

if [[ $boot == 1 ]]; then
	echo '--boot is only for the mighty CLI server; enable Open at Login in the Pi Roam app instead.' >&2
	exit 2
fi

app_name='Pi Roam.app'
primary="/Applications/$app_name"
fallback="$HOME/Applications/$app_name"
url='https://pi.dev/roam/download?platform=mac'
dest=''
stage=''
backup=''
tmp=''
mount=''

bundle_id() {
	/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

print_app() {
	local app=$1 version build
	version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist" 2>/dev/null || true)
	build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist" 2>/dev/null || true)
	echo "Pi Roam ${version:-unknown} (${build:-unknown}) is installed at $app"
}

verify_app() {
	local app=$1 id team
	if [[ ! -d $app/Contents ]]; then
		echo "not an app bundle: $app" >&2
		return 1
	fi
	id=$(bundle_id "$app")
	if [[ $id != com.earendil.pi-roam ]]; then
		echo "unexpected app at $app (bundle id '${id:-unknown}')" >&2
		return 1
	fi
	if ! codesign --verify --deep --strict "$app" >/dev/null 2>&1; then
		echo "code signature verification failed: $app" >&2
		return 1
	fi
	team=$(codesign -dv --verbose=4 "$app" 2>&1 | awk -F= '/^TeamIdentifier=/{team=$2} END{print team}')
	if [[ $team != 6R72WLY85S ]]; then
		echo "unexpected signing team '${team:-none}' for $app" >&2
		return 1
	fi
	if ! spctl --assess --type execute "$app" >/dev/null 2>&1; then
		echo "Gatekeeper rejected $app" >&2
		return 1
	fi
}

restore_backup() {
	if [[ -n $backup && -d $backup ]]; then
		rm -rf -- "$dest"
		mv "$backup" "$dest" || true
		backup=''
	fi
}

cleanup() {
	if [[ -n $mount && -d $mount ]]; then
		hdiutil detach "$mount" -quiet >/dev/null 2>&1 ||
			hdiutil detach "$mount" -force >/dev/null 2>&1 || true
	fi
	if [[ -n $stage && -d $stage ]]; then
		rm -rf -- "$stage"
	fi
	restore_backup
	if [[ -n $tmp && -d $tmp ]]; then
		rm -rf -- "$tmp"
	fi
}
trap cleanup EXIT

remove_safari_web_app() {
	local candidate=$1 id
	[[ -d $candidate ]] || return 0
	id=$(bundle_id "$candidate")
	[[ $id == com.apple.Safari.WebApp.* ]] || return 0
	echo "Removing Safari web app at $candidate (not the Pi Roam desktop app)"
	rm -rf -- "$candidate"
}

remove_safari_web_app "$primary"
remove_safari_web_app "$fallback"

if [[ -d $primary ]]; then
	if [[ $(bundle_id "$primary") != com.earendil.pi-roam ]]; then
		echo "Refusing to replace non-Pi-Roam app at $primary" >&2
		exit 1
	fi
	dest=$primary
elif [[ -d $fallback ]]; then
	if [[ $(bundle_id "$fallback") != com.earendil.pi-roam ]]; then
		echo "Refusing to replace non-Pi-Roam app at $fallback" >&2
		exit 1
	fi
	dest=$fallback
elif [[ -w /Applications ]]; then
	dest=$primary
else
	dest=$fallback
fi

if [[ $upgrade == 0 && -d $dest ]] && verify_app "$dest"; then
	print_app "$dest"
	exit 0
fi

echo "Downloading Pi Roam from $url"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-roam.XXXXXX")
dmg="$tmp/Pi Roam.dmg"
mount="$tmp/mnt"
curl -fsSL --retry 3 --retry-delay 2 -o "$dmg" "$url"
mkdir -p "$mount"
if ! attach_log=$(hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$dmg" 2>&1); then
	printf '%s\n' "$attach_log" >&2
	echo "Could not mount $dmg" >&2
	exit 1
fi
src="$mount/$app_name"
if [[ ! -d $src ]]; then
	echo "$app_name is missing from the downloaded image" >&2
	exit 1
fi
verify_app "$src"

install_dir=$(dirname "$dest")
if [[ ! -d $install_dir ]]; then
	mkdir -p "$install_dir"
fi
if [[ ! -w $install_dir ]]; then
	echo "Cannot write to $install_dir" >&2
	exit 1
fi

stage="$install_dir/.Pi Roam.installing.$$"
rm -rf -- "$stage"
mkdir -p "$stage"
ditto "$src" "$stage/$app_name"
verify_app "$stage/$app_name"

if [[ -d $dest ]]; then
	backup="$install_dir/.Pi Roam.old.$$"
	rm -rf -- "$backup"
	mv "$dest" "$backup"
fi
mv "$stage/$app_name" "$dest"
if ! verify_app "$dest"; then
	exit 1
fi
old_backup=$backup
backup=''
if [[ -n $old_backup ]]; then
	rm -rf -- "$old_backup"
fi

print_app "$dest"
if pgrep -f "$app_name/Contents/MacOS/Pi Roam" >/dev/null 2>&1; then
	echo 'Quit and reopen Pi Roam to use the new version.'
fi

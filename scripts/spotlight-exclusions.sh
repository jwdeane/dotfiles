#!/usr/bin/env bash
# Exclude dev/repo/workspace directories from macOS Spotlight indexing via
# VolumeConfiguration.plist (:Exclusions). macOS Sequoia+ ignores
# .metadata_never_index in subdirectories, so exclusions must be registered in
# Spotlight's volume configuration and picked up via mdutil.
#
# Usage: spotlight-exclusions.sh [--home DIR] [--dry-run] [--reload] [EXTRA_DIR...]
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
	echo "Spotlight exclusions only apply on macOS; skipping."
	exit 0
fi

target_home="$HOME"
dry_run=0
reload=0
extra_dirs=()

while (($#)); do
	case "$1" in
	--home)
		shift
		target_home="${1:?--home requires a directory}"
		;;
	--dry-run)
		dry_run=1
		;;
	--reload)
		reload=1
		;;
	-h | --help)
		cat <<'EOF'
Usage: spotlight-exclusions.sh [--home DIR] [--dry-run] [--reload] [EXTRA_DIR...]

Add ~/dev, ~/repos, and default workspace/worktree directories under DIR
(default: $HOME) to Spotlight's VolumeConfiguration.plist Exclusions list.
EOF
		exit 0
		;;
	--)
		shift
		extra_dirs+=("$@")
		break
		;;
	-*)
		echo "Unknown option: $1" >&2
		exit 1
		;;
	*)
		extra_dirs+=("$1")
		;;
	esac
	shift
done

target_home="${target_home%/}"

# Default workspace, repo, and agent scratch/worktree directories relative to target_home.
default_rel_dirs=(
	"dev"
	"repos"
	"workspace"
	"workspaces"
	"Projects"
	"Code"
	"src"
	"go"
	"Documents/Codex"
	".codex/worktrees"
	".claude/worktrees"
	"Library/Application Support/Claude/scratch-workspaces"
	"Library/Application Support/Claude/claude-code-vm"
	".gemini/antigravity/scratch"
)

paths=()
for rel in "${default_rel_dirs[@]}"; do
	paths+=("${target_home}/${rel}")
done

for d in ${extra_dirs[@]+"${extra_dirs[@]}"}; do
	d="${d%/}"
	[[ -n "$d" ]] || continue
	if [[ "$d" == /* ]]; then
		paths+=("$d")
	else
		paths+=("${target_home}/${d}")
	fi
done

if [[ -d /System/Volumes/Data ]]; then
	vol="/System/Volumes/Data"
else
	vol="/"
fi
plist="${vol%/}/.Spotlight-V100/VolumeConfiguration.plist"

run_root() {
	if [[ "$EUID" -eq 0 ]]; then
		"$@"
	else
		sudo "$@"
	fi
}

if ((dry_run)); then
	echo "Target plist: ${plist}"
	echo "Would ensure Spotlight exclusions for:"
	printf '  %s\n' "${paths[@]}"
	exit 0
fi

if ! run_root test -f "$plist"; then
	echo "Spotlight config not found at ${plist} (is Spotlight enabled?)." >&2
	exit 1
fi

if ! run_root /usr/bin/plutil -lint "$plist" >/dev/null 2>&1; then
	echo "Cannot read ${plist}: grant Full Disk Access to this terminal/SSH host in System Settings -> Privacy & Security -> Full Disk Access, then re-run." >&2
	exit 2
fi

existing="$(run_root /usr/libexec/PlistBuddy -c "Print :Exclusions" "$plist" 2>/dev/null | sed -n 's/^    //p' || true)"

added=()
for path in "${paths[@]}"; do
	if [[ -n "$existing" ]] && grep -Fxq -- "$path" <<<"$existing"; then
		continue
	fi
	if ! run_root /usr/bin/plutil -extract Exclusions raw "$plist" >/dev/null 2>&1; then
		run_root /usr/bin/plutil -insert Exclusions -json '[]' "$plist"
	fi
	run_root /usr/bin/plutil -insert Exclusions -string "$path" -append "$plist"
	existing="${existing:+$existing$'\n'}${path}"
	added+=("$path")
done

if ((${#added[@]} == 0)); then
	echo "Spotlight exclusions already up to date for ${target_home}."
	((reload)) || exit 0
else
	echo "Added Spotlight exclusions:"
	printf '  %s\n' "${added[@]}"
fi

echo "Reloading Spotlight for ${vol}..."
run_root mdutil -i off "$vol" >/dev/null
run_root mdutil -i on "$vol" >/dev/null

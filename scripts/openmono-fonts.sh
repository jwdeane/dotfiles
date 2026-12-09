#!/usr/bin/env bash
# Install the OpenMono Nerd fonts, the one-cell-wide terminal build of
# OpenMono (a Nerd Fonts patched Iosevka) into ~/Library/Fonts.
#
# Usage: openmono-fonts.sh [--force]
#   Idempotent: exits early when every pinned face is already installed with
#   the expected digest. --force re-downloads and reinstalls.
set -euo pipefail

version=1.001
dest="${HOME}/Library/Fonts"
url="https://github.com/anomalyco/openmono/releases/download/v${version}/OpenMonoNerd-${version}.zip"
# sha256 of OpenMonoNerd-${version}.zip from the v${version} release.
archive_sha256=1ce41fc09ec180244ecc1c15d01da2b755fe49128c47964b8a23e7631dc0e667
# The four shipped faces, and the sha256 of each ttf/ entry in that archive.
faces=(Bold BoldItalic Italic Regular)

face_sha256() {
	case "$1" in
	Bold) echo 26464e323d4deeec7493db484765a79ecfe450a97ab8bb2cce67cabddb417565 ;;
	BoldItalic) echo f0e6aa10d644544f80bd0116ed6f3f4504486306252f8d4ff136de44d6ddde5e ;;
	Italic) echo db7576c05dccb72b11b5e450e8377edeb02ef6af93f5b86d248837b2732cfaaa ;;
	Regular) echo 1e0e5723710fd3d49590c9dce64ec25217df34a41d55c006a887cec87276a035 ;;
	*) return 1 ;;
	esac
}

digest() { shasum -a 256 "$1" | cut -d' ' -f1; }

force=0
if (($# > 0)); then
	[[ $1 == --force ]] || {
		echo "Usage: ${0##*/} [--force]" >&2
		exit 2
	}
	force=1
fi

installed=1
for face in "${faces[@]}"; do
	file="${dest}/OpenMonoNerd-${face}.ttf"
	if [[ ! -f $file ]] || [[ $(digest "$file") != "$(face_sha256 "$face")" ]]; then
		installed=0
		break
	fi
done
if ((installed == 1 && force == 0)); then
	printf 'OpenMono Nerd %s is already installed in %s\n' "$version" "$dest"
	exit 0
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fsSL --retry 3 -o "$work/openmono.zip" "$url"
actual=$(digest "$work/openmono.zip")
if [[ $actual != "$archive_sha256" ]]; then
	printf 'Checksum mismatch for %s: got %s\n' "$url" "$actual" >&2
	exit 1
fi

unzip -q "$work/openmono.zip" -d "$work"
mkdir -p "$dest"
for face in "${faces[@]}"; do
	src="${work}/OpenMonoNerd-${version}/ttf/OpenMonoNerd-${face}.ttf"
	target="${dest}/OpenMonoNerd-${face}.ttf"
	cp -- "$src" "${target}.tmp"
	actual=$(digest "${target}.tmp")
	if [[ $actual != "$(face_sha256 "$face")" ]]; then
		rm -f -- "${target}.tmp"
		printf 'Checksum mismatch for %s: got %s\n' "$src" "$actual" >&2
		exit 1
	fi
	mv -- "${target}.tmp" "$target"
	printf 'Installed %s\n' "$target"
done

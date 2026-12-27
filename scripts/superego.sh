#!/usr/bin/env bash
# Install Superego (macOS app + ~/.local/bin/superego CLI) through the upstream
# installer when missing. The app updates itself afterward; with --upgrade,
# reinstall the latest release now (refuses while the app is open).
set -euo pipefail

usage() {
	echo "usage: ${0##*/} [--upgrade]" >&2
}

upgrade=0
if [[ $# -gt 1 ]]; then
	usage
	exit 2
fi
case "${1:-}" in
"") ;;
--upgrade) upgrade=1 ;;
*)
	usage
	exit 2
	;;
esac

if [[ $(uname -s) != Darwin ]]; then
	echo 'superego.sh installs the macOS app; other platforms are not managed here.' >&2
	exit 2
fi

cli="$HOME/.local/bin/superego"
if [[ $upgrade == 0 && -x $cli ]]; then
	exit 0
fi

# The upstream installer downloads the release app with gh (signed in) and
# writes the CLI wrapper the app's Settings → Command line would install.
if ! command -v gh >/dev/null 2>&1; then
	echo 'warning: gh is missing; cannot install Superego (brew install gh, gh auth login)' >&2
	exit 1
fi

curl -fsSL https://raw.githubusercontent.com/githubnext/superego/main/scripts/install-machine.sh |
	bash -s -- --release

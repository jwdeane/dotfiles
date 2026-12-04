#!/usr/bin/env bash
set -euo pipefail

VOXL_VERSION="0.4.0"
VOXL_BIN="$HOME/.cargo/bin/voxl"
VOXL_PORT="6901"

missing_deps=()
for pkg in esbuild opus pkgconf x264; do
	if ! brew list --versions "$pkg" >/dev/null 2>&1; then
		missing_deps+=("$pkg")
	fi
done

if ((${#missing_deps[@]} > 0)); then
	echo "Installing missing voxl-server build deps (${missing_deps[*]})..."
	mise bootstrap packages apply
fi

if [[ -x "$VOXL_BIN" ]] && [[ "$("$VOXL_BIN" --version 2>/dev/null || true)" == "voxl ${VOXL_VERSION}" ]]; then
	echo "voxl ${VOXL_VERSION} already installed at ${VOXL_BIN}"
else
	echo "Installing voxl-server ${VOXL_VERSION} via cargo..."
	cargo install voxl-server --version "$VOXL_VERSION" --locked
fi

echo "Configuring Tailscale Serve '/' -> http://127.0.0.1:${VOXL_PORT}..."
tailscale serve --bg --set-path=/ "http://127.0.0.1:${VOXL_PORT}"
tailscale serve status

cat <<'EOF'

Manual macOS TCC permissions required for Rex on mighty:
  - System Settings -> Privacy & Security -> Screen Recording -> enable Rex
  - System Settings -> Privacy & Security -> Accessibility    -> enable Rex

Then start the stream with: voxlctl start
EOF

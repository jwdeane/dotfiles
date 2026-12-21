#!/bin/sh
set -eu

cert="$HOME/.local/share/cloudflare-ca/cloudflare-ca.pem"
if [ -r "$cert" ]; then
	export NODE_EXTRA_CA_CERTS="$cert"
fi

if [ "$#" -gt 0 ]; then
	exec "$@"
fi

if [ -r "$cert" ]; then
	/bin/launchctl setenv NODE_EXTRA_CA_CERTS "$cert"
fi

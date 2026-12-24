#!/usr/bin/env bash
# Provision the Cloudflare Zero Trust root CA for macOS OS and application trust stores.
#
# Hybrid design:
#   1. Prefers the WARP-managed cert at /Library/Application Support/Cloudflare/installed_cert.pem
#      (automated deployment via "Install CA to system certificate store"), or an explicit
#      cert path via $1 / $CLOUDFLARE_CA_CERT.
#   2. Caches the cert at ~/.local/share/cloudflare-ca/cloudflare-ca.pem so tools and
#      fallback keychain installs survive if WARP automated CA deployment is later disabled.
#   3. Verifies macOS Keychain trust (Step 4) and optionally installs into System.keychain.
#   4. Builds a combined CA bundle (macOS system roots + Cloudflare CA) for tools whose
#      CA env vars replace rather than append to the default trust store (SSL_CERT_FILE,
#      REQUESTS_CA_BUNDLE, CURL_CA_BUNDLE, AWS_CA_BUNDLE).
#   Login LaunchAgents do not read shell startup files. The companion launchd-ca.sh
#   publishes the cached Node CA at login and can wrap jobs that start concurrently.
#
#   5. Configures Firefox (and Firefox Developer Edition) to trust macOS enterprise roots
#      via distribution/policies.json (Step 5).
#   6. Provisions a BuildKit buildx builder with proxy networking (Step 6) so HTTP(S)
#      requests from Dockerfile RUN stages trust Gateway's TLS inspection CA. OrbStack
#      injects host CAs into running containers, not into build RUN stages.
#
# Usage:
#   cloudflare-ca.sh [--install-keychain] [CERT_PATH]
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
	exit 0
fi

install_keychain=0
explicit_cert="${CLOUDFLARE_CA_CERT:-}"

while (($# > 0)); do
	case "$1" in
	--install-keychain)
		install_keychain=1
		shift
		;;
	-h | --help)
		sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		explicit_cert="$1"
		shift
		;;
	esac
done

warp_cert="/Library/Application Support/Cloudflare/installed_cert.pem"
ca_dir="$HOME/.local/share/cloudflare-ca"
cached_cert="$ca_dir/cloudflare-ca.pem"
combined_bundle="$ca_dir/ca-bundle.pem"
system_bundle="/etc/ssl/cert.pem"

source_cert=""
source_label=""
if [[ -n "$explicit_cert" && -r "$explicit_cert" ]]; then
	source_cert="$explicit_cert"
	source_label="explicit"
elif [[ -r "$warp_cert" ]]; then
	source_cert="$warp_cert"
	source_label="WARP automated"
elif [[ -r "$cached_cert" ]]; then
	source_cert="$cached_cert"
	source_label="cached fallback"
else
	echo "cloudflare-ca: no Cloudflare root certificate found (skipping)"
	exit 0
fi

if ! openssl x509 -in "$source_cert" -noout >/dev/null 2>&1; then
	echo "cloudflare-ca: invalid X.509 PEM certificate: $source_cert" >&2
	exit 1
fi

mkdir -p "$ca_dir"

if [[ "$source_cert" != "$cached_cert" ]]; then
	if [[ ! -f "$cached_cert" ]] || ! cmp -s "$source_cert" "$cached_cert"; then
		cp "$source_cert" "$cached_cert"
		chmod 0644 "$cached_cert"
		echo "cloudflare-ca: cached cert from ${source_label} -> ${cached_cert}"
	fi
fi

# Step 4: Verify macOS Keychain trust; install into System.keychain if missing/untrusted.
if ! security verify-cert -c "$cached_cert" >/dev/null 2>&1; then
	if [[ "$install_keychain" -eq 1 || -t 0 ]]; then
		echo "cloudflare-ca: trusting cert in macOS System.keychain (sudo required)"
		sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$cached_cert"
	else
		echo "cloudflare-ca: cert is not trusted in System.keychain; run:" >&2
		echo "  mise run dot:ca -- --install-keychain" >&2
	fi
fi

# Step 5a: Build combined CA bundle (system roots + Cloudflare CA) for tools that
# replace their default CA store when SSL_CERT_FILE / REQUESTS_CA_BUNDLE / CURL_CA_BUNDLE is set.
if [[ -r "$system_bundle" ]]; then
	tmp_bundle="$(mktemp "$ca_dir/.ca-bundle.XXXXXX")"
	trap 'rm -f "$tmp_bundle"' EXIT
	{
		cat "$system_bundle"
		printf '\n# Cloudflare Zero Trust Root CA\n'
		cat "$cached_cert"
		printf '\n'
	} >"$tmp_bundle"
	chmod 0644 "$tmp_bundle"
	if [[ ! -f "$combined_bundle" ]] || ! cmp -s "$tmp_bundle" "$combined_bundle"; then
		mv "$tmp_bundle" "$combined_bundle"
		echo "cloudflare-ca: updated combined CA bundle -> ${combined_bundle}"
	else
		rm -f "$tmp_bundle"
	fi
	trap - EXIT
else
	echo "cloudflare-ca: system CA bundle not found at ${system_bundle}" >&2
fi

# Step 5b: Configure Firefox to trust macOS System Keychain roots (ImportEnterpriseRoots).
# Brave and Chrome 113+ on macOS already merge user-trusted System Keychain roots.
firefox_policy='{"policies":{"Certificates":{"ImportEnterpriseRoots":true}}}'
for app in \
	"/Applications/Firefox.app" \
	"/Applications/Firefox Developer Edition.app"; do
	resources_dir="$app/Contents/Resources"
	[[ -d "$resources_dir" ]] || continue
	dist_dir="$resources_dir/distribution"
	policy_file="$dist_dir/policies.json"
	if [[ -f "$policy_file" ]]; then
		if ! grep -q '"ImportEnterpriseRoots"[[:space:]]*:[[:space:]]*true' "$policy_file" 2>/dev/null; then
			echo "cloudflare-ca: ${policy_file} exists without ImportEnterpriseRoots; merge manually" >&2
		fi
		continue
	fi
	if [[ -w "$resources_dir" ]]; then
		mkdir -p "$dist_dir"
		printf '%s\n' "$firefox_policy" >"$policy_file"
		echo "cloudflare-ca: enabled ImportEnterpriseRoots -> ${policy_file}"
	else
		echo "cloudflare-ca: cannot write ${policy_file} (not writable by current user)" >&2
	fi
done

# Step 6: Provision a BuildKit builder whose proxy network injects its CA into
# Dockerfile RUN stages. OrbStack trusts host CAs in running containers (including
# this builder container) but not in BuildKit build steps, so apk/go mod download
# fail under Gateway TLS inspection without it.
setup_docker_buildx() {
	command -v docker >/dev/null 2>&1 || return 0
	if ! docker info >/dev/null 2>&1; then
		if command -v orb >/dev/null 2>&1; then
			orb start >/dev/null 2>&1 || true
		fi
	fi
	if ! docker info >/dev/null 2>&1; then
		echo "cloudflare-ca: Docker is not running; start it and rerun 'mise run dot:ca' to configure CA-safe Docker builds" >&2
		return 0
	fi
	if ! docker buildx version >/dev/null 2>&1; then
		echo "cloudflare-ca: docker buildx unavailable; skipping BuildKit CA proxy builder" >&2
		return 0
	fi

	# Do not let BUILDX_BUILDER from .zshenv interfere with inspect/create.
	unset BUILDX_BUILDER

	local builder="cloudflare-ca"
	local image="moby/buildkit:v0.35.2"
	local inspect=""
	if inspect="$(docker buildx inspect "$builder" 2>/dev/null)"; then
		if ! grep -q 'default-load="true"' <<<"$inspect" ||
			! grep -q "image=\"$image\"" <<<"$inspect" ||
			! grep -q -- '--proxy-network' <<<"$inspect"; then
			docker buildx rm "$builder" >/dev/null
		fi
	fi
	if ! docker buildx inspect "$builder" >/dev/null 2>&1; then
		docker buildx create \
			--name "$builder" \
			--driver docker-container \
			--driver-opt "image=$image" \
			--driver-opt default-load=true \
			--buildkitd-flags '--proxy-network' \
			--bootstrap >/dev/null
		echo "cloudflare-ca: created BuildKit builder '${builder}' (${image}, proxy network)"
	else
		docker buildx inspect --bootstrap "$builder" >/dev/null 2>&1 || true
	fi
	docker buildx use "$builder" >/dev/null
}

setup_docker_buildx

# Publish immediately in the current launchd session after provisioning.
/bin/sh "$(dirname "$0")/launchd-ca.sh"
echo "cloudflare-ca: ready (${source_label})"

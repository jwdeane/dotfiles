#!/usr/bin/env bash
# Run the mighty `agent` setup from another Mac (e.g. mair) over SSH, with Rex's
# Tailscale node enrolled hands-free:
#   1. checks mighty's ~/.dotfiles matches this checkout (push first)
#   2. checks whether the agent's Rex already answers on the tailnet; if not,
#   3. mints a single-use, pre-approved, tagged auth key here (ts-authkey, from
#      an OAuth client in TS_OAUTH_CLIENT_ID/_SECRET: values or op:// refs), so
#      mighty never holds a Tailscale credential, and hands it over SSH stdin
#      into a 0600 temp file on mighty
#   3b. if MIGHTY_AGENT_SSH_KEY is set (an op:// ref or a file), hands that
#      private key over the same way, for the agent's LAN SSH fallback; if it
#      can't be read (e.g. 1Password locked), the setup falls back to a copy
#      already on mighty
#   4. runs the setup task there interactively (admin password is prompted)
#   5. waits for the agent's Rex if it's joining, and points the Rex host at it
#      only when the host's address differs
#
# Env: MIGHTY_SSH_HOST (mighty), MIGHTY_REMOTE_TASK (mighty:agent-user:fnox),
#      MIGHTY_REX_TS_TAG (tag:rex), MIGHTY_REX_HOSTNAME (mighty-agent-rex),
#      MIGHTY_REX_LABEL (mighty-agent: the `rex hosts` label, <machine>-<user>),
#      MIGHTY_AGENT_SSH_KEY (unset: no key handed over)
set -euo pipefail

host="${MIGHTY_SSH_HOST:-mighty}"
task="${MIGHTY_REMOTE_TASK:-mighty:agent-user:fnox}"
tag="${MIGHTY_REX_TS_TAG:-tag:rex}"
rex_name="${MIGHTY_REX_HOSTNAME:-mighty-agent-rex}"
label="${MIGHTY_REX_LABEL:-mighty-${MIGHTY_AGENT_USER:-agent}}"
repo="$(cd "$(dirname "$0")/.." && pwd)"

# Temp files handed to mighty; the setup consumes them, this is the fallback.
remote_tmp=()
cleanup() { ((${#remote_tmp[@]} == 0)) || ssh "$host" rm -f "${remote_tmp[@]}" 2>/dev/null || true; }
trap cleanup EXIT
hand_over() { # stdin -> a 0600 temp file on mighty; prints its path
	ssh "$host" 'umask 077; f="$(mktemp)"; cat >"$f"; echo "$f"'
}

die() {
	echo "$*" >&2
	exit 1
}

# --- 1. same code on both ends ----------------------------------------------
[[ -z "$(git -C "$repo" status --porcelain)" ]] || die "Uncommitted changes in ${repo}: commit and push first"
local_head="$(git -C "$repo" rev-parse HEAD)"
echo "Updating ${host}:~/.dotfiles..."
ssh "$host" 'git -C ~/.dotfiles pull --ff-only --quiet'
remote_head="$(ssh "$host" 'git -C ~/.dotfiles rev-parse HEAD')"
[[ "$remote_head" == "$local_head" ]] ||
	die "${host} is at ${remote_head:0:7}, local at ${local_head:0:7}: push first"

# --- 2. already on the tailnet? ----------------------------------------------------
suffix="$(tailscale status --json | jq -r '.MagicDNSSuffix // empty')"
[[ -n "$suffix" ]] || die "Can't read the MagicDNS suffix (is Tailscale up here?)"
endpoint="https://${rex_name}.${suffix}"
reachable() { rex --timeout 5s -S "$endpoint" whoami >/dev/null 2>&1; }

remote_env="MIGHTY_REMOTE=1"
if reachable; then
	echo "${rex_name} is already on the tailnet: no auth key needed."
	joined=true
else
	joined=false
	# --- 3. mint, and hand over SSH stdin into a 0600 temp file on mighty ------------
	echo "Minting a single-use ${tag} auth key..."
	mint=("${repo}/home/.local/bin/ts-authkey" --tags "$tag" --expiry 900 --description "rex-${rex_name}")
	# op:// refs: resolve them for the mint only, not the whole SSH session.
	[[ "${TS_OAUTH_CLIENT_SECRET:-}" == op://* ]] && mint=(op run --no-masking -- "${mint[@]}")
	key="$("${mint[@]}")"
	remote_key="$(printf '%s' "$key" | hand_over)"
	unset key
	remote_tmp+=("$remote_key")
	remote_env+=" MIGHTY_REX_TS_AUTHKEY_FILE=${remote_key}"
fi

# --- 3b. the agent's LAN SSH key ------------------------------------------------
if [[ -n "${MIGHTY_AGENT_SSH_KEY:-}" ]]; then
	ssh_key=""
	if [[ "$MIGHTY_AGENT_SSH_KEY" == op://* ]]; then
		ssh_key="$(op read "$MIGHTY_AGENT_SSH_KEY" 2>/dev/null || true)"
	elif [[ -f "$MIGHTY_AGENT_SSH_KEY" ]]; then
		ssh_key="$(<"$MIGHTY_AGENT_SSH_KEY")"
	fi
	if [[ "$ssh_key" == "-----BEGIN OPENSSH PRIVATE KEY-----"* ]]; then
		echo "Handing over the agent's LAN SSH key..."
		remote_ssh_key="$(printf '%s\n' "$ssh_key" | hand_over)"
		remote_tmp+=("$remote_ssh_key")
		remote_env+=" MIGHTY_AGENT_SSH_KEY_FILE=${remote_ssh_key}"
	else
		echo "WARNING: couldn't read an OpenSSH private key from MIGHTY_AGENT_SSH_KEY; the setup uses a copy already on ${host}, if any" >&2
	fi
	unset ssh_key
fi

# --- 4. setup (interactive: prompts come over the SSH tty) ----------------------
ssh -t "$host" "exec zsh -lic '${remote_env} mise run ${task}'"

# --- 5. reach the agent's Rex and point the host at it ----------------------------
if [[ "$joined" == false ]]; then
	echo "Waiting for ${endpoint} (enrollment runs at ${MIGHTY_AGENT_USER:-agent}'s login)..."
	for _ in $(seq 40); do
		reachable && joined=true && break
		sleep 3
	done
	[[ "$joined" == true ]] ||
		die "Not reachable yet. Check: ssh ${host} sudo cat ~${MIGHTY_AGENT_USER:-agent}/Library/Logs/rex-tailscale.log"
fi

host_has() { # LABEL [ENDPOINT]: the host exists (and has ENDPOINT)
	rex hosts list --json | jq -e --arg l "$1" --arg e "${2:-}" \
		'any(.hosts[]?; (.host.label // "" | ascii_downcase) == ($l | ascii_downcase)
			and ($e == "" or any(.host.endpoints[]?; . == $e)))' >/dev/null
}
if host_has "$label" "$endpoint"; then
	echo "Rex host '${label}' -> ${endpoint} (unchanged)"
	exit 0
fi
if host_has "$label"; then
	rex hosts edit "$label" --endpoint "$endpoint" >/dev/null
else
	rex hosts add "$label" "$endpoint" >/dev/null
fi
# The Rex app keeps its own server list and can write the old endpoint back
# over the CLI's edit, so check it stuck.
if host_has "$label" "$endpoint"; then
	echo "Rex host '${label}' -> ${endpoint}"
else
	echo "Rex host '${label}' didn't keep ${endpoint} (the Rex app's server list overrides it): change its address in the Rex app." >&2
fi

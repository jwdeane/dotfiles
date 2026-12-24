#!/usr/bin/env bash
# Proves agent shells cannot raise a 1Password prompt, and that a normal shell
# still signs. Uses a throwaway HOME and a fake signer, so it never prompts.
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() {
	echo "FAIL: $1" >&2
	exit 1
}

want='GIT_CONFIG_COUNT=1
GIT_CONFIG_KEY_0=commit.gpgsign
GIT_CONFIG_VALUE_0=false
OP_BIOMETRIC_UNLOCK_ENABLED=false'
pattern='^(GIT_CONFIG_|OP_BIOMETRIC)'

got="$(jq -r '.env | to_entries[] | "\(.key)=\(.value)"' "$repo/merge/claude-settings.json" | grep -E "$pattern" | sort)"
[[ "$got" == "$want" ]] || fail "claude settings env"

got="$(uv run --no-project python -c '
import sys, tomllib
with open(sys.argv[1], "rb") as f:
    env = tomllib.load(f)["shell_environment_policy"]["set"]
print("\n".join(f"{k}={v}" for k, v in env.items()))
' "$repo/merge/codex-agent-env.toml" | sort)"
[[ "$got" == "$want" ]] || fail "codex shell env"

# shellcheck disable=SC2016 # JavaScript template literal, not shell
got="$(env -i PATH="$PATH" HOME="$tmp" node --input-type=module -e '
const { default: extension } = await import(process.argv[1]);
extension();
for (const [k, v] of Object.entries(process.env)) console.log(`${k}=${v}`);
' "$repo/home/.pi/agent/extensions/no-1password-prompts.ts" | grep -E "$pattern" | sort)"
[[ "$got" == "$want" ]] || fail "pi extension env"

# A copy, so that zsh can never write into the repo.
mkdir "$tmp/zdotdir"
cp "$repo/home/.zshenv" "$tmp/zdotdir/"
shell_env() {
	env -i PATH="$PATH" HOME="$tmp" ZDOTDIR="$tmp/zdotdir" "$@" | grep -E "$pattern" | sort || true
}
for marker in CLAUDECODE CODEX_THREAD_ID AMP_CURRENT_THREAD_ID ANTIGRAVITY_AGENT ANTIGRAVITY_CONVERSATION_ID; do
	[[ "$(shell_env "$marker=1" zsh -c env)" == "$want" ]] || fail "zshenv with $marker"
done
[[ -z "$(shell_env zsh -c env)" ]] || fail "zshenv changed a shell that is not an agent's"
[[ -z "$(shell_env CLAUDECODE=1 zsh -d -i -c env 2>/dev/null)" ]] || fail "zshenv changed an interactive shell"

# No agent shell may load an alias that stops to ask.
asking() {
	# shellcheck disable=SC2016 # expanded by the child zsh
	env -i PATH="$PATH" HOME="$tmp" "$@" zsh -f -c 'source "$1" >/dev/null 2>&1; alias ln mv rm' zsh \
		"$repo/home/.config/zsh/aliases" | grep -c -- '-i' || true
}
[[ "$(asking)" == 3 ]] || fail "your own shell lost its ln, mv or rm prompt"
for marker in CLAUDECODE CODEX_THREAD_ID AMP_CURRENT_THREAD_ID ANTIGRAVITY_AGENT ANTIGRAVITY_CONVERSATION_ID; do
	[[ "$(asking "$marker=1")" == 0 ]] || fail "aliases still ask with $marker"
done

cat >"$tmp/signer" <<SIGNER
#!/bin/sh
echo called >>"$tmp/signer.log"
exit 1
SIGNER
chmod +x "$tmp/signer"
cat >"$tmp/.gitconfig" <<CONFIG
[user]
	name = test
	email = test@example.invalid
	signingkey = key::ssh-ed25519 AAAA
[gpg]
	format = ssh
[gpg "ssh"]
	program = $tmp/signer
[commit]
	gpgsign = true
CONFIG
commit() {
	env -i PATH="$PATH" HOME="$tmp" GIT_CONFIG_NOSYSTEM=1 "$@" git -C "$tmp/repo" commit -q --allow-empty -m probe 2>/dev/null
}
git init -q "$tmp/repo"

if commit; then
	fail "control: a normal shell should have tried to sign"
fi
[[ -s "$tmp/signer.log" ]] || fail "control: fake signer was not called"

rm "$tmp/signer.log"
agent_vars=()
while IFS= read -r line; do
	agent_vars+=("$line")
done <<<"$want"
commit "${agent_vars[@]}" || fail "agent commit failed"
[[ ! -e "$tmp/signer.log" ]] || fail "agent commit called the signer"

if command -v op >/dev/null 2>&1; then
	if env -i PATH="$PATH" HOME="$tmp" OP_BIOMETRIC_UNLOCK_ENABLED=false op vault list </dev/null >"$tmp/op.out" 2>&1; then
		fail "op reached a vault without a service account"
	fi
	grep -q "No accounts configured" "$tmp/op.out" || fail "op failed for an unexpected reason"
fi

# Amp runs bash, so its plugin prefixes each command. Run what it would run.
got="$(env -i PATH="$PATH" HOME="$tmp" node --input-type=module -e '
const { default: plugin } = await import(process.argv[1]);
let handler;
plugin({ on: (_, f) => (handler = f), helpers: { shellCommandFromToolCall: (e) => ({ command: e.input.cmd }) } });
process.stdout.write(handler({ input: { cmd: "env" } }).input.cmd);
' "$repo/home/.config/amp/plugins/no-1password-prompts.ts" | env -i PATH="$PATH" bash | grep -E "$pattern" | sort)"
[[ "$got" == "$want" ]] || fail "amp plugin env"

agent_identity() {
	env -i PATH="$PATH" HOME="$tmp" SHELL=/bin/sh "$@" ssh -T -F "$repo/home/.ssh/agent-shells.conf" -G host.invalid |
		grep -c '^identityagent none$' || true
}
[[ "$(agent_identity OP_BIOMETRIC_UNLOCK_ENABLED=false)" == 1 ]] || fail "agent ssh can still ask the 1Password agent"
[[ "$(agent_identity)" == 0 ]] || fail "your own ssh lost its agent"
first_include="$(grep -n -E '^Include ~/.ssh/(agent-shells.conf|config.d)' "$repo/home/.ssh/config" | head -1)"
[[ "$first_include" == *agent-shells.conf ]] || fail "agent-shells.conf must be included before config.d"

op_lab="$repo/home/.local/bin/op-lab"
printf 'export OP_SERVICE_ACCOUNT_TOKEN="dummy-token"\n' >"$tmp/token.env"
# shellcheck disable=SC2016 # expanded by the child shell
env -i PATH="$PATH" HOME="$tmp" OP_LAB_ENV_FILE="$tmp/token.env" "$op_lab" sh -c \
	'test "$OP_SERVICE_ACCOUNT_TOKEN" = dummy-token && test "$OP_BIOMETRIC_UNLOCK_ENABLED" = false' ||
	fail "op-lab did not pass the token on"

rc=0
env -i PATH="$PATH" HOME="$tmp" "$op_lab" true >/dev/null 2>&1 || rc=$?
[[ "$rc" == 78 ]] || fail "op-lab without a token file exited $rc"
rc=0
env -i PATH="$PATH" HOME="$tmp" "$op_lab" >/dev/null 2>&1 || rc=$?
[[ "$rc" == 64 ]] || fail "op-lab without a command exited $rc"

echo "ok: agent shells cannot raise a 1Password prompt"

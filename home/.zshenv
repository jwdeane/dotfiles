# Auto-detect MISE_ENV from the macOS LocalHostName so the host overlays
# (~/.config/mise/config.<host>.toml) load: the only host-specific package
# exception left is Tailscale (app on mair, tailscaled daemon on mighty).
if [[ -z "${MISE_ENV:-}" && "$(uname -s)" == "Darwin" ]]; then
  _mise_host=$(scutil --get LocalHostName 2>/dev/null || hostname -s)
  case "$_mise_host" in
    mair|mighty) export MISE_ENV="$_mise_host" ;;
  esac
  unset _mise_host
fi

export ZDR_CMD=1

# Delta pager styling for git diffs.
export DELTA_FEATURES="diff-so-fancy diff-so-fancy-syntax"

# macOS native TLS + Cloudflare Zero Trust root CA for runtimes/CLIs that bypass
# the macOS System Keychain. Built by `mise run dot:ca` (scripts/cloudflare-ca.sh).
if [[ "$OSTYPE" == darwin* ]]; then
  export UV_SYSTEM_CERTS=true
  export DENO_TLS_CA_STORE=system

  _cf_ca_cert=""
  if [[ -r "$HOME/.local/share/cloudflare-ca/cloudflare-ca.pem" ]]; then
    _cf_ca_cert="$HOME/.local/share/cloudflare-ca/cloudflare-ca.pem"
  elif [[ -r "/Library/Application Support/Cloudflare/installed_cert.pem" ]]; then
    _cf_ca_cert="/Library/Application Support/Cloudflare/installed_cert.pem"
  fi
  if [[ -n "$_cf_ca_cert" ]]; then
    export NODE_EXTRA_CA_CERTS="$_cf_ca_cert"
  fi
  unset _cf_ca_cert

  if [[ -r "$HOME/.local/share/cloudflare-ca/ca-bundle.pem" ]]; then
    export SSL_CERT_FILE="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
    export REQUESTS_CA_BUNDLE="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
    export CURL_CA_BUNDLE="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
    export AWS_CA_BUNDLE="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
    export GIT_SSL_CAINFO="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
    export COMPOSER_CAFILE="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
    export CARGO_HTTP_CAINFO="$HOME/.local/share/cloudflare-ca/ca-bundle.pem"
  fi

  # BuildKit builder with proxy networking; provisioned by cloudflare-ca.sh.
  # OrbStack injects host CAs into containers but not Dockerfile RUN steps.
  if [[ -f "$HOME/.docker/buildx/instances/cloudflare-ca" ]]; then
    export BUILDX_BUILDER=cloudflare-ca
  fi
fi

# Vite+ bin (https://viteplus.dev)
# The generated env prepends $VP_HOME/bin and appends $VP_HOME/fallback-bin.
# .zshenv runs for every zsh (including non-interactive children), while mise
# activate only runs from .zshrc; re-prepending Vite+'s bin here puts its shims
# and stale bins ahead of mise's tool paths and shims, so a repo's pinned tools
# lose (mise keeps entries in their inherited order). Keep the incoming order
# and only add Vite+'s dirs when they are missing.
if [[ -f "$HOME/.vite-plus/env" ]]; then
  _vp_path="$PATH"
  . "$HOME/.vite-plus/env"
  PATH="$_vp_path"
  if [[ ":$PATH:" != *":$VP_HOME/bin:"* ]]; then
    PATH="${PATH:+$PATH:}$VP_HOME/bin"
  fi
  if [[ ":$PATH:" != *":$VP_HOME/fallback-bin:"* ]]; then
    PATH="${PATH:+$PATH:}$VP_HOME/fallback-bin"
  fi
  export PATH
  unset _vp_path
fi

# Load shell aliases in non-interactive Antigravity sessions (e.g. ! commands and unsandboxed runs)
if [[ ! -o interactive ]] && { [[ -n "${ANTIGRAVITY_AGENT:-}${ANTIGRAVITY_APP_DATA_DIR:-}${ANTIGRAVITY_CONVERSATION_ID:-}${ANTIGRAVITY_LS_VERSION:-}" ]] || [[ "$(ps -o comm= -p $PPID 2>/dev/null)" == (*agy*|*antigravity*) ]]; }; then
  if [[ -f "$HOME/.config/zsh/aliases" ]]; then
    source "$HOME/.config/zsh/aliases"
    unalias rm mv ln cat 2>/dev/null
  fi

  # eza outputs nothing when stdin is /dev/null (non-TTY) and no path is given; default to "."
  eza() {
    if [[ ! -t 0 ]]; then
      local has_path=0 arg skip_next=0
      for arg in "$@"; do
        if (( skip_next )); then skip_next=0; continue; fi
        case "$arg" in
          --|--stdin) has_path=1; break ;;
          -L|--level|-s|--sort|-t|--time|-I|--ignore-glob|-w|--width) skip_next=1 ;;
          -*) ;;
          *) has_path=1; break ;;
        esac
      done
      if (( ! has_path )); then
        command eza "$@" .
        return
      fi
    fi
    command eza "$@"
  }
fi

# Route package-manager calls through Socket Firewall from non-interactive zsh
# shells and child processes. .zshrc re-prepends this after mise activation.
if [[ -d "$HOME/.config/sfw/bin" ]]; then
  path=("$HOME/.config/sfw/bin" ${path:#"$HOME/.config/sfw/bin"})
  export PATH
fi

# Agent tool shells must never raise a 1Password prompt. Claude, Codex and Pi
# also set these natively (merge/, home/.pi); this covers Amp and Antigravity.
# Interactive shells are left alone, so your own commits stay signed.
if [[ ! -o interactive && -n "${CLAUDECODE:-}${CODEX_THREAD_ID:-}${AMP_CURRENT_THREAD_ID:-}${ANTIGRAVITY_AGENT:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ]]; then
  export GIT_CONFIG_COUNT=1
  export GIT_CONFIG_KEY_0=commit.gpgsign
  export GIT_CONFIG_VALUE_0=false
  export OP_BIOMETRIC_UNLOCK_ENABLED=false
fi

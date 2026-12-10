export ZDR_CMD=1

# Vite+ bin (https://viteplus.dev)
if [[ -f "$HOME/.vite-plus/env" ]]; then
  . "$HOME/.vite-plus/env"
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

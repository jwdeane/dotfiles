export EDITOR=nvim
export HOMEBREW_NO_AUTO_UPDATE=1

# ensure no (f)path duplicates
typeset -gU path fpath

path=(
  $HOME/{,s}bin(N)
  $HOME/.local/{,s}bin(N)
  $HOME/scripts(N)
  /opt/{homebrew,local}/{,s}bin(N)
  /usr/local/{,s}bin(N)
  $path
)

fpath=(
  ${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/share/zsh/site-functions}
  ~/.config/zsh/completions
  ~/.config/zsh/functions
  $fpath
)

autoload -Uz compinit && compinit

# autoload custom functions
if [[ -d "$HOME/.config/zsh/functions" ]]; then
  for fn in "$HOME/.config/zsh/functions"/*(N:t); do
    autoload -Uz "$fn"
  done
fi

#--aliases
if [[ -f "$HOME/.config/zsh/aliases" ]]; then
  source "$HOME/.config/zsh/aliases"
fi

#--cf-vault
if [[ -f "$HOME/.config/cf-vault/cf-vault.sh" ]]; then
  source "$HOME/.config/cf-vault/cf-vault.sh"
fi

#--go
export GOPATH="$HOME/go"

#--history
HISTFILE="$HOME/.zsh_history"
HISTSIZE=50000
SAVEHIST=50000
setopt extended_history       # record timestamps in HISTFILE
setopt hist_expire_dups_first # delete duplicates first
setopt hist_ignore_dups       # ignore duplicated commands
setopt hist_ignore_space      # ignore commands that start with space
setopt hist_verify            # show command before running
setopt share_history          # share history between sessions

#--fzf
if [[ -f "$HOME/.config/fzf/fzf.sh" ]]; then
  source "$HOME/.config/fzf/fzf.sh"
fi

#--1password
local op_sock="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
if [[ -S "$op_sock" ]]; then
  export SSH_AUTH_SOCK="$op_sock"
fi
# FIXME:
#   commented out `op completion` as with this in place, the terminal prompts to allow disk access EVERY TIME it's opened
#   …and it's annoying. This looks to be due to macos security "protecting" the ~/Library/Group Containers folder.
#   Full Disk Access is NOT the right way to solve this (System Preferences > Security & Privacy > Privacy).
#   Switching to SSH_AUTH_SOCK, instead of ~/.1password/agent.sock also doesn't help.
# eval "$(op completion zsh)"
# compdef _op op

#--antidote
if [[ -n "${HOMEBREW_PREFIX:-}" && -f "$HOMEBREW_PREFIX/opt/antidote/share/antidote/antidote.zsh" ]]; then
  source "$HOMEBREW_PREFIX/opt/antidote/share/antidote/antidote.zsh"
  antidote load
fi

#--fnox
if command -v fnox >/dev/null 2>&1; then
  eval "$(fnox activate zsh)"
fi

#--rust/cargo
if [[ -f "$HOME/.cargo/env" ]]; then
  source "$HOME/.cargo/env"
fi

#--try
# Resolve the executable directly so re-sourcing does not invoke the try() function.
if try_bin="$(whence -p try 2>/dev/null)" && [[ -n "$try_bin" ]]; then
  eval "$("$try_bin" init "$HOME/dev/tries")"
fi

#--zoxide
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
fi

#--END
if command -v starship >/dev/null 2>&1; then
  eval "$(starship init zsh)"
fi

# opencode
if [[ -d "$HOME/.opencode/bin" ]]; then
  path=("$HOME/.opencode/bin" $path)
fi

# Vite+ bin (https://viteplus.dev)
if [[ -f "$HOME/.vite-plus/env" ]]; then
  . "$HOME/.vite-plus/env"
fi

# Activate mise after Vite+ so mise-managed runtimes take precedence.
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
  # autoload .env
  export MISE_ENV_FILE=.env
fi

#--uv
if command -v uv >/dev/null 2>&1; then
  _uv_cache_dir="$HOME/.cache/zsh"
  _uv_bin="$(whence -p uv)"
  _uv_comp="$_uv_cache_dir/_uv.zsh"
  if [[ ! -s "$_uv_comp" || "$_uv_bin" -nt "$_uv_comp" ]]; then
    command mkdir -p "$_uv_cache_dir"
    SFW_BYPASS=1 command uv generate-shell-completion zsh >"$_uv_comp"
  fi
  source "$_uv_comp"
  if command -v uvx >/dev/null 2>&1; then
    _uvx_bin="$(whence -p uvx)"
    _uvx_comp="$_uv_cache_dir/_uvx.zsh"
    if [[ ! -s "$_uvx_comp" || "$_uvx_bin" -nt "$_uvx_comp" ]]; then
      command mkdir -p "$_uv_cache_dir"
      SFW_BYPASS=1 command uvx --generate-shell-completion zsh >"$_uvx_comp"
    fi
    source "$_uvx_comp"
    unset _uvx_bin _uvx_comp
  fi
  unset _uv_cache_dir _uv_bin _uv_comp
fi

# Reset leaked terminal input modes at every prompt.
# A TUI killed abruptly (dropped ssh, kill -9, tmux crash) never sends its
# disable sequences, leaving mouse/focus reporting on. The terminal then feeds
# SGR reports to the shell, which runs them as commands. Clearing here means a
# dead session self-heals on the next prompt.
autoload -Uz add-zsh-hook
_reset_input_modes() {
  # 1000/1002/1003 mouse tracking, 1005/1006/1015 report encodings, 1004 focus.
  # Deliberately not 2004 (bracketed paste) — ZLE owns that.
  printf '\033[?1000l\033[?1002l\033[?1003l\033[?1004l\033[?1005l\033[?1006l\033[?1015l'
}
add-zsh-hook precmd _reset_input_modes

# Route package-manager calls through Socket Firewall for this shell and every
# child process. Must follow mise activation, which prepends tool paths.
if [[ -d "$HOME/.config/sfw/bin" ]]; then
  path=("$HOME/.config/sfw/bin" ${path:#"$HOME/.config/sfw/bin"})
  export PATH
fi

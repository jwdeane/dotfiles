# .zshenv covers command shells. .zprofile restores precedence after path_helper.
if [[ -z "${HOMEBREW_PREFIX:-}" && -d /opt/homebrew ]]; then
	export HOMEBREW_PREFIX=/opt/homebrew
fi
typeset -gU PATH path
path=(
	"$HOME/.local/bin"
	"${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"
	/opt/homebrew/bin
	/opt/homebrew/sbin
	/usr/local/bin
	"${path[@]}"
)

# dotfiles

Personal macOS dotfiles and machine bootstrap managed with [`mise`](https://mise.jdx.dev/dotfiles.html).

## Layout

```text
~/.dotfiles/
├── home/        # Symlinked into ~ via [dotfile_groups.home]
├── packages/    # Symlinked into ~/.config/mise/conf.d via [dotfile_groups.packages]
│   ├── 10-brew.toml
│   ├── 20-casks.toml
│   └── 30-tools.toml
├── hosts/       # Per-host overlays (MISE_ENV=mair | mighty)
├── merge/       # Partial JSON/JSONC merges (e.g. ~/.claude/settings.json, ~/.config/zed/settings.json)
├── templates/   # Tera templates rendered from [bootstrap.secrets] (e.g. ~/.config/git/config)
├── scripts/     # Manual setup helpers (bat-rebuild.sh, dock.sh, mighty-voxl.sh, mighty-agent-user.sh)
├── hk.pkl       # Pre-commit / pre-push git hooks (shfmt, shellcheck, gitleaks)
└── install.sh   # Fresh Apple Silicon Mac bootstrap
```

## Fresh Mac Install

```bash
curl -fsSL https://raw.githubusercontent.com/jwdeane/dotfiles/HEAD/install.sh | bash
```

## Day-to-day

```bash
mise run dot:status    # git status + mise dot status
mise run dot:diff      # preview pending dotfile changes
mise run dot:apply     # deploy symlinks, templates, merges, and prune stale entries
mise run dot:packages  # apply Homebrew formulae/casks + mise tools
mise run dot:skills    # restore public agent skills from ~/skills-lock.json
mise run dot:audit     # run gitleaks + shell lint/format checks via hk
mise run dot:hooks     # install hk pre-commit and pre-push git hooks
mise run dot:doctor    # check loaded config fragments and mise doctor
```

Aliases: `dcd` (`cd ~/.dotfiles`), `ds`, `da`, `dd`.

## Notes

- Live files under `~/` and `~/.config/mise/conf.d/` are symlinks into `~/.dotfiles`, so editing either side edits the repo directly.
- **Templates & secrets:** `~/.config/git/config` is rendered from `templates/git-config.tera` using `[bootstrap.secrets]` (`GIT_USER_NAME`, `GIT_USER_EMAIL`, `GIT_SIGNING_KEY`) via `fnox` or `mise dot apply --prompt-secrets`.
- **Private overlay:** Private skills, per-host `fnox` age configs, private repos, and homelab SSH hosts (`~/.ssh/config.d/10-homelab`) live in a separate private repo (`~/.dotfiles-private`) symlinked into `~/.config/mise/conf.d/90-private.toml` and `91-private-host.toml`, so `mise dot apply` deploys both public and private dotfiles without exposing private files or names here.
- **Runtime-mutated configs:** `~/.claude/settings.json` and `~/.config/zed/settings.json` use `merge = true` from `merge/` so local runtime state (hooks, model prefs, Zed `ssh_connections`) never enters git.
- **Guardrails:** `hk` (`hk.pkl`) runs `shfmt`, `shellcheck`, and stock `gitleaks` on pre-commit, pre-push, and CI.
- **Unified packages:** `packages/` is shared across both Macs (no host sharding). GUI apps & fonts live in `packages/20-casks.toml` (auto-updating apps update in-app and are skipped by Homebrew on upgrade); third-party cask taps (`anomalyco/tap/hex`, `nkzw-tech/tap/codiff`) are installed by `mise run dot:packages`; fast-moving self-updating CLIs (`claude`, `codex`, `agy`, `amp`, `mise`) use native standalone installers.
- `~/.agents/skills/` is a real directory: custom skills live in `home/.agents/skills/<name>/` and are dir-symlinked via `[dotfiles]` into `~/.agents/skills/<name>` and `~/.claude/skills/<name>` (Codex requires dir symlinks; Claude doesn't read `~/.agents/skills`), Antigravity reads `~/.agents/skills` globally via [skills.json](home/.gemini/config/skills.json), public skills are tracked in [skills-lock.json](home/skills-lock.json) (`skills add -g ...` / `mise run dot:skills`), and tool-generated stubs (e.g. `rex`) stay local and untracked.
- Never commit secrets (`**/age*.txt`, `cf-token/`, `*.local.toml`, agent auth/state files).
- Host overlays are selected automatically in `home/.zshenv` via `MISE_ENV` (`mair` / `mighty`).

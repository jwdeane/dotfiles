# dotfiles

Personal Apple Silicon macOS dotfiles and machine bootstrap managed with [`mise`](https://mise.jdx.dev/dotfiles.html).

## Fresh Mac Install

```bash
curl -fsSL https://raw.githubusercontent.com/jwdeane/dotfiles/HEAD/install.sh | bash
```

Installs Homebrew and `mise`, clones this repo to `~/.dotfiles`, and runs `mise bootstrap`.

> **Spotlight:** On each Mac, exclude code and agent workspace directories (`~/dev`, `~/repos`, `~/go`, `~/Documents/Codex`, and any other workspace/worktree dirs) in **System Settings → Spotlight → Search Privacy**. macOS ignores `.metadata_never_index` in subdirectories and restricts `VolumeConfiguration.plist` behind Full Disk Access, so the GUI is the cleanest way to configure exclusions.

## Layout

```text
~/.dotfiles/
├── home/        # Symlinked into ~
├── packages/    # Symlinked into ~/.config/mise/conf.d/ (brew, casks, mise tools)
├── merge/       # Partial JSON/JSONC/TOML merges (~/.claude/settings.json, ~/.codex/config.toml, ~/.config/amp/settings.json, ~/.gemini/config/mcp_config.json)
├── scripts/     # Setup and automation helpers
├── hk.pkl       # Local git hooks (shfmt, shellcheck, gitleaks)
└── install.sh   # Fresh Mac bootstrap
```

## Day-to-day

```bash
mise run dot:status    # git status + mise dot status
mise run dot:diff      # preview pending dotfile changes
mise run dot:apply     # pull, deploy symlinks, templates, merges, and prune stale entries
mise run dot:packages  # install Homebrew formulae, casks, tap casks, and mise tools
mise run dot:skills    # restore public agent skills from ~/skills-lock.json
mise run dot:opencode  # wire the OpenCode Console CLI (npx default) into Pi (interactive sign-in)
mise run dot:pi-roam   # install or upgrade Pi Roam's server and ensure it is running
mise run dot:rex       # apply Rex app prefs (skip onboarding, Remote Control, theme, font, density)
mise run dot:bat       # rebuild bat's syntax/theme cache after a bat upgrade
mise run dot:ca        # sync Cloudflare Zero Trust CA, combined CA bundle, Firefox roots, and BuildKit proxy builder
mise run dot:audit     # run gitleaks, shfmt, and shellcheck via hk
mise run dot:hooks     # install hk pre-commit and pre-push hooks
mise run dot:doctor    # check loaded mise configs and mise doctor
```

Shell aliases: `dcd` (`cd ~/.dotfiles`), `ds`, `da`, `dd`.

## How It Works

- **Live symlinks & merges:** Files under `home/` and `packages/` are symlinked directly, so edits on either side update the repo. Runtime-mutated configs (`~/.claude/settings.json`, `~/.codex/config.toml`, `~/.config/amp/settings.json`, `~/.gemini/config/mcp_config.json`) use `merge = true` from `merge/` so local app state stays out of git.
- **Shared packages:** One shared package list in `packages/` applies identically across Macs. Fast-moving standalone CLIs (`claude`, `codex`, `agy`, `amp`, `opencode`, `plannotator`, `pi-roam`, `mise`) use native installers.
- **Pi Roam:** Bootstrap installs the server via its native installer when missing; `mise run dot:pi-roam` upgrades and starts it (the installer leaves Radius enrollment alone).
- **Plannotator:** Bootstrap installs the CLI and shared skills; Pi/OpenCode use their extensions/plugins, Codex/Amp/Antigravity use merged hooks/MCP config, and `scripts/plannotator.sh` installs Amp's plugin.
- **Supply-chain firewall:** [Socket Firewall Free](https://socket.dev/features/firewall) (`npm:sfw`) wraps `npm`, `pnpm`, `yarn`, `pip`, `uv`, and `cargo` via PATH wrappers in `~/.config/sfw/bin`.
- **Private overlay:** `~/.dotfiles-private` (private skills, private `[user]` git config at `~/.config/git/local`, homelab SSH hosts, private tasks) is loaded via `~/.config/mise/conf.d/90-private*.toml` so `mise dot apply` deploys both repos together.
- **Agent skills:** Custom skills live in `home/.agents/skills/` and are symlinked into `~/.agents/skills/` and `~/.claude/skills/`; public skills are tracked in [skills-lock.json](home/skills-lock.json) (`mise run dot:skills`).
- **Checks:** `hk` runs `shfmt`, `shellcheck`, and `gitleaks` on commit and `gitleaks` on push; GitHub Actions runs the same checks on push and PRs.

On macOS, the `com.dotfiles.cloudflare-ca` login agent publishes
`NODE_EXTRA_CA_CERTS` for new jobs in the GUI user's launchd session.
After the first dotfiles apply, load the agent with
`launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.dotfiles.cloudflare-ca.plist"`
or sign in again. Jobs that can start concurrently with the login agent can
prefix their command with `/bin/sh "$HOME/.dotfiles/scripts/launchd-ca.sh"`
to load the same cached CA before Node starts. Run `mise run dot:ca` to refresh
the cache and publish its path in the current session.

`dot:ca` also provisions a `cloudflare-ca` Docker buildx builder using BuildKit
proxy networking (`--proxy-network`). Shells export `BUILDX_BUILDER=cloudflare-ca`
when that builder exists, so `docker build` and `docker compose build` trust
Gateway's TLS inspection CA in `RUN` stages that use the Linux system trust store
(apk, Go, curl, wget, and similar) without per-project Dockerfile changes.
It is a docker-container builder (BuildKit v0.35.2) with default load enabled.
To undo, remove the builder (`docker buildx rm cloudflare-ca`), switch back with
`docker buildx use orbstack`, and unset `BUILDX_BUILDER` in existing shells.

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
mise run dot:pi-roam   # upgrade Pi Roam (server on mighty, desktop app on mair)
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
- **Pi Roam:** Mighty’s bootstrap installs and starts the CLI server. On mighty, run `mise run mighty:pi-roam-boot` once as your regular user (requires sudo) to start the native supervisor at boot, before login. Check `pi-roam status` after reboot. Mair’s bootstrap installs the signed **Pi Roam** desktop app into `/Applications/Pi Roam.app` (falling back to `~/Applications` if `/Applications` is not writable); it bundles its own runtime and runs its own Pi on port 8799. Enable **Open at Login** in the app’s menu if you want it to start at login. Never create a localhost:8799 Rex forward on mair: it collides with mair’s own Pi and hits mighty’s Pi without a token (`Signed out`). Roam’s provider sign-ins are separate from Pi CLI’s.
- **Plannotator:** Bootstrap installs the CLI and shared skills; Pi/OpenCode use their extensions/plugins, Codex/Amp/Antigravity use merged hooks/MCP config, and `scripts/plannotator.sh` installs Amp's plugin.
- **Supply-chain firewall:** [Socket Firewall Free](https://socket.dev/features/firewall) (`npm:sfw`) wraps `npm`, `pnpm`, `yarn`, `pip`, `uv`, and `cargo` via PATH wrappers in `~/.config/sfw/bin`.
- **Private overlay:** `~/.dotfiles-private` (private skills, private `[user]` git config at `~/.config/git/local`, homelab SSH hosts, private tasks) is loaded via `~/.config/mise/conf.d/90-private*.toml` so `mise dot apply` deploys both repos together.
- **Agent skills:** Custom skills live in `home/.agents/skills/` and are symlinked into `~/.agents/skills/` and `~/.claude/skills/`; public skills are tracked in [skills-lock.json](home/skills-lock.json) (`mise run dot:skills`).
- **Checks:** `hk` runs `shfmt`, `shellcheck`, and `gitleaks` on commit and `gitleaks` on push; GitHub Actions runs the same checks on push and PRs.

### Pi Roam over Tailscale

Keep Pi Roam on loopback. Use tailnet-only Serve, never Funnel. Leave Radius remote access off. Create `svc:pi` (TCP 443) in Tailscale Services, then on mighty:

```bash
tailscale serve --service=svc:pi --https=443 http://127.0.0.1:8799
tailscale serve status
```

Approve mighty under the service’s Hosts. Add the full DNS name from Serve to Roam’s **Public address** settings. Bookmark the HTTPS origin, never a sign-in link. For initial access use `pi-roam` on mighty and open its one-time owner link privately on loopback. Mair runs its own desktop app and Pi (loopback-only by default); to publish it on the tailnet too, use a separate Tailscale Service name, never Funnel and never a Rex forward to mighty.

### macOS environment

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

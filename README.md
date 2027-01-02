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
mise run dot:design-skills  # install Apollo design, report, and mockup skills globally
mise run dot:opencode  # wire the OpenCode Console CLI (npx default) into Pi (interactive sign-in)
mise run dot:pi-roam   # upgrade Pi Roam (mighty only)
mise run mighty:orbstack  # cap OrbStack VM memory on mighty to 6 GiB
mise run mighty:watchdog  # register 5-minute orphan/runaway watchdog on mighty
mise run mighty:login-items  # ensure ChatGPT, Gemini, Antigravity, and Claude start at login on mighty
mise run mighty:ai-apps-bounce  # register every-other-day 04:00 AI app bounce LaunchAgent on mighty
mise run mighty:bounce-ai-apps  # gracefully bounce ChatGPT, Gemini, Antigravity, and Claude now
mise run dot:rex       # apply Rex app prefs (skip onboarding, Remote Control, theme, font, density)
mise run dot:bat       # rebuild bat's syntax/theme cache after a bat upgrade
mise run dot:ca        # sync Cloudflare Zero Trust CA, combined CA bundle, Firefox roots, and BuildKit proxy builder
mise run dot:health    # show live disk, swap, orphan, and runaway service health summary
mise run dot:reap      # reap orphaned headless browsers and stale dev servers (supports --dry-run)
mise run dot:clean     # prune unused mise tool versions, package caches, brew downloads, and unused Docker state
mise run dot:audit     # run gitleaks, shfmt, and shellcheck via hk
mise run dot:hooks     # install hk pre-commit and pre-push hooks
mise run dot:doctor    # check loaded mise configs and mise doctor
```

Shell aliases: `dcd` (`cd ~/.dotfiles`), `ds`, `da`, `dd`.

## How It Works

- **Live symlinks & merges:** Files under `home/` and `packages/` are symlinked directly, so edits on either side update the repo. Runtime-mutated configs (`~/.claude/settings.json`, `~/.codex/config.toml`, `~/.config/amp/settings.json`, `~/.gemini/config/mcp_config.json`) use `merge = true` from `merge/` so local app state stays out of git.
- **Shared core packages & host splits:** Core dev packages in `packages/` apply across all Macs. Desktop/GUI-only casks and extra fonts live in `home/.config/mise/config.mair.toml` so `mighty` stays lean for rapid development (alongside Tailscale: app on `mair`, `tailscaled` daemon on `mighty`). Fast-moving standalone CLIs (`claude`, `codex`, `agy`, `amp`, `opencode`, `plannotator`, `pi-roam`, `mise`) use native installers.
- **Pi Roam:** Mighty’s bootstrap installs and starts the CLI server. On mighty, run `mise run mighty:pi-roam-boot` once as your regular user (requires sudo) to start the native supervisor at boot, before login. Check `pi-roam status` after reboot. Mair uses the web client only; bootstrap installs no Pi server or desktop app. Roam’s provider sign-ins are separate from Pi CLI’s.
- **Plannotator:** Bootstrap installs the CLI and shared skills; Pi/OpenCode use their extensions/plugins, Codex/Amp/Antigravity use merged hooks/MCP config, and `scripts/plannotator.sh` installs Amp's plugin.
- **Supply-chain firewall:** [Socket Firewall Free](https://socket.dev/features/firewall) (`npm:sfw`) wraps `npm`, `pnpm`, `yarn`, `pip`, `uv`, and `cargo` via PATH wrappers in `~/.config/sfw/bin`.
- **Private overlay:** `~/.dotfiles-private` (private skills, private `[user]` git config at `~/.config/git/local`, homelab SSH hosts, private tasks) is loaded via `~/.config/mise/conf.d/90-private*.toml` so `mise dot apply` deploys both repos together.
- **Agent skills:** Custom skills live in `home/.agents/skills/` and are symlinked into `~/.agents/skills/` and `~/.claude/skills/`; public skills are tracked in [skills-lock.json](home/skills-lock.json) (`mise run dot:skills`). Apollo’s `design`, `report`, and `mockup` skills are installed globally for every agent via `@nkzw/design` (`mise run dot:design-skills`).
- **Checks:** `hk` runs `shfmt`, `shellcheck`, and `gitleaks` on commit and `gitleaks` on push; GitHub Actions runs the same checks on push and PRs.

### Pi Roam over Tailscale

Keep Pi Roam on loopback (`127.0.0.1:8799`). Use tailnet-only node-level Serve dedicated to port `443`—never Funnel, and not a Tailscale Service (`svc:*`), which requires a tagged host rather than a member-owned Mac. Keep `:443` exclusive to Pi Roam (put ad-hoc previews on high ports like `:4321` or `:4747`) so nothing shares Pi Roam’s origin-scoped sign-in token; Tailscale SSH listens on `:22` and has no conflict. Leave Radius remote access off.

`mise run mighty:pi-roam` declaratively converges `~/.config/pi/server/default/pi.json` (`host: "127.0.0.1"`, `port: 8799`, `plugins.off: ["pi.radius"]`) and the Serve route:

```bash
tailscale serve --bg --https=443 http://127.0.0.1:8799
tailscale serve status
```

Add the bare DNS hostname from `tailscale serve status` to Roam’s **Public address** settings so invite links and host admission persist across restarts. Bookmark only that HTTPS origin (`https://<node>.<tailnet>.ts.net`). No Rex forward needed.

Verify `pi.radius` is off and config is clean:

```bash
pi-roam config check
pi-roam plugin list | grep -F pi.radius
```

#### Mair: install the Safari client

1. Connect to Tailscale. Open the node’s HTTPS origin (`https://<node>.<tailnet>.ts.net`) in Safari. **Signed out** means you reached Pi, not that Tailscale failed.
2. Choose **File → Add to Dock**, name it **Pi Roam**. Keep `~/Applications/Pi Roam.app`. Don’t install the native Mac app: the version tested starts a separate local Pi and uses Radius for remote Pis.
3. Sign in **inside the Dock app**. Pi uses a browser-specific token, not a cookie. A working Safari tab doesn’t sign in the web app.

#### First sign-in or recovery after “Signed out”

Get a fresh one-time link. Treat it like a password: never save it in bookmarks, shell history, chat or dotfiles.

- **Already signed in elsewhere:** In Pi, choose **Your settings → Sign-ins and security → Sign in another device**. Copy the node’s HTTPS link.
- **No signed-in browser:** Run `pi-roam` in a private terminal on **mighty**, not mair. The owner link expires in 10 minutes; generating another invalidates it. Replace only the loopback origin (scheme, host and port) with the node’s HTTPS origin. Preserve everything starting at `/_pi-roam/`, including any fragment. This grants owner access.

On **mair**, run this block first, then paste the link at the hidden prompt. Verify the hostname matches your node before pasting. Opening it in Safari instead consumes the link in the wrong browser.

```bash
(
	printf 'Paste the one-time HTTPS link, then press Return: '
	IFS= read -rs link
	printf '\n'
	case "$link" in
	https://*/_pi-roam/sign-in/link/* | https://*/_pi-roam/sign-in/owner/*) open -a "$HOME/Applications/Pi Roam.app" "$link" ;;
	*) echo 'Expected a Pi Roam sign-in link.' >&2 ;;
	esac
)
```

Confirm mighty’s existing sessions appear. Quit and reopen the Dock app to check persistence. If the link was used or expired, make a new one; don’t reinstall the server.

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

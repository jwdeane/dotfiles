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
├── hosts/       # Per-host file overlays (e.g. hosts/mighty/)
├── profiles/    # Account-specific mise configuration (e.g. Mighty agent)
├── merge/       # Partial JSON/JSONC merges (~/.claude/settings.json, ~/.config/zed/settings.json, ~/.pi/agent/settings.json)
├── scripts/     # Setup and automation helpers
├── hk.pkl       # Local git hooks (shfmt, shellcheck, gitleaks)
└── install.sh   # Fresh Mac bootstrap
```

## Day-to-day

```bash
mise run dot:status    # git status + mise dot status
mise run dot:diff      # preview pending dotfile changes
mise run dot:apply     # deploy symlinks, templates, merges, and prune stale entries
mise run dot:packages  # install Homebrew formulae, casks, tap casks, and mise tools
mise run dot:skills    # restore public agent skills from ~/skills-lock.json
mise run dot:opencode  # install the OpenCode Console CLI and wire it into Pi (interactive sign-in)
mise run dot:rex       # apply Rex app prefs (skip onboarding, Remote Control, theme, font, density)
mise run dot:audit     # run gitleaks, shfmt, and shellcheck via hk
mise run dot:hooks     # install hk pre-commit and pre-push hooks
mise run dot:doctor    # check loaded mise configs and mise doctor
```

Shell aliases: `dcd` (`cd ~/.dotfiles`), `ds`, `da`, `dd`.

## Mighty Remote Desktop (`voxl` + Rex)

`mighty` streams a desktop over Tailscale using [voxl](https://crates.io/crates/voxl-server) under a dedicated `agent` user (no Apple ID or Wallet) so macOS doesn't force screen lock and can auto-login after a reboot.

> **Note:** Auto-login requires FileVault to be off, so the disk is not encrypted at rest.

**Trust is one-way:** you can reach `agent`; `agent` can't reach you.

- `agent` is a standard user (no `sudo`), and your home on `mighty` is made `0700`.
- `mighty`'s tailnet node is the agent host (`tag:agent-host`, tailnet policy in gubbins, D35): from `mighty`, anyone can only Tailscale-SSH to the servers (`tag:deploy-target`) as root, the same as an Amp orb. Your other devices still reach `mighty`. The agent's Rex node (`tag:rex`) initiates nothing.
- A per-user pf rule (LaunchDaemon `dev.dotfiles.agent-lan`) refuses `agent`'s TCP to LAN addresses, so it can't go around the tailnet. Your own LAN SSH from `mighty` is unaffected; tailnet admin of other devices happens from mair.
- The one LAN exception is the fallback if Tailscale is down: SSH to the hosts in `MIGHTY_AGENT_LAN_SSH`, with the key in `MIGHTY_AGENT_SSH_KEY`. On the homelab servers that key only powers off.

### Initial setup (on `mighty`)

```bash
mise run mighty:tailscaled   # once, locally: migrate Tailscale app -> tailscaled system daemon
mise run mighty:voxl-setup   # install voxl-server and expose :6901 via Tailscale Serve
voxlctl stop                 # free :6901 if running under your own user
mise run mighty:agent-user   # create agent user, seed prefs, disable sleep/FileVault, set auto-login
```

- **`mighty:tailscaled`** must be run locally (the tailnet drops mid-migration). It switches to the system daemon so `mighty` stays on the tailnet regardless of who is logged in, preserving routes and Serve proxy paths, and advertises `tag:agent-host`. Delete the old `mighty` node in the Tailscale admin console when prompted so the hostname stays the same.
- **FileVault:** if FileVault was on, wait for decryption (`fdesetup status`) and re-run `mise run mighty:agent-user`.
- **Secrets:** your admin password is always prompted, never stored. The rest (`agent` password, LAN SSH key, a 1Password service-account token for `agent`) come from env vars; the password is otherwise prompted. In the private overlay, `mighty:agent-user:fnox` reads them from 1Password with `fnox` and a read-only service-account token, so no 1Password app or Touch ID is involved.
- **No Touch ID:** the setup turns off Touch ID for `sudo` on `mighty`, whose console is the `agent` desktop, where a prompt would wait for a finger that never comes.

### Remote setup (from another Mac)

Once `tailscaled` and `voxl-setup` are done, you can run or re-run the `agent` setup over SSH from another Mac with `mise run mighty:agent-user:remote` (private overlay; wraps [mighty-agent-user-remote.sh](scripts/mighty-agent-user-remote.sh)). It verifies both checkouts match, mints a 15-minute single-use `tag:rex` auth key locally via [ts-authkey](home/.local/bin/ts-authkey) (so `mighty` never stores a Tailscale credential), runs `mighty:agent-user:fnox` on `mighty`, and points your `mighty-agent` Rex host at the enrolled node (`mighty-agent-rex`).

### One-time setup after first reboot

Connect via `vnc://mighty` as `agent`:

1. Skip Apple Account sign-in (**Other Sign-In Options → Skip**) and decline FileVault.
2. In **System Settings → Privacy & Security**, add `/usr/local/bin/voxl` (**+**, then `Cmd-Shift-G`) to **Device Control and Data Access** and **Screen & System Audio Recording** (authenticate with your admin account).
3. Run `voxl-enable` in Terminal to persistently enable and start the voxl LaunchAgent.
4. *(Optional)* Run `/usr/local/libexec/dotfiles/mighty-agent-prefs.sh` to apply the plain black wallpaper (skipped during non-interactive seeding) and check if **Reduce motion** / **Reduce transparency** need toggling in **System Settings → Accessibility**.

Rex runs its own per-user Tailscale node; `mighty:agent-user` installs a login LaunchAgent (`rex-tailscale-on`) to bring it up each session. See [mighty-agent-user.sh](scripts/mighty-agent-user.sh) for environment variables and overrides.

### Agent development environment

In the `agent` account on Mighty, clone the public dotfiles repo and run the user bootstrap:

```bash
git clone https://github.com/jwdeane/dotfiles.git ~/.dotfiles
~/.dotfiles/scripts/mighty-agent-bootstrap.sh
```

The bootstrap applies [the agent profile](profiles/agent/config.toml), installs the shared mise tools into the agent home, restores public skills, and installs the standalone Codex, Claude Code, Antigravity, Amp, OpenCode, and Pi CLIs. It also installs the Plannotator extension for Pi. Rerun the script from the updated checkout to apply changes. The Homebrew-owning account manages the shared binaries in `/opt/homebrew`.

The agent uses the shared ChatGPT app in `/Applications` when available. Otherwise the bootstrap installs ChatGPT into `~/Applications` from the same cask, without sudo.

Set the agent's Git name, email, and optional signing settings in `~/.config/git/local`. Sign in to each harness and GitHub as the agent. For jobs that need 1Password, provision the agent service-account token with `mighty:agent-user` and load it only for those jobs.

Open a new Rex terminal after bootstrap so its child processes inherit the tool PATH. From a project, use `mise install` for its declared tools and `mise exec -- <command>` when a job needs the project's environment variables.

## How It Works

- **Live symlinks & merges:** Files under `home/` and `packages/` are symlinked directly, so edits on either side update the repo. Runtime-mutated configs (`~/.claude/settings.json`, `~/.config/zed/settings.json`) use `merge = true` from `merge/` so local app state stays out of git.
- **Host overlays & packages:** `home/.zshenv` auto-sets `MISE_ENV` (`mair` or `mighty`). Packages in `packages/` are shared across both Macs, with Tailscale as the sole host exception (GUI app in `config.mair.toml`, `tailscaled` formula in `config.mighty.toml`). Self-updating CLIs (`claude`, `codex`, `agy`, `amp`, `opencode`, `mise`) use their native installers.
- **Private overlay:** `~/.dotfiles-private` (private skills, private `[user]` git config at `~/.config/git/local`, homelab SSH hosts, host-specific `91-host.toml` overlays and private tasks) is loaded via `~/.config/mise/conf.d/90-private*.toml` so `mise dot apply` deploys both repos together.
- **Agent skills:** Custom skills live in `home/.agents/skills/` and are symlinked into `~/.agents/skills/` and `~/.claude/skills/`; public skills are tracked in [skills-lock.json](home/skills-lock.json) (`mise run dot:skills`).
- **Checks:** `hk` runs `shfmt`, `shellcheck`, and `gitleaks` on commit and `gitleaks` on push; GitHub Actions runs the same checks on push and PRs.

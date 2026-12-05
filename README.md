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
├── scripts/     # Manual setup helpers (bat-rebuild.sh, dock.sh, mighty-voxl.sh, mighty-agent-user.sh, mighty-agent-prefs.sh, rex-defaults.sh)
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
mise run dot:rex       # apply Rex app prefs (skip onboarding, theme, font)
mise run dot:audit     # run gitleaks + shell lint/format checks via hk
mise run dot:hooks     # install hk pre-commit and pre-push git hooks
mise run dot:doctor    # check loaded config fragments and mise doctor
```

Aliases: `dcd` (`cd ~/.dotfiles`), `ds`, `da`, `dd`.

## Mighty remote desktop (voxl)

`mighty` streams a desktop over Tailscale using [voxl](https://crates.io/crates/voxl-server) under a dedicated `agent` user (no Apple ID or Wallet). This avoids macOS's forced screen lock (which makes voxl stream a black screen) and lets the Mac auto-login unattended after a reboot.

```bash
mise run mighty:tailscaled   # once, locally: Tailscale app -> tailscaled system daemon
mise run mighty:voxl-setup   # install voxl and expose :6901 via Tailscale Serve
voxlctl stop                 # free :6901 if running under your own user
mise run mighty:agent-user   # create agent user, disable sleep & FileVault, set auto-login
```

`mighty:tailscaled` is needed because the Tailscale standalone app only runs inside a logged-in user's session; the daemon keeps mighty on the tailnet whoever is logged in. It captures and restores accept-routes, advertised routes and all Serve paths; delete the old `mighty` machine in the admin console when prompted so the name is kept. Tailscale is the only host-specific package (`config.mair.toml` app, `config.mighty.toml` formula).

Passwords: your own admin (`jd`) password is always typed at the prompt, never stored. The `agent` password lives in fnox (age), generated if missing and mirrored to 1Password by `mise run mighty:agent-password` (a dependency of the fnox task); `mise run mighty:agent-user:fnox` (private overlay) injects it so the task also works over SSH, otherwise the script prompts for it too.

If FileVault was enabled, wait for decryption (`fdesetup status`) and re-run `mise run mighty:agent-user`. See [mighty-agent-user.sh](scripts/mighty-agent-user.sh) for password env vars and details.

**One-time setup after first reboot** (connect via `vnc://mighty` as `agent`):

1. Skip Apple Account sign-in (**Other Sign-In Options → Skip**) and decline FileVault.
2. In **System Settings → Privacy & Security**, add `/usr/local/bin/voxl` (**+**, then Cmd-Shift-G) to **Device Control and Data Access** and **Screen & System Audio Recording**.
3. Run `voxl-enable` in Terminal. The voxl LaunchAgent ships disabled so it can't spam permission prompts before step 2; this enables it (persistently) and starts it.

Desktop prefs (dark mode, Rex, Dock with Safari/Rex/System Settings, reduced motion/transparency, plain wallpaper, no widgets, hot corners, UI sounds, Siri or Tips) are seeded by `mighty:agent-user`; to re-apply from the agent's own login run `~<admin>/.dotfiles/scripts/mighty-agent-prefs.sh` (your home is readable by the `staff` group).

Rex over Tailscale: Rex has its own per-user Tailscale node (separate from `tailscaled`), so `mighty:agent-user` installs a login LaunchAgent (`rex-tailscale-on`) that opens Rex and runs `rex server tailscale on` each session as `agent`. The node enrolls once with a one-time auth key tagged `tag:rex` (`MIGHTY_REX_TS_TAG`); as a tagged node has no owner, Rex admits tailnet members and the tailnet policy restricts who reaches `tag:rex`. Node name defaults to `mighty-agent-rex` (`MIGHTY_REX_HOSTNAME`).

Remote setup from any Mac (e.g. mair): `mise run mighty:agent-user:remote` (private overlay) checks mighty's checkout matches yours (push first), mints a single-use, pre-approved `tag:rex` key locally with [`ts-authkey`](home/.local/bin/ts-authkey) from a Tailscale OAuth client in 1Password (scope `auth_keys` write, tag `tag:rex`; the tag, policy and client are managed in Terraform), hands it to mighty over SSH stdin, runs `mighty:agent-user:fnox` there, then points the `mighty-agent` Rex host at the new node (Rex hosts are named `<machine>-<user>`: `mighty-agent`, `mighty-jd`). Mighty never stores a Tailscale credential; the OAuth secret never expires, the minted key expires after 15 minutes or first use.

> **Note:** Auto-login requires FileVault to be off, so the disk is not encrypted at rest.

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

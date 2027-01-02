# AGENTS.md

Guidelines for coding assistants working in `~/.dotfiles`.

## Repository Summary

Personal macOS dotfiles repository at `~/.dotfiles`, managed with `mise` (`[dotfile_groups]`, `[dotfiles]`, `[bootstrap.*]`, `[tools]`, `[tasks]`).

- `home/` mirrors `~/` and is deployed via `mode = "symlink-each"`.
- `packages/` mirrors `~/.config/mise/conf.d/` (`10-brew.toml`, `20-casks.toml`, `30-tools.toml`) via `mode = "symlink-each"`.
- `merge/` holds partial structured config fragments applied with `merge = true` (e.g. `~/.claude/settings.json`, `~/.config/zed/settings.json`).
- Private skills, private `[user]` git identity (`~/.config/git/local`), homelab SSH hosts (`~/.ssh/config.d/10-homelab`), and other private overlays live in a separate private repo (`~/.dotfiles-private`) loaded via `~/.config/mise/conf.d/90-private.toml` and `91-private-host.toml`.
- `~/.agents/skills/` is a real directory: custom public skills live in `home/.agents/skills/<name>` and are dir-symlinked via `[dotfiles]` into `~/.agents/skills/<name>` and `~/.claude/skills/<name>` (Codex requires dir symlinks; Claude doesn't read `~/.agents/skills`), Antigravity reads `~/.agents/skills` globally via `home/.gemini/config/skills.json`, public skills are declared in `home/skills-lock.json` (`skills add -g ...` from any dir, restored via `mise run dot:skills`), private skills come from `~/.dotfiles-private`, and tool-generated stubs stay local/untracked.

## Validation Commands

```bash
mise config ls
mise config explain -f <file.toml>
mise dot apply --dry-run
mise dot status
hk check
shfmt -d install.sh scripts/*.sh
shellcheck install.sh scripts/*.sh
```

## Deployment

When asked to make a dotfiles change, validate it, commit and push to `origin/main`, then deploy — without waiting for a separate request, unless told to leave it uncommitted or not to push or deploy. Report the applied commit or failure for each machine.

- There is no `dot:deploy` task. On each machine, deploy from `~/.dotfiles` with `git pull --ff-only && mise dot apply --prune` (what `mise run dot:apply` runs); run `mise bootstrap` only when packages, tools, or services must change.
- This machine deploys directly. For other machines: find them with `rex hosts list --json`, confirm the target with `rex -S <host> whoami --json`, then run that command in a dedicated session (`rex -S <host> new dotfiles-deploy --json`), verify the commit and `mise dot status` output, and kill the session afterward. Hosts missing from `rex hosts list` are offline — skip them and say so.

## Rules

- **Never commit secrets, PII, or internal infrastructure**: `**/age*.txt`, `cf-token/`, SSH private keys, agent auth/tokens, personal merchant/financial data, Tailscale `*.ts.net` hostnames, RFC1918/CGNAT IPs, `op://` vault URIs, or hardcoded `/Users/<name>` paths must never enter this public repo. Put private skills/homelab/PII files in `~/.dotfiles-private`, or use `$HOME`, runtime lookup (e.g. `tailscale status --json`), or env vars.
- **Never `symlink-each` runtime-mutated files**: Configs that applications rewrite locally (`~/.claude/settings.json`, `~/.config/zed/settings.json`) must use `merge = true` in `merge/` rather than direct symlinks. Never store personal learned memory inside tracked `SKILL.md` files.
- **Formatting**: Format shell scripts with `shfmt -w`, lint with `shellcheck`, and format `justfile` edits with `just --fmt --unstable -f <path>`.
- **Packages**: Maintain shared core dev packages in `packages/` across all Macs, keeping `[bootstrap.packages]` entries sorted alphabetically inside `packages/10-brew.toml`, `packages/20-casks.toml`, and `home/.config/mise/config.mair.toml`. GUI apps/fonts go in `20-casks.toml` (core cross-Mac) or `config.mair.toml` (desktop/GUI-only casks and extra fonts, so `mighty` stays lean for rapid development). Third-party cask taps go in `dot:packages`, and fast-moving standalone CLIs (`claude`, `codex`, `agy`, `amp`, `opencode`, `plannotator`, `pi-roam`, `mise`) use native standalone installers. Tailscale is also split per host: `config.mair.toml` (`brew-cask:tailscale-app`) and `config.mighty.toml` (`brew:tailscale` daemon) because the app only runs inside a logged-in session. pkg-based casks (root-owned, LaunchDaemons) cannot be installed by an unattended bootstrap: `cloudflare-warp` is converged with `mise run dot:warp`.
- **No `mise dot track`**: This repo uses declarative deploy mode (`[dotfile_groups]` + `[dotfiles]`), not `mise dot track` / `history-watch`.
- **Cask state**: keep `brew list --cask --versions` exiting 0, because `mise bootstrap packages status` relies on it and otherwise reports installed casks as missing. Brew counts a cask only when `…/Caskroom/<token>/.metadata/<version>/<timestamp>/Casks/<token>.json` records the token: casks mise installed by itself omit it. Fix by reinstalling through brew (move the unmanaged `/Applications/<App>.app` aside first), or by writing that record for a working install.
- **MakeMKV**: Manual install only, when needed on mighty. Never automate installation or updates. Use the managed `iina` cask for playback.

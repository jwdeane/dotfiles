# AGENTS.md

Guidelines for coding assistants working in `~/.dotfiles`.

## Repository Summary

Personal macOS dotfiles repository at `~/.dotfiles`, managed with `mise` (`[dotfile_groups]`, `[dotfiles]`, `[bootstrap.*]`, `[tools]`, `[tasks]`).

- `home/` mirrors `~/` and is deployed via `mode = "symlink-each"`.
- `packages/` mirrors `~/.config/mise/conf.d/` (`10-brew.toml`, `20-casks.toml`, `30-tools.toml`) via `mode = "symlink-each"`.
- `hosts/<host>/` holds host-specific public overlays selected by `MISE_ENV` (e.g. `mighty`).
- `merge/` holds partial structured config fragments applied with `merge = true` (e.g. `~/.claude/settings.json`, `~/.config/zed/settings.json`).
- `templates/` holds Tera templates rendered via `mode = "template"` and `[bootstrap.secrets]` (e.g. `~/.config/git/config`).
- Private skills, homelab SSH hosts (`~/.ssh/config.d/10-homelab`), per-host `fnox` age key configs, and other private overlays live in a separate private repo (`~/.dotfiles-private`) loaded via `~/.config/mise/conf.d/90-private.toml` and `91-private-host.toml`.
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

## Rules

- **Never commit secrets, PII, or internal infrastructure**: `**/age*.txt`, `cf-token/`, SSH private keys, agent auth/tokens, personal merchant/financial data, Tailscale `*.ts.net` hostnames, RFC1918/CGNAT IPs, `op://` vault URIs, or hardcoded `/Users/<name>` paths must never enter this public repo. Put private skills/homelab files in `~/.dotfiles-private`, or use `$HOME`, runtime lookup (e.g. `tailscale status --json`), env vars, or `templates/*.tera` with `[bootstrap.secrets]`.
- **Never `symlink-each` runtime-mutated files**: Configs that applications rewrite locally (`~/.claude/settings.json`, `~/.config/zed/settings.json`) must use `merge = true` in `merge/` rather than direct symlinks. Never store personal learned memory inside tracked `SKILL.md` files.
- **Formatting**: Format shell scripts with `shfmt -w`, lint with `shellcheck`, and format `justfile` edits with `just --fmt --unstable -f <path>`.
- **Packages**: Maintain one shared package list in `packages/` across both Macs (no host sharding), keeping `[bootstrap.packages]` entries sorted alphabetically inside `packages/10-brew.toml` and `packages/20-casks.toml`. GUI apps/fonts go in `20-casks.toml`, third-party cask taps go in `dot:packages`, and fast-moving self-updating CLIs (`claude`, `codex`, `agy`, `amp`, `mise`) use native standalone installers. Sole host exception: Tailscale (`brew-cask:tailscale-app` in `home/.config/mise/config.mair.toml`, `brew:tailscale` daemon in `config.mighty.toml`) because mighty must stay on the tailnet before login.
- **No `mise dot track`**: This repo uses declarative deploy mode (`[dotfile_groups]` + `[dotfiles]`), not `mise dot track` / `history-watch`.

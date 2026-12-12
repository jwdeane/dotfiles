## Communication

- When reporting information, be extremely concise; sacrifice grammar for concision.
- Never put `#` comments inside copy-and-pasteable shell command blocks; put explanations in prose outside the block (interactive `zsh` rejects `#` comments).
- Keep copy-and-pasteable commands and code mindful of line breaks so copying and pasting always succeeds (no accidental hard-wrapping or broken multi-line continuations).

## Verification

- Verify claims, assumptions, and peer critiques against primary sources (code, docs, read-only probes) before adopting or repeating them. Never accept another agent's assertion unverified.
- Close cheap, checkable open questions with read-only inspection rather than leaving them as "untested" or "unknown".
- For checks that mutate live state (e.g. toggling a service flag on a host), ask before running unless explicitly authorized; when running a live probe, revert state cleanly afterward and report observed output.

## Git Worktrees

For an isolated checkout, use `git twig new` (installed as the `github:leostera/git-twig` mise tool) instead of `git worktree add`. It takes the same arguments as `git worktree add` and produces an ordinary linked worktree that shares unchanged files via copy-on-write, so extra checkouts cost megabytes, not gigabytes.

- Run `git twig skill` for the full upstream instructions before creating or cleaning up worktrees.
- `git twig list --porcelain -z` for machine-readable worktree discovery; never parse the human-readable output.
- Inspect existing worktrees (`git twig list`) before pruning or removing anything, and ask before `git twig remove`/`prune`; a sibling directory name alone does not prove another agent's worktree is disposable.
- Never reset, relocate, or `adopt` existing worktrees without explicit approval.

## Dotfiles Deployment

When asked to land or commit a change in `~/.dotfiles`, validate it, commit and push to `origin/main`, then deploy — without waiting for a separate request, unless told not to push or deploy. Report the applied commit or failure for each machine.

- There is no `dot:deploy` task. On each machine, deploy from `~/.dotfiles` with `git pull --ff-only && mise dot apply --prune` (what `mise run dot:apply` runs); run `mise bootstrap` only when packages, tools, or services must change.
- This machine deploys directly. For other machines: find them with `rex hosts list --json`, confirm the target with `rex -S <host> whoami --json`, then run that command in a dedicated session (`rex -S <host> new dotfiles-deploy --json`), verify the commit and `mise dot status` output, and kill the session afterward. Hosts missing from `rex hosts list` are offline — skip them and say so.

## File Transfers

Prefer rsync over mv/cp when resumability, verification, or safe recovery from interruption matters—especially across filesystems. Always show transfer progress.

## Remote Tailscale Nodes (Rex)

For work on another Tailscale node, distinguish Rex app clients from Rex servers: commands run on the selected Rex server, not necessarily the machine hosting a connected app. Discover hosts with `rex hosts list --json`; confirm the destination with `rex -S <host-or-endpoint> whoami --json`. Use the target's Rex server endpoint (often its Tailscale Serve HTTPS URL), not an assumed SSH alias. If remote session selection is ambiguous, create a dedicated session with `rex -S <target> new <task-label> --json`, then run commands in that session; capture output and verify results. For transfers, prefer rsync with progress when supported; otherwise use a suitable Rex-mediated transfer and verify with a checksum. Afterward, clean up every Rex session/window created for the task, without touching pre-existing sessions; verify the created session is gone.

## Python Development

- Python should always be run and managed via `uv`/`uvx`.

## Justfile Development

- Format every `justfile` edit afterward: `just --fmt --unstable -f <path>`.

## Shell Script Quality Gate

Whenever creating or modifying shell scripts (`.sh` files, `bash`/`sh` snippets, or executable shell entrypoints), always run formatting and lint checks before finishing:

1. Run `shfmt` to format:
   - `shfmt -w <files>` (or equivalent project-wide command)
2. Run `shellcheck` to lint:
   - `shellcheck <files>` (use appropriate shell flags if needed, e.g. `-s bash`)
3. Fix all actionable issues found by either tool.
4. If a warning is intentionally ignored, document why with a brief inline comment.

Do not consider shell-script tasks complete until these checks pass (or clearly report why they could not be run).

## Cloudflare Access Requests

For SDKs and automated clients making requests to Access-protected applications, always send:

`X-Requested-With: XMLHttpRequest`

This makes expired Access sessions return `401 Unauthorized` instead of a browser login `302` redirect. Handle `401` as an authentication signal; do not infer expiry from redirects, HTML responses, or content type.

Omit this header from manual curl examples that supply `CF-Access-Client-Id` and `CF-Access-Client-Secret`, and from `cloudflared access curl` commands. Local requests with mocked Access do not need it either.

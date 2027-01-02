## Communication

- When reporting information, be extremely concise; sacrifice grammar for concision.
- Never put `#` comments inside copy-and-pasteable shell command blocks; put explanations in prose outside the block (interactive `zsh` rejects `#` comments).
- Keep copy-and-pasteable commands and code mindful of line breaks so copying and pasting always succeeds (no accidental hard-wrapping or broken multi-line continuations).

## Agent Sessions

- Brief new agent sessions with full context and evidence; clarify ambiguous terms first.
- When sending input to another agent session via `rex send`, always follow with `rex send-key -b <block> enter`, then verify delivery with `rex capture -b <block>` (confirming the prompt submitted or shows `Queued`) before reporting the handoff complete. Never claim a message was delivered without observing it.
- Before designing follow-up work on a repo shared with another active agent session, inspect the peer branch HEAD (`git log`) and pane state (`rex capture`) so edits build on current commits rather than stale assumptions.
- Keep substantive handoff state in durable records (commits, PR comments, or docs) and use terminal pings as short pointers rather than the sole record.

## Verification

- Verify claims, assumptions, and peer critiques against primary sources (code, docs, read-only probes) before adopting or repeating them. Never accept another agent's assertion unverified.
- Close cheap, checkable open questions with read-only inspection rather than leaving them as "untested" or "unknown".
- For checks that mutate live state (e.g. toggling a service flag on a host), ask before running unless explicitly authorized; when running a live probe, revert state cleanly afterward and report observed output.

## CI integrity (all repositories)

- Failed CI is unacceptable. Every change must leave the authoritative CI checks for the exact proposed commit green before it is merged, deployed, or reported as complete. Treat a red, cancelled, timed-out, or unresolved required check as a blocker, not an acceptable outcome. Check the live job results and logs; a previous green commit or a local pass is not evidence for the current head.
- Own failures until resolved: investigate the cause, fix the underlying problem, verify locally, then re-run the affected authoritative checks on the exact head. If a genuine infrastructure or access blocker prevents resolution, report the precise failure and blocker; leave the change unmerged and undeployed.
- Never hide, suppress, skip, weaken, or repeatedly retry a failure just to obtain a green badge. Preserve required coverage and deadlines; distinguish expected, documented skips from genuinely missing or failed checks. A failed experimental/shadow job must be investigated and resolved or explicitly retired with its failure and rationale recorded; it cannot replace the authoritative gate.
- Prefer a small, fast local preflight and independent authoritative verification of the immutable commit. Remove redundant work only after proving equivalent coverage, trust, and exact-commit identity; never trade correctness for speed.

## Git Worktrees

Prefer `git twig new` over `git worktree add` for isolated checkouts. Twig creates ordinary linked worktrees using copy-on-write where supported and falls back to Git otherwise. If mise isn't active, use `mise x -- git twig …`.

- Read `git twig skill` and inspect `git twig list` before creation or cleanup. In scripts, parse `git twig list --porcelain -z` as NUL-delimited records.
- Put worktrees in `.worktrees/<branch>` at the main checkout's root, with branch slashes as hyphens (`feat/x` → `.worktrees/feat-x`). It's ignored globally via `~/.config/git/ignore`; don't add per-repo ignores. Repository instructions and client-managed locations (e.g. `~/.codex/worktrees`) take precedence; leave existing worktrees where they are.
- The main checkout is the first entry in `git twig list`; resolve paths from there so worktrees never nest inside each other. Create `.worktrees/` first, because twig falls back to a full stock Git checkout when the parent directory is missing: `mkdir -p .worktrees && git twig new --no-track -b feat/x .worktrees/feat-x <base>`.
- Nested worktrees inherit from the main checkout: mise merges its `mise.toml`, and Node can resolve its `node_modules`. Install dependencies in the worktree before trusting results. Never run `git clean -ffdx` in the main checkout; it deletes `.worktrees/`.
- Confirm the base revision and choose an unused destination. Check ownership and local changes before cleanup. Ask before removing, pruning, resetting, moving, or adopting existing worktrees.

## Dotfiles Deployment

When asked to make a change in `~/.dotfiles`, validate it, commit and push to `origin/main`, then deploy — without waiting for a separate request, unless told to leave it uncommitted or not to push or deploy. Report the applied commit or failure for each machine.

- There is no `dot:deploy` task. On each machine, deploy from `~/.dotfiles` with `git pull --ff-only && mise dot apply --prune` (what `mise run dot:apply` runs); run `mise bootstrap` only when packages, tools, or services must change.
- This machine deploys directly. For other machines: find them with `rex hosts list --json`, confirm the target with `rex -S <host> whoami --json`, then run that command in a dedicated session (`rex -S <host> new dotfiles-deploy --json`), verify the commit and `mise dot status` output, and kill the session afterward. Hosts missing from `rex hosts list` are offline — skip them and say so.

## macOS LaunchAgents and LaunchDaemons

- Give each job a descriptive reverse-DNS `Label` and an executable filename that clearly identifies its purpose.
- Launch executable scripts directly with a shebang. Avoid generic interpreters such as `sh`, `bash`, `node`, or `python` in `Program` or `ProgramArguments[0]`. macOS may show that name in background activity notifications.
- After registration, check the job’s `Name` in `sfltool dumpbtm` and fix generic names.
- Remove temporary jobs and their files when finished. Complete cleanup before a job unloads itself, since unloading can terminate it. Verify the job is unloaded and its plist is gone.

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

`cloudflared access curl` requires the target URL as its **first** argument (before `-sS`, `-X`, etc.). It does not use WARP auth: it checks `~/.cloudflared/` first and opens a browser login flow when no cached JWT exists (authenticate once with `cloudflared access login <url>`).

Never test whether an Access app is exposed from a machine running Cloudflare WARP: WARP identity can act as an Access identity source (enabled per app / in device enrollment permissions), so unsigned requests without `X-Requested-With: XMLHttpRequest` (for example `HEAD` or browser navigation) can get signed in as the owner and return `200` with data. Conversely, `X-Requested-With: XMLHttpRequest` suppresses inline WARP-as-Auth (returning `401` even while WARP is connected), so a `401` with that header does not prove WARP-as-Auth is disabled. Probe from a machine with WARP off and no Access session (or check the Access policy/audit logs); signed-out probes should return `401`, not data.

### Seamless Tailscale Sign-In (`botch.fyi` and Access Apps)

- Never enable Tailscale Funnel on `tsidp` (`https://idp.monster-monster.ts.net`); keep `tsidp` strictly tailnet-only.
- Default new `botch.fyi` (and personal Access-protected) web apps to the shared `Tailscale` Generic OIDC IdP (`0beb4aed-efb2-4602-86c7-fa5221d3a3bd`, backed by `gubbins/workers/tsidp-oidc` at `https://tsidp.botch.fyi` over private Workers VPC `01a2b5c8-b22e-7e53-bdca-c08290277cfd`) and reusable policy `Allow My Tailscale` (`9d8b8764-68a9-43ea-9fb4-444c83453318`, `730h`).
- For zero-click sign-in on tailnet devices, set `allowed_idps = ["0beb4aed-efb2-4602-86c7-fa5221d3a3bd"]`, `auto_redirect_to_identity = true`, and `policies = [Allow My Tailscale (1), Allow My GitHub (2)]` (preserve any `non_identity` service-token policies after them). For off-tailnet fallback, include both IdPs with `auto_redirect_to_identity = false`.
- App Workers verify the standard Cloudflare Access JWT (`https://jwdn.cloudflareaccess.com`, per-app `ACCESS_AUD`) with no per-app OIDC code; do not hardcode a GitHub email check (Tailscale sessions carry `jwdeane@github.idp.monster-monster.ts.net`). See `gubbins` D65 and `docs/runbooks/owner-live-change.md#tsidp-oidc-broker-for-cloudflare-access`.

## Cryptography & Post-Quantum Readiness

- Never roll your own cryptography, JWT/JWS parsing, base64url token decoding, or custom JWKS caching. Use audited standard libraries (e.g. `jose` `createRemoteJWKSet` + `jwtVerify` in JS/TS Workers, platform/stdlib TLS and AEAD).
- Prefer post-quantum (PQ) / hybrid algorithms where the protocol and peer support them (e.g. hybrid ML-KEM TLS, `ML-DSA` once issued by the IdP/CA). When an upstream issuer does not yet support PQ signatures (e.g. Cloudflare Access currently issues `RS256`-only JWKS), use a maintained library that tracks new `alg` values cleanly and document the upstream constraint explicitly rather than inventing a custom workaround.

## Codiff PR Walkthroughs

- On private repos, publish a walkthrough to `https://codiff.botch.fyi` and post its `/w/<slug>` link on the PR (comment or body). Never post private walkthrough URLs on public repos.
- Publish unattended via `bin/share-codiff-access.mjs` from `jwdeane/codiff` (using the write-only `codiff-cli` Access service token from the `lab` vault via `op-lab`, or `CF_ACCESS_CLIENT_ID` / `CF_ACCESS_CLIENT_SECRET` env vars). It uses the stock desktop app resources without modifying `Codiff.app` and refuses interactive `cloudflared access login` in non-TTY runs.
- Never publish private diffs to `codiff.dev`. Reads, `/shares`, comments, and deletes stay behind Cloudflare Access (`Allow My Tailscale` + `Allow My GitHub`); stored walkthroughs auto-expire after 90 days.

## MCP Events

When agents wait for approvals, CI results, or other external changes, consider [MCP Events (SEP-3415)](https://modelcontextprotocol.io/seps/3415-events-extension). Verify the target client and server support a common delivery mode (poll, push, or webhook). Keep a fallback for unsupported clients.

Scope subscriptions to authorized resources. Handle duplicate and missed events. Treat payloads as untrusted hints and recheck authoritative state and permissions before acting.

## UI Design and Verification

- Before UI work, read the project's `DESIGN.md` if present and inspect nearby components and tokens. Preserve established conventions. Reuse tokens for spacing, type, colour, radii and sizing.
- When establishing or auditing a design system, use the `design-system` skill. Record durable decisions in the project's `DESIGN.md`.
- After visual changes, render the affected states and inspect screenshots at representative desktop and mobile sizes where supported. Fix alignment, spacing, hierarchy, overflow and responsive issues, then recheck. Report any verification gaps.

## Rich Structured Query Search (`<rich-input>`)

Always use [`rich-input`](https://github.com/bramus/rich-input) (`<rich-input>`, MIT) when building or updating web search or filtering interfaces across all projects. Use it for free-text search too. Keep any quick filters in sync with the query.

- **Scope discipline**: Enable structured keywords only for real local/client-side fields (or an API that actually honours every advertised keyword). Never expose structured syntax on free-text external discovery endpoints where keywords silently fail.
- **Single parser, pure evaluator**: Consume `input.getParsedQuery()` directly rather than writing a second tokenizer. Evaluate tokens in a pure, DOM-free unit-tested module; keep a parser-token fixture test if `rich-input` is browser-only (`document.createElement` at module scope).
- **Bundle budget**: Load `<rich-input>` in its own lazy chunk and upgrade a plain `<input type="search">` in place (preserving value and caret) so initial paint stays light and fallback works if loading fails.
- **Data-derived `<datalist>`s with rich cues**: Populate `<datalist>` options dynamically from loaded data, using `<option label="…">` for live scoped facet counts and inline SVG `<img>` badges where helpful. Keep the evaluator's allowed keyword set and datalists in sync.
- **Trust & explainability**: Treat unknown keywords and out-of-vocabulary values as loud no-matches with accessible inline text diagnostics (not just wavy underlines) and one-click "Did you mean?" fixups. Sync query state to URL `?q=` (debounced `replaceState`) and preserve focus/caret across live/SSE re-renders.
- **High-leverage UX patterns**: Unify quick-filter tabs with query syntax (single source of truth), offer clickable clause pills to flip negation (`+`/`−`) or remove terms without caret editing (especially helpful on mobile), support click-to-filter (`Shift+Click` to exclude) on row metadata, and bind `/` to focus and `Esc` to clear.
- **Cross-browser verification**: `OpaqueRange` gives native `<input>` highlighting on Chromium 152+, while Safari/Firefox use `<rich-input>`'s `[contenteditable]` fallback; style shadow parts (`::part(input)`, `::part(control)`, `::part(popover)`) and `::highlight(...)` explicitly for the app theme and test both paths.

## 1Password

Never raise a 1Password prompt: the owner is usually not at the screen, and the task stalls.

- Agent shells set `commit.gpgsign=false` and `OP_BIOMETRIC_UNLOCK_ENABLED=false`. Don't override them or sign commits or tags.
- `lab` vault secrets: `op-lab <command>` (`lab` read/write service account), for example `op-lab fnox exec -- terraform plan` or `op-lab op item create - --vault lab`. Never print the token.
- SSH: use tailnet names, which need no key. LAN break-glass SSH is off in agent shells.
- `root` vault: owner-only. Don't try or retry it. Finish everything else, then give the owner the exact command to run.

## Running Unattended

A task must not stall waiting for the owner.

- Ask for every approval or answer you can foresee in one question at the start, then keep working on whatever it doesn't block.
- Delete only literal paths. `rm` on a variable or glob can raise a safety prompt that waits for a person.
- Run git as a plain command from inside the worktree. Isolated worktrees refuse `cd` to the shared checkout, `-C` with a variable, and compound git commands.
- zsh: quote globs (`--include='*.ts'`), don't split a command held in `$var`, don't assign `status` or `path`, and don't name a function after an alias.
- Before using Docker, start it if the daemon is down (`orb start`). Check a tool exists with `command -v` before relying on it.

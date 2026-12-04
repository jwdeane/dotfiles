## Communication

When reporting information to me, be extremely concise and sacrifice grammar for the sake of concision.

## Cloudflare Access Requests

For SDKs and automated clients making requests to Access-protected applications, always send:

`X-Requested-With: XMLHttpRequest`

This makes expired Access sessions return `401 Unauthorized` instead of a browser login `302` redirect. Handle `401` as an authentication signal; do not infer expiry from redirects, HTML responses, or content type.

Omit this header from manual curl examples that supply `CF-Access-Client-Id` and `CF-Access-Client-Secret`, and from `cloudflared access curl` commands. Local requests with mocked Access do not need it either.

## Shell Script Quality Gate

Whenever creating or modifying shell scripts (`.sh` files, `bash`/`sh` snippets, or executable shell entrypoints), always run formatting and lint checks before finishing:

1. Run `shfmt` to format:
    - `shfmt -w <files>` (or equivalent project-wide command)
2. Run `shellcheck` to lint:
    - `shellcheck <files>` (use appropriate shell flags if needed, e.g. `-s bash`)
3. Fix all actionable issues found by either tool.
4. If a warning is intentionally ignored, document why with a brief inline comment.

Do not consider shell-script tasks complete until these checks pass (or clearly report why they could not be run).

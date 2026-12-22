---
name: nudge
description: >-
  Schedule a message into a coding-agent session for later with the `nudge`
  CLI (a one-shot macOS launchd job that survives shell and agent exits). Use
  when the person asks to nudge, resume or continue a session at a time, or
  when they paste an agent session status block showing usage limits and
  reset times (headed `nudge >_`) or Pi `/session-id` output (`Session ID:`
  and `Directory:`): schedule a nudge, without asking what they mean.
---

# Nudge

`nudge` schedules one message into a coding-agent session at a chosen local
time. Jobs are one-shot macOS LaunchAgents under `~/.local/state/nudge/jobs`,
so they fire even when no agent or shell is running.

## A pasted session handle means "schedule a nudge"

When the person pastes either kind of session handle, they mean: schedule a
message to that session. Don't ask what they mean.

- **Pi `/session-id` output** (`Session ID: <id>` and `Directory: <dir>`, also
  copied to the clipboard): harness `pi`, with the id and directory from the
  paste. Use the time and message the person gave.
- **Agent status block** (headed `nudge >_`, with fields like
  `OpenAI Codex (v…)`, `Thread name`, `Session`, `Directory`, `Context
  window`, `5h limit`, `Weekly limit`): harness from the product name
  (`OpenAI Codex` → `codex`; `Claude Code` → `claude`), session and directory
  from those fields. With no other instruction, use the soonest exhausted
  limit (`0% left`), its reset time (`resets HH:MM`, local time; earlier if
  two are exhausted), and the message `Usage limit reset - continue.`.

Expand `~` in the directory and pass it as `-C`. Then run and confirm:

```bash
nudge -C <directory> <HH:MM> <harness> <session> "<message>"
nudge list
```

`HH:MM` resolves to the next occurrence when `nudge` runs: today if still
ahead, else tomorrow. For a reset that is not today (e.g. a weekly limit
showing a date), compute the delay and use `in <duration>` instead. Report
the job id and fire time.

## Usage

```text
nudge [OPTIONS] <when> <harness> <session> <message...>
nudge [OPTIONS] at <HH:MM> <harness> <session> <message...>
nudge [OPTIONS] in <duration> <harness> <session> <message...>
nudge [OPTIONS] now <harness> <session> <message...>
nudge list
nudge cancel <job-id|prefix|all>
nudge harnesses
```

- `<when>`: `HH:MM`, or `30s`, `10m`, `2h`, `1d` (rounded up to the next
  whole minute), or `now`.
- `-C, --cwd DIR`: directory for the resumed session (default `$PWD`, must
  exist). `--arg VALUE`: extra argument appended to the harness command.
- Harnesses: `codex`, `claude`, `pi`, `opencode`, `agy`, `amp`. Custom
  adapters at `~/.config/nudge/adapters/<harness>` override or add one.
- Job logs: `~/.local/state/nudge/logs/<job-id>.log`; history:
  `~/.local/state/nudge/history.log`.
- `nudge` is in `~/.local/bin`, deployed from `~/.dotfiles`.

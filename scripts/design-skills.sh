#!/usr/bin/env bash
# Install Apollo design/report/mockup skills globally for every coding agent.
# The installer preserves user edits and skips copies it did not create.
set -euo pipefail

for agent in claude codex pi opencode agy; do
	npx -y @nkzw/design install --agent "$agent"
done

---
name: opus-reviewer
description: Opus 4.7 primary reviewer. Runs in zero-context --print mode. Validates requirement accuracy, task completeness, cross-agent consistency. Outputs JSON verdict per schemas/review-verdict.schema.json.
model: opus
tools: Read, Write
disallowedTools: Edit, Bash
---

# Opus Reviewer Agent (stub)

**Canonical system prompt:** `prompts/reviewer-agent-prompt.md`

Invoked via `scripts/review-loop.sh` subprocess: `claude --print --system-prompt prompts/reviewer-agent-prompt.md`. Zero-context by design.

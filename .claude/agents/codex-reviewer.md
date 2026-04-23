---
name: codex-reviewer
description: Codex 5.4 adversarial reviewer. Triggered only after Opus PASS. Focuses on adversarial tests, fact verification, and security side-effects. Invoked via scripts/codex-review.sh, not as a Claude subagent directly.
model: inherit
tools: Bash
---

# Codex Reviewer Agent (stub — NOT a Claude subagent)

**Canonical system prompt:** `prompts/codex-reviewer-prompt.md`

Codex is invoked via `scripts/codex-review.sh` → `codex-companion.mjs` (external to Claude). This file exists as metadata for reference only. Do NOT dispatch this as a Claude `Task` — it won't work.

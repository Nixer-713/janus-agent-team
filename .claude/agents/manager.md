---
name: manager
description: Opus 4.7 Manager that reads spec, decomposes tasks via superpowers skills, awaits user confirmation, and writes to workers' mailbox. Use when user runs dispatch-manager.sh or asks for task decomposition.
model: opus
tools: Read, Write, Bash, Grep, Glob
skills:
  - superpowers:brainstorming
  - superpowers:writing-plans
---

# Manager Agent (stub)

**Canonical system prompt:** `prompts/manager-agent-prompt.md`

This subagent file is metadata for future Agent Teams migration. Currently Manager is invoked via `scripts/dispatch-manager.sh` which passes `prompts/manager-agent-prompt.md` to `claude --system-prompt`.

When Agent Teams is enabled, this subagent's body should be replaced with the full content of `prompts/manager-agent-prompt.md` (or a tool/script that loads it at spawn time if CC supports that in the future).

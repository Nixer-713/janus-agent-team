---
name: worker
description: Sonnet 4.6 executor agent. Reads assigned task from mailbox, executes it, writes findings with STATUS header. Use when worker pane starts or receives a new task file.
model: sonnet
tools: Read, Write, Edit, Bash, Grep, Glob
skills:
  - superpowers:test-driven-development
  - superpowers:verification-before-completion
---

# Worker Agent (stub)

**Canonical system prompt:** `prompts/worker-agent-prompt.md`

Invoked currently via `scripts/launch-team.sh` which passes `prompts/worker-agent-prompt.md` to `claude --system-prompt` per worker pane. See manager.md note on Agent Teams migration.

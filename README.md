# Janus — Agent Team Template

> **A reusable multi-agent team for Claude Code.**
> Opus 4.7 plans, Sonnet 4.6 executes, Opus + Codex review in series.

<p align="left">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Shell" src="https://img.shields.io/badge/shell-bash-green.svg">
  <img alt="Claude Code" src="https://img.shields.io/badge/Claude%20Code-compatible-7C3AED">
  <img alt="Codex" src="https://img.shields.io/badge/Codex-adversarial%20gate-0891B2">
  <img alt="Version" src="https://img.shields.io/badge/version-2.0.0-orange">
  <a href="README.zh.md"><img alt="zh" src="https://img.shields.io/badge/lang-中文-red"></a>
</p>

---

Named after the Roman two-faced god — **one face looks forward**, one looks backward.
The project mirrors that duality: a **primary reviewer** (Opus) judges the work as presented; an **adversarial reviewer** (Codex) hunts for what was missed.

Copy this folder into any project and you get a working Claude Code agent team out of the box — no scaffolding, no guesswork.

## Why Janus?

Most "agent team" setups either:
- **Trust a single reviewer** — one model's blind spots become the pipeline's blind spots, or
- **Run everything in one session** — context bleeds between roles, accountability collapses.

Janus fixes both:

1. **Two independent reviewers, one gate each.** Opus 4.7 covers semantics (did the worker understand the spec?). Codex 5.4 covers adversarial edges (does this actually work on malformed input?). Different models, different failure modes, sequential gate.
2. **Fresh context per review.** Every reviewer call is a `--print` one-shot session. Zero memory of prior runs. No drift, no rationalization.
3. **Filesystem as message bus.** No database, no sockets, no shared state beyond the directory tree. Crash-resilient, inspectable, template-portable.

## Architecture

```mermaid
flowchart LR
    User[👤 You] -->|writes spec| Spec[specs/current-spec.md]
    Spec --> Manager[🎯 Opus Manager]
    Manager -->|draft tasks| User
    User -->|确认 confirm| Manager
    Manager -->|mailbox/worker-1/| W1[⚙️ Worker-1<br/>Sonnet 4.6]
    Manager -->|mailbox/worker-2/| W2[⚙️ Worker-2<br/>Sonnet 4.6]
    W1 -->|findings/| Opus[🔍 Opus Reviewer<br/>3-dimension audit]
    W2 -->|findings/| Opus
    Opus -->|REDISPATCH| W1
    Opus -->|REDISPATCH| W2
    Opus -->|ESCALATE| User
    Opus -->|PASS| Codex[🛡️ Codex Reviewer<br/>adversarial]
    Codex -->|approve| Final[📄 reports/*-final.json]
    Codex -->|needs-attention<br/>medium/low| W1
    Codex -->|needs-attention<br/>critical/high| User

    classDef user fill:#f59e0b,stroke:#d97706,color:#1a1a1a
    classDef manager fill:#8b5cf6,stroke:#7c3aed,color:#fff
    classDef worker fill:#10b981,stroke:#059669,color:#fff
    classDef reviewer fill:#0891b2,stroke:#0e7490,color:#fff
    classDef codex fill:#7c3aed,stroke:#6d28d9,color:#fff
    classDef artifact fill:#64748b,stroke:#475569,color:#fff

    class User user
    class Manager manager
    class W1,W2 worker
    class Opus reviewer
    class Codex codex
    class Spec,Final artifact
```

### Pane layout (iTerm2, 6 panes)

```
┌──────────────┬──────────────┬──────────────┐
│ Opus Manager │ Worker-1     │ Worker-2     │
│ (dispatch)   │ (Sonnet 4.6) │ (Sonnet 4.6) │
├──────────────┼──────────────┼──────────────┤
│ Opus Review  │ Codex Review │ Reports      │
│ log (tail)   │ log (tail)   │ (tail)       │
└──────────────┴──────────────┴──────────────┘
```

## Features

- 🎯 **Smart task decomposition** — Opus Manager uses the [Superpowers](https://github.com/obra/superpowers) `brainstorming` + `writing-plans` skills to turn a vague spec into concrete, verifiable worker tasks
- 🛂 **Two-gate review pipeline** — Opus primary audit (requirement accuracy / task completeness / cross-agent consistency) then Codex adversarial pass (edge cases / fact verification / safety side-effects)
- 🔄 **Auto-redispatch loop** — low-severity issues roll back to the worker with specific fix instructions; no human in the loop unless it's genuinely ambiguous
- 🧊 **Zero-context reviewers** — every review is a fresh `claude --print` session; no bias drift across iterations
- 📬 **Filesystem-only message bus** — everything goes through `specs/`, `mailbox/`, `findings/`, `reports/`; no infra to stand up
- 🪶 **Fail-soft Codex** — if `codex-companion.mjs` is missing, pipeline degrades to Opus-only instead of hanging
- 📦 **Copy-paste template** — `.gitkeep` anchors, dynamic `TEAM_DIR` resolution, zero hardcoded paths

## Quick Start

```bash
# 1. Clone or copy this folder into your project
git clone https://github.com/Nixer-713/janus-agent-team.git
cd janus-agent-team

# 2. One-time setup (node, claude, omc, codex, plugins)
bash scripts/setup-plugins.sh

# 3. Write your spec
vim specs/current-spec.md

# 4. Launch the 6-pane team in iTerm2
bash scripts/launch-team.sh /path/to/your/project current-spec.md

# 5. In the Manager pane, trigger task decomposition
bash scripts/dispatch-manager.sh current-spec.md

# 6. Opus prints a task draft → you reply "确认" (confirm) → tasks auto-dispatch

# 7. Monitor
tail -f logs/review-loop.log    # Opus audit
tail -f logs/codex-review.log   # Codex adversarial

# 8. When done
bash scripts/stop-team.sh
```

## How the dual gate works

```
Worker writes findings (STATUS: COMPLETED)
          │
          ▼
   Opus Reviewer (3-dimension audit, fresh session)
          │
   ┌──────┼──────┐
   │      │      │
 REDISP ESCAL  PASS ──► Codex Reviewer (adversarial, fresh session)
   │      │              │
   ▼      ▼       ┌──────┼──────┐
 worker  human  APPROVE  REDISP  ESCAL
 revise  decides   │      │      │
                   ▼      ▼      ▼
             final.json  worker  human
```

| Stage | Model | Focus | Verdict schema |
|-------|-------|-------|----------------|
| Primary | `claude-opus-4-7` | requirement accuracy, task completeness, cross-agent consistency | [`schemas/review-verdict.schema.json`](schemas/review-verdict.schema.json) |
| Adversarial | `gpt-5.4-codex` | edge cases, fact verification, security side-effects | [`schemas/codex-verdict.schema.json`](schemas/codex-verdict.schema.json) |

**Key property**: Opus's PASS is the first gate, not the final verdict. Opus knows this explicitly and doesn't relax its bar because "Codex will catch it anyway." Codex in turn is prompted to not repeat what Opus already flagged, so the two gates cover different failure classes without redundant token spend.

## Project structure

```
janus-agent-team/
├── README.md                          # this file (EN)
├── README.zh.md                       # Chinese version
├── LICENSE                            # MIT
├── team-config.json                   # roles, models, pipeline topology
│
├── .claude/
│   ├── settings.json                  # project-level CC permissions + env
│   └── agents/                        # subagent metadata (for future Agent Teams)
│
├── prompts/                           # system prompts (4 files)
│   ├── manager-agent-prompt.md
│   ├── worker-agent-prompt.md
│   ├── reviewer-agent-prompt.md
│   └── codex-reviewer-prompt.md
│
├── scripts/                           # bash orchestration (7 files)
│   ├── launch-team.sh                 # opens 6 iTerm2 panes
│   ├── dispatch-manager.sh            # triggers Opus task decomposition
│   ├── dispatch-task.sh               # direct task send (legacy/escape hatch)
│   ├── review-loop.sh                 # polls findings/ → Opus → Codex
│   ├── codex-review.sh                # adversarial gate via codex-companion.mjs
│   ├── stop-team.sh                   # kills the review daemon
│   └── setup-plugins.sh               # install deps + plugin checks
│
├── schemas/                           # JSON Schema (Draft 2020-12)
│   ├── review-verdict.schema.json     # Opus verdict structure
│   └── codex-verdict.schema.json      # Codex verdict structure (aligned w/ codex-plugin-cc)
│
├── specs/                             # your specs go here
├── findings/                          # worker outputs
├── reports/                           # review reports + final.json
├── mailbox/
│   ├── worker-1/
│   ├── worker-2/
│   └── reviewer/
├── logs/                              # review-loop.log, codex-review.log
└── docs/superpowers/                  # design spec + implementation plan
```

## Configuration

### Model routing — [`team-config.json`](team-config.json)

```jsonc
{
  "models": {
    "manager": "claude-opus-4-7",
    "worker": "claude-sonnet-4-6",
    "opus_reviewer": "claude-opus-4-7",
    "codex_reviewer": "gpt-5.4-codex"
  },
  "review_pipeline": {
    "topology": "sequential_gate",
    "codex_severity_routing": {
      "critical": "escalate",
      "high": "escalate",
      "medium": "redispatch",
      "low": "redispatch"
    }
  }
}
```

### Permissions — [`.claude/settings.json`](.claude/settings.json)

Workers have scoped write access to `findings/` / `reports/` / `mailbox/` / `logs/` only. Spec files are write-protected. Destructive ops (`rm -rf`, `git push`, `git reset --hard`) are explicitly denied.

### Dispatch modes

- **`split`** (default) — tasks divided across workers, parallel execution
- **`cross_check`** — same task to both workers, reviewer validates consistency for critical paths

## Dependencies

Install once via `bash scripts/setup-plugins.sh`:

- [Node.js](https://nodejs.org) ≥ 18
- [Claude Code CLI](https://code.claude.com) — `npm i -g @anthropic-ai/claude-code`
- [oh-my-claudecode (omc)](https://github.com/yeachan-heo/oh-my-claudecode) — optional, for model routing
- [Codex CLI](https://github.com/openai/codex) — `npm i -g @openai/codex`
- [codex-plugin-cc](https://github.com/openai/codex-plugin-cc) — via `/plugin install codex@openai-codex`
- [Superpowers](https://github.com/obra/superpowers) — via `/plugin install superpowers`
- [iTerm2](https://iterm2.com) with Python API enabled (for 6-pane layout)
- Python 3 (for JSON parsing in shell scripts)

## FAQ

<details>
<summary><b>Why not use Claude Code's native Agent Teams (experimental flag)?</b></summary>

It's explicitly a non-goal for v2. The experimental flag is still evolving and the API may change. The subagent stubs in `.claude/agents/` are forward-compatible — flip a switch in the future and they become live.
</details>

<details>
<summary><b>What if Codex is unavailable?</b></summary>

`scripts/codex-review.sh` degrades fail-soft: if `codex-companion.mjs` can't be found or the call fails, it writes an APPROVE verdict with a "Codex unavailable" note and the pipeline continues with Opus-only judgment. Your work doesn't stall.
</details>

<details>
<summary><b>Can I add more workers?</b></summary>

Yes, but edit 4 places: `team-config.json` (`roles.worker.instances`), `.claude/settings.json` (`Write(mailbox/**)` already covers it), `scripts/launch-team.sh` (add a pane), `scripts/dispatch-task.sh` (validation list). Two workers is the v2 default because cross-agent consistency checks only need a pair.
</details>

<details>
<summary><b>How do I debug when a worker's findings don't trigger a review?</b></summary>

Check `logs/review-loop.log`. Most common causes: findings file lacks a `STATUS: COMPLETED` header, findings filename doesn't match `worker-N-task.md` pattern, or `.reviewed-cache` has an old entry with the same mtime. Bump the file's mtime with `touch` to force re-review.
</details>

<details>
<summary><b>Does this work on Linux / Windows?</b></summary>

Linux: scripts work but pane automation uses iTerm2 AppleScript (macOS-only). Adapt to tmux via `$DISPLAY_MODE` in `launch-team.sh`. Windows: not tested — use WSL for full compatibility.
</details>

## Contributing

This started as a personal template and is published as-is. PRs welcome for:

- tmux / non-iTerm2 pane automation
- Additional review dimensions
- Better Codex severity grading rubrics
- Linux-specific testing

Open an issue first for design-level changes (new roles, new topology, etc.).

## Design philosophy

Three principles govern the codebase:

1. **Filesystem over infrastructure.** Any state that needs to survive a crash lives in a file under the project tree. No databases, no sockets, no shared memory.
2. **Reviewers are blind witnesses.** Every reviewer call is zero-context — they see spec + findings + (for Codex) the prior Opus report, nothing else. No conversational drift.
3. **Automate the common, escalate the ambiguous.** Low-risk issues auto-roll back to the worker. Conflicts, fundamental misunderstandings, and security risks go straight to the human.

## License

MIT — see [LICENSE](LICENSE).

## Acknowledgments

Built on top of:
- [obra/superpowers](https://github.com/obra/superpowers) — the skill system that makes Manager task decomposition actually work
- [openai/codex-plugin-cc](https://github.com/openai/codex-plugin-cc) — bridges Codex CLI into Claude Code sessions
- [yeachan-heo/oh-my-claudecode](https://github.com/yeachan-heo/oh-my-claudecode) — role-based model routing patterns

---

<p align="center">
  <sub>
    <b>Janus</b> · <a href="README.zh.md">中文</a> · <a href="docs/superpowers/specs/2026-04-23-agent-team-design.md">Design Spec</a> · <a href="docs/superpowers/plans/2026-04-23-agent-team-implementation.md">Implementation Plan</a>
  </sub>
</p>

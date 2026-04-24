# Janus — Agent Team 模板

> **可复用的 Claude Code 多 agent 团队模板。**
> Opus 4.7 拆解任务，Sonnet 4.6 执行，Opus + Codex 串行审查。

<p align="left">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Shell" src="https://img.shields.io/badge/shell-bash-green.svg">
  <img alt="Claude Code" src="https://img.shields.io/badge/Claude%20Code-兼容-7C3AED">
  <img alt="Codex" src="https://img.shields.io/badge/Codex-对抗审查门-0891B2">
  <img alt="Version" src="https://img.shields.io/badge/version-2.0.0-orange">
  <a href="README.md"><img alt="en" src="https://img.shields.io/badge/lang-English-red"></a>
</p>

---

项目命名取自罗马双面神 Janus —— **一面朝前看，一面朝后看**。
对应到本项目：**主审 reviewer**（Opus）评判产出物，**对抗 reviewer**（Codex）寻找它漏掉的东西。

把这个文件夹拷贝到任何项目里，立即拥有一个开箱即用的 Claude Code agent 团队 —— 无需脚手架，无需踩坑。

## 为什么是 Janus

大多数 "agent team" 方案要么：
- **只信任单一审查者** —— 一个模型的盲点就是整个 pipeline 的盲点；要么
- **所有角色挤在一个 session** —— 上下文相互污染，责任边界崩塌。

Janus 同时解决这两个问题：

1. **两个独立审查者，串行门控。** Opus 4.7 看语义层（worker 是否理解 spec？）。Codex 5.4 看对抗层（这东西能扛住非典型输入吗？）。不同模型，不同失败模式，串行接力。
2. **每次审查都是全新上下文。** 每个 reviewer 调用都是 `--print` 单次会话，零记忆。不会"惯性放水"。
3. **文件系统当消息总线。** 没有数据库、没有 socket、没有共享内存。崩溃可恢复、可手动检查、可拷贝迁移。

## 架构

```mermaid
flowchart LR
    User[👤 你] -->|写 spec| Spec[specs/current-spec.md]
    Spec --> Manager[🎯 Opus Manager]
    Manager -->|任务草案| User
    User -->|确认| Manager
    Manager -->|mailbox/worker-1/| W1[⚙️ Worker-1<br/>Sonnet 4.6]
    Manager -->|mailbox/worker-2/| W2[⚙️ Worker-2<br/>Sonnet 4.6]
    W1 -->|findings/| Opus[🔍 Opus 主审<br/>三维审查]
    W2 -->|findings/| Opus
    Opus -->|REDISPATCH| W1
    Opus -->|REDISPATCH| W2
    Opus -->|ESCALATE| User
    Opus -->|PASS| Codex[🛡️ Codex 对抗审]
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

### iTerm2 6 窗格布局

```
┌──────────────┬──────────────┬──────────────┐
│ Opus Manager │ Worker-1     │ Worker-2     │
│ (拆解/派发)   │ (Sonnet 4.6) │ (Sonnet 4.6) │
├──────────────┼──────────────┼──────────────┤
│ Opus Review  │ Codex Review │ Reports      │
│ log (tail)   │ log (tail)   │ (tail)       │
└──────────────┴──────────────┴──────────────┘
```

## 核心特性

- 🎯 **智能任务拆解** — Opus Manager 调用 [Superpowers](https://github.com/obra/superpowers) 的 `brainstorming` + `writing-plans` skill，把含糊的 spec 拆成可验收的具体任务
- 🛂 **双门审查 pipeline** — Opus 主审（需求准确性 / 任务完成度 / 跨 agent 一致性）→ Codex 对抗审（边界条件 / 事实核验 / 安全副作用）
- 🔄 **自动重派回环** — 低风险问题自动回到 worker 修订，仅在真正模糊或冲突时才中断你
- 🧊 **审查者零上下文** — 每次审查都是全新 `claude --print` 会话，杜绝迭代间的偏见漂移
- 📬 **纯文件系统消息总线** — 全部走 `specs/` / `mailbox/` / `findings/` / `reports/`，无需任何外部基础设施
- 🪶 **Codex 失败软降级** — `codex-companion.mjs` 缺失时 pipeline 降级为 Opus-only，不会卡死
- 📦 **拷贝即用模板** — `.gitkeep` 锚定运行时目录、动态 `TEAM_DIR` 计算、零硬编码路径

## 快速开始

```bash
# 1. 克隆仓库或拷贝文件夹到你的项目
git clone https://github.com/Nixer-713/janus-agent-team.git
cd janus-agent-team

# 2. 一次性装环境（node / claude / omc / codex / 插件）
bash scripts/setup-plugins.sh

# 3. 写你的 spec
vim specs/current-spec.md

# 4. 启动团队（6 窗格 iTerm2）
bash scripts/launch-team.sh /path/to/your/project current-spec.md

# 5. 在 Manager 窗格触发拆解
bash scripts/dispatch-manager.sh current-spec.md

# 6. Opus 打印任务草案 → 你回复"确认" → 任务自动派发到 mailbox

# 7. 监控
tail -f logs/review-loop.log    # Opus 审查
tail -f logs/codex-review.log   # Codex 对抗审

# 8. 终止全部 agent
bash scripts/stop-team.sh
```

## 双门工作机制

```
Worker 写 findings (STATUS: COMPLETED)
          │
          ▼
   Opus 主审（三维，零上下文）
          │
   ┌──────┼──────┐
   │      │      │
 REDISP ESCAL  PASS ──► Codex 对抗审（零上下文）
   │      │              │
   ▼      ▼       ┌──────┼──────┐
 worker  你    APPROVE  REDISP  ESCAL
 修订    决策     │      │      │
                 ▼      ▼      ▼
            final.json worker  你
```

| 阶段 | 模型 | 关注维度 | Verdict schema |
|------|------|----------|----------------|
| 主审 | `claude-opus-4-7` | 需求准确性 / 任务完成度 / 跨 agent 一致性 | [`schemas/review-verdict.schema.json`](schemas/review-verdict.schema.json) |
| 对抗 | `gpt-5.4-codex` | 边界条件 / 事实核验 / 安全副作用 | [`schemas/codex-verdict.schema.json`](schemas/codex-verdict.schema.json) |

**关键不变性**：Opus 的 PASS 只是第一道门，不是最终判决。Opus prompt 里明确告诉它"不要因为想到 Codex 会再审就放水"。Codex prompt 里明确要求"不要重复 Opus 已经发现的问题"。两个门覆盖不同失败类别，token 不浪费。

## 项目结构

```
janus-agent-team/
├── README.md                          # 主 README（英文）
├── README.zh.md                       # 本文件（中文）
├── LICENSE                            # MIT
├── team-config.json                   # 角色 / 模型 / pipeline 拓扑
│
├── .claude/
│   ├── settings.json                  # 项目级 CC 权限 + 环境变量
│   └── agents/                        # subagent 元数据（未来 Agent Teams 用）
│
├── prompts/                           # system prompt（4 个）
│   ├── manager-agent-prompt.md
│   ├── worker-agent-prompt.md
│   ├── reviewer-agent-prompt.md
│   └── codex-reviewer-prompt.md
│
├── scripts/                           # bash 编排脚本（7 个）
│   ├── launch-team.sh                 # 开 6 个 iTerm2 窗格
│   ├── dispatch-manager.sh            # 触发 Opus 任务拆解
│   ├── dispatch-task.sh               # 直接派发任务（备用通道）
│   ├── review-loop.sh                 # 轮询 findings/ → Opus → Codex
│   ├── codex-review.sh                # 通过 codex-companion.mjs 调对抗审
│   ├── stop-team.sh                   # 停止 review 守护进程
│   └── setup-plugins.sh               # 装依赖 + 检查插件
│
├── schemas/                           # JSON Schema (Draft 2020-12)
│   ├── review-verdict.schema.json     # Opus verdict 结构
│   └── codex-verdict.schema.json      # Codex verdict 结构（对齐 codex-plugin-cc）
│
├── specs/                             # 你的 spec
├── findings/                          # worker 输出
├── reports/                           # 审查报告 + final.json
├── mailbox/
│   ├── worker-1/
│   ├── worker-2/
│   └── reviewer/
├── logs/                              # review-loop.log / codex-review.log
└── docs/superpowers/                  # 设计 spec + 实施计划
```

## 配置

### 模型路由 — [`team-config.json`](team-config.json)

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

### 权限 — [`.claude/settings.json`](.claude/settings.json)

Workers 只能写 `findings/` / `reports/` / `mailbox/` / `logs/`。Spec 文件写入被禁止。`rm -rf` / `git push` / `git reset --hard` 等不可逆操作被显式拒绝。

### 派发模式

- **`split`**（默认）— 任务分给不同 worker 并行执行
- **`cross_check`** — 同一任务派给两个 worker，reviewer 验证一致性（关键路径用）

## 依赖

通过 `bash scripts/setup-plugins.sh` 一次装好：

- [Node.js](https://nodejs.org) ≥ 18
- [Claude Code CLI](https://code.claude.com) — `npm i -g @anthropic-ai/claude-code`
- [oh-my-claudecode (omc)](https://github.com/yeachan-heo/oh-my-claudecode) — 可选，用于模型路由
- [Codex CLI](https://github.com/openai/codex) — `npm i -g @openai/codex`
- [codex-plugin-cc](https://github.com/openai/codex-plugin-cc) — `/plugin install codex@openai-codex`
- [Superpowers](https://github.com/obra/superpowers) — `/plugin install superpowers`
- [iTerm2](https://iterm2.com) 启用 Python API（用于 6 窗格布局）
- Python 3（shell 脚本里解析 JSON 用）

## 常见问题

<details>
<summary><b>为什么不用 Claude Code 原生 Agent Teams（实验 flag）？</b></summary>

v2 明确将其列为 non-goal。实验特性还在演化，API 可能破坏性变化。`.claude/agents/` 里的 subagent stub 是前向兼容的 —— 未来 flag 稳定后切换即可。
</details>

<details>
<summary><b>Codex 不可用时会发生什么？</b></summary>

`scripts/codex-review.sh` 失败软降级：找不到 `codex-companion.mjs` 或调用失败时，写入 APPROVE verdict 并附带"Codex unavailable"说明，pipeline 继续走 Opus-only 判决。你的工作不会卡住。
</details>

<details>
<summary><b>能加更多 worker 吗？</b></summary>

可以，但要改 4 个地方：`team-config.json` (`roles.worker.instances`)、`.claude/settings.json` (`Write(mailbox/**)` 已覆盖)、`scripts/launch-team.sh`（加窗格）、`scripts/dispatch-task.sh`（验证白名单）。v2 默认 2 个 worker 是因为跨 agent 一致性校验只需要两份。
</details>

<details>
<summary><b>Worker 完成 findings 但没触发审查怎么办？</b></summary>

查 `logs/review-loop.log`。常见原因：findings 文件缺 `STATUS: COMPLETED` 头；文件名不符合 `worker-N-task.md` 格式；或 `.reviewed-cache` 里有相同 mtime 的旧条目。`touch` 一下文件强制重审。
</details>

<details>
<summary><b>能在 Linux / Windows 上跑吗？</b></summary>

Linux：脚本能跑，但窗格自动化用了 iTerm2 AppleScript（仅 macOS）。可以改 `launch-team.sh` 里的 `$DISPLAY_MODE` 走 tmux。Windows：未测试，建议用 WSL。
</details>

## 设计哲学

三条原则贯穿整个 codebase：

1. **文件系统优先于基础设施。** 任何需要在崩溃后存活的状态都写到项目目录下的文件。无数据库、无 socket、无共享内存。
2. **审查者是无知证人。** 每个 reviewer 调用都是零上下文 —— 它们只看到 spec + findings +（Codex 还看 Opus 的报告），其他什么都不知道。无对话漂移。
3. **常规自动化，模糊上抛。** 低风险问题自动回到 worker 修订。冲突、根本性误解、安全风险直接抛给人类。

## 贡献

这是从个人模板演化来的项目，原样发布。欢迎 PR：

- tmux / 非 iTerm2 窗格自动化
- 新的审查维度
- 更好的 Codex severity 评级标准
- Linux 专项测试

设计层面的改动（新角色、新拓扑等）请先开 issue 讨论。

## 许可证

MIT —— 见 [LICENSE](LICENSE)

## 致谢

构建于这些项目之上：
- [obra/superpowers](https://github.com/obra/superpowers) —— Manager 任务拆解的 skill 系统
- [openai/codex-plugin-cc](https://github.com/openai/codex-plugin-cc) —— 把 Codex CLI 桥接进 Claude Code 会话
- [yeachan-heo/oh-my-claudecode](https://github.com/yeachan-heo/oh-my-claudecode) —— 基于角色的模型路由模式

---

<p align="center">
  <sub>
    <b>Janus</b> · <a href="README.md">English</a> · <a href="docs/superpowers/specs/2026-04-23-agent-team-design.md">设计规范</a> · <a href="docs/superpowers/plans/2026-04-23-agent-team-implementation.md">实施计划</a>
  </sub>
</p>

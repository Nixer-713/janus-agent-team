# Agent Team 设计规范 — Opus Manager + Sonnet Workers + 双审查门

**日期**: 2026-04-23
**状态**: 设计稿（待实施）
**项目路径**: `/Users/nixer/Claude code储备/agent-team`

---

## 背景

现有项目已有成熟的四窗格 agent team（3 workers + 1 reviewer），通过文件系统 mailbox 和 `review-loop.sh` 轮询实现异步审查。本次升级目标：

1. 引入 **Opus 4.7 Manager** 作为"带脑子"的任务拆解者（此前 orchestrator = 用户手动）
2. 升级为 **双审查门**：Opus 4.7（主审）+ Codex 5.4（对抗门），串行执行
3. 显式的 **模型路由**（当前无 model 字段）
4. 集成 omc、Superpowers、codex-plugin-cc 三个工具栈
5. Worker 数量从 3 降为 2

## 设计决策

经过交互式 brainstorming 确认的三条关键决策：

| # | 决策点 | 选择 | 原因 |
|---|--------|------|------|
| 1 | 双审查者拓扑 | **串行门控** | Opus 先审过滤明显问题，Codex 只对 PASS 做对抗审，保持隔离边界，改动最小 |
| 2 | Manager 自动化级别 | **半自动** | Opus 负责拆解决策（价值），用户保留任务边界确认权（控制） |
| 3 | 执行层拓扑 | **混合架构** | iTerm2 多窗格保持可视性，Manager 窗格内嵌 Superpowers skill 做智能决策；不依赖 Agent Teams 实验 flag |
| 4 | Worker 数量 | **2** | 减少屏幕占用；跨 agent 一致性校验仍可工作（对比两份 findings） |

## 架构总览

### 角色与模型路由

| 角色 | 模型 | 数量 | 职责 | 工具限制 |
|------|------|------|------|----------|
| `manager` | `claude-opus-4-7` | 1 | 读 spec → 用 `superpowers:writing-plans` 拆解 → 用户确认 → 写 mailbox | Read + Write(mailbox/) + Bash(限定) |
| `worker` | `claude-sonnet-4-6` | 2 | 读 mailbox → 执行任务 → 写 findings/ | Read + Write(findings/) + Bash + Edit |
| `opus-reviewer` | `claude-opus-4-7` | 0 (按需 `--print`) | 三维审查：需求准确性、完成度、跨 agent 一致性 | Read 仅限 specs/ findings/ + Write 仅限 reports/ mailbox/ |
| `codex-reviewer` | `gpt-5.4-codex` | 0 (按需 `--print`) | Opus PASS 后的对抗审查，只关注反例和失败场景 | 通过 `codex-companion.mjs` 调用 |

### 双审查门（串行 Pipeline）

```
Worker 写 findings (STATUS: COMPLETED)
   ↓
Opus Reviewer 审 (fresh session, 3 dims)
   ├─ REDISPATCH → mailbox/worker-X/redispatch-*.md → 回到 Worker
   ├─ ESCALATE → reports/ESCALATION-*.md + 红色告警 → 人工介入
   └─ PASS ↓
Codex Reviewer 对抗审 (fresh session via codex-companion.mjs)
   ├─ needs-attention → 根据严格度升级为 REDISPATCH 或 ESCALATE
   └─ approve → reports/<task>-final.json（双门通过）
```

**关键不变性**：
- 每次审查都是 `--print` 调用的新 session，零上下文污染（现有机制保留）
- Codex 只在 Opus PASS 后触发，失败不走 Codex（节省 token + 清晰责任边界）
- 两个审查者都通过 `reports/` 和 `mailbox/` 文件驱动，不直接互相通信

### 端到端流程

```
① 用户 → 写 specs/current-spec.md

② bash scripts/dispatch-manager.sh
   Manager 窗格 (Opus 4.7) 启动 claude session
     → 读 spec
     → 调用 superpowers:brainstorming 理解意图
     → 调用 superpowers:writing-plans 产出任务列表草案
     → 在窗格里打印给用户审阅

③ 用户 → 在 Manager 窗格回车 "确认" / 或修改后确认
   Manager 把确认版的任务写入：
     mailbox/worker-1/<task_id>.md
     mailbox/worker-2/<task_id>.md

   派发模式（默认 split，可由 Manager 在拆解时声明）：
   · split       —— 任务分给不同 worker 并行执行（默认）
   · cross-check —— 同一任务同时派给 worker-1 和 worker-2，
                     用于跨 agent 一致性校验（关键任务）

④ Worker 窗格 (Sonnet 4.6, 2 个) 自动感知 mailbox 新文件
   → 读 spec + 任务描述
   → 调用 superpowers:test-driven-development 保证交付
   → 写 findings/<worker>-<task_id>.md（首行 STATUS: COMPLETED）

⑤ review-loop.sh（后台）每 8s 扫描 findings/
   对新完成的 findings 触发 Opus Reviewer：
     claude --print --model opus --system-prompt reviewer-agent-prompt.md
   输入：spec 内容 + findings + 其他 worker 的同任务 findings
   输出：符合 review-verdict.schema.json 的 JSON

⑥ review-loop 解析 verdict 并行动：
   · PASS → 进入 ⑦（Codex 对抗门）
   · REDISPATCH → 写 mailbox/worker-X/redispatch-*.md → Worker 修订 → 回 ④
   · ESCALATE → 写 reports/ESCALATION-*.md + 终端红色告警

⑦ review-loop 串行调用 Codex：
   bash scripts/codex-review.sh <findings-file>
   内部：node $CODEX_PLUGIN/scripts/codex-companion.mjs task --print \
          --mode review --schema codex-verdict.schema.json
   输入：同 ⑤
   输出：{verdict: approve | needs-attention, findings: [...]}

⑧ Codex verdict 处理：
   · approve → reports/<task>-final.json（完整审查通过）
   · needs-attention → 根据 severity：
       - critical/high → ESCALATE
       - medium/low → REDISPATCH（带 Codex 指出的具体问题）
```

### 窗格布局（iTerm2，3×2）

```
┌──────────────────────┬──────────────────────┬──────────────────────┐
│ Opus Manager         │ Worker-1 · Sonnet    │ Worker-2 · Sonnet    │
│ (dispatch-manager)   │ (读 mailbox / 执行)   │ (读 mailbox / 执行)   │
├──────────────────────┼──────────────────────┼──────────────────────┤
│ Opus Reviewer Log    │ Codex Review Log     │ Events / Reports     │
│ (tail review-loop)   │ (tail codex-loop)    │ (tail reports/)      │
└──────────────────────┴──────────────────────┴──────────────────────┘
```

6 窗格 3×2。比现有 4 窗格增加：Manager 窗格、Codex 日志窗格；Reviewer 从独立 claude 实例改为 tail 日志窗格（真正的 reviewer 是 `review-loop.sh` 后台进程的 `--print` 调用）。

## 目录与文件结构

```
agent-team/
├── README.md                          [改：架构章节更新]
├── team-config.json                   [改：加 models{} + reviewers{opus, codex}]
│
├── prompts/                           [新]
│   ├── manager-agent-prompt.md        [新] Opus Manager 指令
│   ├── worker-agent-prompt.md         (从根目录迁入，保留内容)
│   ├── reviewer-agent-prompt.md       [改] 只保留 Opus 擅长的维度
│   └── codex-reviewer-prompt.md       [新] Codex 对抗审查指令（反例导向）
│
├── scripts/                           [新]
│   ├── launch-team.sh                 [改] 6 窗格 + 模型参数注入
│   ├── dispatch-manager.sh            [新] 触发 Opus 拆解流程
│   ├── dispatch-task.sh               (保留)
│   ├── review-loop.sh                 [改] 加 Codex 串行门
│   ├── codex-review.sh                [新] 调 codex-companion.mjs
│   ├── stop-team.sh                   (保留)
│   └── setup-plugins.sh               [改] 加 omc / codex-plugin-cc / superpowers 装配
│
├── schemas/                           [新]
│   ├── review-verdict.schema.json     [新] Opus 输出 JSON Schema
│   └── codex-verdict.schema.json      [新] 对齐 codex-plugin-cc 的 review-output.schema.json
│
├── .claude/                           [新]
│   ├── settings.json                  [新] 权限 + env + hooks
│   └── agents/                        [新] 预置 subagent 定义（未来迁移 Agent Teams 用）
│       ├── manager.md
│       ├── worker.md
│       ├── opus-reviewer.md
│       └── codex-reviewer.md
│
├── specs/                             (保留) 用户写 spec
├── findings/                          (保留) worker 输出
├── reports/                           (保留) 审查报告 + final
├── mailbox/                           (保留) 调整为 worker-1 worker-2 reviewer 三个目录
└── logs/                              (保留) loop 日志 + pid
```

## 工具栈集成

### omc (oh-my-claudecode)

- Manager 窗格启用 omc，用 `~/.config/claude-omc/config.jsonc` 做模型路由
- Manager 内部通过 `Task(subagent_type="oh-my-claudecode:planner")` 做复杂任务拆解
- Workers 通过 `Task(subagent_type="oh-my-claudecode:executor")` 提升执行质量

### Superpowers Plugin

- **Manager**: `superpowers:brainstorming` + `superpowers:writing-plans` 做 spec → tasks 转换
- **Workers**: `superpowers:test-driven-development` + `superpowers:verification-before-completion`
- **Reviewer prompt**: 嵌入 `verification-before-completion` 的验收清单作为审查维度参考

### codex-plugin-cc

- `codex-review.sh` 调用 `$CODEX_PLUGIN_ROOT/scripts/codex-companion.mjs task --print`
- Verdict 格式对齐插件自带的 `review-output.schema.json`
- 用 `--model gpt-5.4-codex` 显式指定

### Agent Teams（实验 flag）

- 当前不启用
- 在 `.claude/agents/*.md` 预置 subagent 定义
- 未来 flag 稳定后，Manager 可升级为 TeamCreate + TaskCreate 模式

## 审查维度（Opus Reviewer）

与现有三维审查保持一致：

1. **需求准确性 (requirement accuracy)**：Worker 的 findings 是否反映 spec 的真实意图？是否有理解偏差？
2. **任务完成度 (task completeness)**：spec 中的每条验收标准是否都被明确覆盖？有无遗漏？
3. **跨 agent 一致性 (cross-agent consistency)**：两个 worker 对同一任务的输出是否在方向、数据、结论上一致？冲突即 ESCALATE

输出结构（`review-verdict.schema.json`）：

```json
{
  "review_id": "rev-<worker>-<task>-<timestamp>",
  "spec_used": "specs/current-spec.md",
  "findings_reviewed": "findings/<file>.md",
  "dimensions": {
    "requirement_accuracy": { "score": "PASS|PARTIAL|FAIL", "evidence": "..." },
    "task_completeness": { "score": "PASS|PARTIAL|FAIL", "acceptance_criteria": [...] },
    "cross_agent_consistency": { "score": "PASS|CONFLICT|N/A", "conflict_detail": "..." }
  },
  "overall_verdict": "PASS | REDISPATCH | ESCALATE",
  "redispatch_instructions": "只在 REDISPATCH 时填，具体可执行",
  "escalation_reason": "只在 ESCALATE 时填"
}
```

## 审查维度（Codex Reviewer）

Codex 专注 Opus 可能漏掉的面：

1. **对抗测试**：spec 没明说但隐含的边界条件、异常路径
2. **事实核验**：findings 声称的数值、路径、命令是否真的存在/正确
3. **安全与副作用**：任何可能的不可逆操作、权限越界、秘密泄漏

输出结构（复用 codex-plugin-cc 的 `review-output.schema.json`）：

```json
{
  "verdict": "approve | needs-attention",
  "summary": "...",
  "findings": [
    {
      "severity": "critical|high|medium|low",
      "title": "...",
      "body": "...",
      "file": "findings/<file>.md",
      "line_start": 0,
      "line_end": 0,
      "confidence": 0.0,
      "recommendation": "..."
    }
  ],
  "next_steps": ["..."]
}
```

## 非目标 (Out of Scope)

以下显式**不做**，以保持本次升级聚焦：

- ❌ 不启用 `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`（留给未来）
- ❌ 不支持 Worker > 2（固定数量）
- ❌ Codex 不做代码修改，只做审查输出
- ❌ 不引入数据库/外部状态存储，保持 filesystem-only
- ❌ 不做 Web UI 监控面板（tail 窗格够用）
- ❌ 不替换现有 README 的工作流教学内容，只在架构章节加增量说明

## 风险与权衡

| 风险 | 影响 | 缓解 |
|------|------|------|
| Codex API 调用失败 / 超时 | 任务卡在 Opus PASS 后 | `codex-review.sh` 超时 120s，失败降级为 "Codex 不可用，任务以 Opus PASS 记录" 并写 logs |
| 6 窗格屏幕占用大 | 小屏设备体验差 | launch 脚本支持 `--layout compact`，合并部分日志窗格 |
| 半自动 Manager 依赖用户在线确认 | 批量任务需要人值守 | Manager 可选 `--auto-confirm` flag（高级用户）跳过确认 |
| Opus 和 Codex 审查维度重叠浪费 token | 双门冗余 | Codex prompt 明确"只看 Opus 可能漏的"，prompts 里互相指明分工 |
| Worker = 2 降低跨 agent 一致性样本 | 冲突检测弱 | 可选：同一 task 同时派给两个 worker 做 cross-check（而非分工） |

## 验收标准

实施完成的判定：

- [ ] `bash scripts/launch-team.sh ~/test-project specs/sample.md` 成功开 6 窗格
- [ ] `bash scripts/dispatch-manager.sh` 能让 Opus 读 spec 并打印任务列表
- [ ] 用户确认后任务自动出现在 `mailbox/worker-{1,2}/`
- [ ] Workers 完成任务后 `findings/` 产生 STATUS: COMPLETED 文件
- [ ] review-loop 日志显示 Opus 审查 verdict JSON
- [ ] Opus PASS 后 Codex 串行触发，日志显示 codex verdict JSON
- [ ] REDISPATCH 能正确回环到 Worker
- [ ] ESCALATE 能打印红色告警到终端
- [ ] `.claude/agents/*.md` 中四个 subagent 定义文件存在且通过 claude 解析
- [ ] setup-plugins.sh 能一次装齐 omc / codex-plugin-cc / superpowers

## 后续

本 spec 经用户确认后，下一步调用 `superpowers:writing-plans` 产出可执行的多步实施计划（分任务、分文件、分提交）。

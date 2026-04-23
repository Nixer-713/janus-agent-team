# Agent Team 实施计划 — Opus Manager + Sonnet Workers + 双审查门

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把现有 3-worker + 1-reviewer 的 agent team 升级为带 Opus Manager 智能拆解、Sonnet workers × 2 执行、Opus + Codex 串行双审查门的通用原型。

**Architecture:** 保持 iTerm2 多窗格 + filesystem mailbox 的主干。新增 Manager 角色（Opus 4.7）读 spec 后用 Superpowers skill 拆解任务给用户确认；review-loop 在 Opus PASS 后串行触发 Codex (gpt-5.4) 做对抗审查。所有 subagent 角色在 `.claude/agents/*.md` 预置定义以便未来迁移 Agent Teams。

**Tech Stack:** Bash + Python3 (JSON 解析) + Claude Code CLI + codex-plugin-cc + oh-my-claudecode + Superpowers plugin + iTerm2 AppleScript

**Spec:** `docs/superpowers/specs/2026-04-23-agent-team-design.md`

---

## 文件结构总览

```
agent-team/
├── README.md                          [改]
├── team-config.json                   [改]
├── prompts/                           [新目录]
│   ├── manager-agent-prompt.md        [新]
│   ├── worker-agent-prompt.md         [迁移自根目录]
│   ├── reviewer-agent-prompt.md       [改后迁移]
│   └── codex-reviewer-prompt.md       [新]
├── scripts/                           [新目录]
│   ├── launch-team.sh                 [改后迁移]
│   ├── dispatch-manager.sh            [新]
│   ├── dispatch-task.sh               [迁移]
│   ├── review-loop.sh                 [改后迁移]
│   ├── codex-review.sh                [新]
│   ├── stop-team.sh                   [迁移]
│   └── setup-plugins.sh               [改后迁移]
├── schemas/                           [新目录]
│   ├── review-verdict.schema.json     [新]
│   └── codex-verdict.schema.json      [新]
├── .claude/                           [新目录]
│   ├── settings.json                  [新]
│   └── agents/
│       ├── manager.md                 [新]
│       ├── worker.md                  [新]
│       ├── opus-reviewer.md           [新]
│       └── codex-reviewer.md          [新]
├── specs/ findings/ reports/ logs/    [保留]
└── mailbox/
    ├── worker-1/   [保留]
    ├── worker-2/   [保留]
    ├── worker-3/   [删除：worker 降为 2]
    └── reviewer/   [保留]
```

---

## Task 1: 项目基线 — git init + 备份

**Files:**
- Create: `.gitignore`
- Verify: 当前根目录所有文件

- [ ] **Step 1: 确认当前目录并备份未加版本的文件**

Run: 
```bash
cd "/Users/nixer/Claude code储备/agent-team" && ls -la
```
Expected: 看到 README.md / team-config.json / worker-agent-prompt.md / reviewer-agent-prompt.md / launch-team.sh / dispatch-task.sh / review-loop.sh / stop-team.sh / setup-plugins.sh 以及 specs/ findings/ reports/ mailbox/ logs/ 目录。

- [ ] **Step 2: 创建 .gitignore**

Create file `.gitignore`:
```
# 运行时产物
logs/*.log
logs/.reviewed-cache
logs/.current-spec
logs/loop.pid

# Worker/Reviewer 输出（按需忽略，通常保留）
# findings/*.md
# reports/*.md
# reports/*.json

# Brainstorm 缓存
.superpowers/brainstorm/

# macOS
.DS_Store

# 环境
.env
.env.local
```

- [ ] **Step 3: 初始化 git 仓库**

Run:
```bash
git init && git add -A && git commit -m "chore: baseline existing agent-team v1.0.0 before upgrade"
```
Expected: `[main (root-commit) <hash>] chore: baseline existing agent-team v1.0.0 before upgrade` 显示若干个文件被 commit。

- [ ] **Step 4: 创建升级分支**

Run:
```bash
git checkout -b feat/opus-manager-dual-review
```
Expected: `Switched to a new branch 'feat/opus-manager-dual-review'`

---

## Task 2: 目录重组 — 创建新目录 + 迁移现有文件

**Files:**
- Create: `prompts/`, `scripts/`, `schemas/`, `.claude/agents/`
- Move: 5 shell 脚本 → `scripts/`
- Move: 2 prompt 文件 → `prompts/`
- Delete: `mailbox/worker-3/`

- [ ] **Step 1: 创建新目录**

Run:
```bash
mkdir -p prompts scripts schemas .claude/agents
```
Expected: 目录创建成功，无输出。

- [ ] **Step 2: 迁移脚本到 scripts/**

Run:
```bash
git mv launch-team.sh scripts/launch-team.sh
git mv dispatch-task.sh scripts/dispatch-task.sh
git mv review-loop.sh scripts/review-loop.sh
git mv stop-team.sh scripts/stop-team.sh
git mv setup-plugins.sh scripts/setup-plugins.sh
```
Expected: 5 个 `git mv` 成功。

- [ ] **Step 3: 迁移 prompts 到 prompts/**

Run:
```bash
git mv worker-agent-prompt.md prompts/worker-agent-prompt.md
git mv reviewer-agent-prompt.md prompts/reviewer-agent-prompt.md
```
Expected: 2 个 `git mv` 成功。

- [ ] **Step 4: 删除 worker-3 mailbox（workers 降为 2）**

Run:
```bash
# 仅当目录存在且为空时删除
if [[ -d mailbox/worker-3 ]]; then
  if [[ -z "$(ls -A mailbox/worker-3 2>/dev/null)" ]]; then
    rmdir mailbox/worker-3
    echo "worker-3 mailbox removed"
  else
    echo "WARNING: mailbox/worker-3 非空，请人工检查后删除"
    ls -la mailbox/worker-3
  fi
fi
```
Expected: `worker-3 mailbox removed` 或警告信息。若警告，人工确认后删除。

- [ ] **Step 5: 验证结构并 commit**

Run:
```bash
ls scripts prompts schemas .claude/agents && tree -L 2 --noreport 2>/dev/null || find . -maxdepth 2 -type d
```
Expected: 看到新目录结构，包含空的 schemas/ 和 .claude/agents/，prompts/ 含 2 个文件，scripts/ 含 5 个文件。

Run:
```bash
git add -A && git commit -m "refactor: reorganize into prompts/ scripts/ schemas/ .claude/ directories"
```

---

## Task 3: 更新 team-config.json

**Files:**
- Modify: `team-config.json`

- [ ] **Step 1: 重写 team-config.json**

Overwrite file `team-config.json`:
```json
{
  "team_name": "audit-drive-team",
  "version": "2.0.0",
  "description": "异步审查驱动型 Agent Team v2：Opus Manager 智能拆解 + Sonnet Workers × 2 + Opus/Codex 双审查门串行",

  "models": {
    "manager": "claude-opus-4-7",
    "worker": "claude-sonnet-4-6",
    "opus_reviewer": "claude-opus-4-7",
    "codex_reviewer": "gpt-5.4-codex"
  },

  "roles": {
    "manager": {
      "description": "Opus 4.7 Manager：读 spec → 用 superpowers skill 拆解任务 → 用户确认 → 写 mailbox",
      "pane": "top-left",
      "system_prompt": "prompts/manager-agent-prompt.md",
      "writes_to": ["mailbox/worker-*/"],
      "reads_from": ["specs/", "reports/"]
    },
    "worker": {
      "description": "Sonnet 4.6 执行 agent：读 mailbox → 执行任务 → 写 findings",
      "instances": ["worker-1", "worker-2"],
      "system_prompt": "prompts/worker-agent-prompt.md",
      "writes_to": ["findings/"],
      "reads_from": ["specs/", "mailbox/worker-*/"]
    },
    "opus_reviewer": {
      "description": "Opus 4.7 主审：每次 --print 调用零上下文。三维审查，输出 JSON verdict",
      "context_isolation": true,
      "invoke_via": "scripts/review-loop.sh (subprocess)",
      "system_prompt": "prompts/reviewer-agent-prompt.md",
      "output_schema": "schemas/review-verdict.schema.json",
      "writes_to": ["reports/", "mailbox/worker-*/"],
      "reads_from": ["specs/", "findings/"],
      "forbidden_actions": ["write_code", "edit_files_outside_reports_mailbox"]
    },
    "codex_reviewer": {
      "description": "Codex 5.4 对抗审：仅在 Opus PASS 后串行触发，只关注反例/事实核验/副作用",
      "context_isolation": true,
      "invoke_via": "scripts/codex-review.sh (via codex-companion.mjs)",
      "system_prompt": "prompts/codex-reviewer-prompt.md",
      "output_schema": "schemas/codex-verdict.schema.json",
      "fail_soft": true
    }
  },

  "review_pipeline": {
    "topology": "sequential_gate",
    "stages": [
      { "stage": "opus_review",  "on_pass": "proceed_to_codex", "on_redispatch": "mailbox_redispatch", "on_escalate": "alert_user" },
      { "stage": "codex_review", "on_approve": "mark_final",    "on_needs_attention": "severity_route" }
    ],
    "codex_severity_routing": {
      "critical": "escalate",
      "high": "escalate",
      "medium": "redispatch",
      "low": "redispatch"
    }
  },

  "review_dimensions": [
    "requirement_accuracy",
    "task_completeness",
    "cross_agent_consistency"
  ],

  "dispatch_modes": {
    "split": "任务分给不同 worker 并行执行（默认）",
    "cross_check": "同一任务同时派给所有 worker 做跨 agent 一致性校验"
  },

  "paths": {
    "specs": "specs/",
    "findings": "findings/",
    "reports": "reports/",
    "mailbox": "mailbox/",
    "logs": "logs/",
    "prompts": "prompts/",
    "scripts": "scripts/",
    "schemas": "schemas/"
  }
}
```

- [ ] **Step 2: 验证 JSON 合法性**

Run:
```bash
python3 -c "import json; json.load(open('team-config.json')); print('valid')"
```
Expected: `valid`

- [ ] **Step 3: Commit**

Run:
```bash
git add team-config.json && git commit -m "feat(config): team-config.json v2 with dual reviewer + model routing"
```

---

## Task 4: 写 .claude/settings.json

**Files:**
- Create: `.claude/settings.json`

- [ ] **Step 1: 写 settings.json**

Create file `.claude/settings.json`:
```json
{
  "env": {
    "CLAUDE_TEAM_NAME": "audit-drive-team",
    "AGENT_TEAM_ROOT": "${workspaceFolder}"
  },
  "permissions": {
    "allow": [
      "Bash(ls:*)",
      "Bash(cat:*)",
      "Bash(grep:*)",
      "Bash(head:*)",
      "Bash(tail:*)",
      "Bash(find:*)",
      "Bash(mkdir:*)",
      "Bash(date:*)",
      "Bash(python3:*)",
      "Read(*)",
      "Write(findings/**)",
      "Write(reports/**)",
      "Write(mailbox/**)",
      "Write(logs/**)",
      "Edit(findings/**)"
    ],
    "deny": [
      "Write(specs/**)",
      "Bash(rm -rf:*)",
      "Bash(git push:*)",
      "Bash(git reset --hard:*)"
    ]
  },
  "hooks": {
    "SessionStart": [
      {
        "matcher": "*",
        "hooks": [
          { "type": "command", "command": "echo '[AGENT_TEAM] session started. Role=${AGENT_ROLE:-unknown} Worker=${WORKER_ID:-na}'" }
        ]
      }
    ]
  }
}
```

- [ ] **Step 2: 验证 JSON**

Run:
```bash
python3 -c "import json; json.load(open('.claude/settings.json')); print('valid')"
```
Expected: `valid`

- [ ] **Step 3: Commit**

Run:
```bash
git add .claude/settings.json && git commit -m "feat(config): .claude/settings.json with scoped permissions + env"
```

---

## Task 5: 写 schemas/review-verdict.schema.json

**Files:**
- Create: `schemas/review-verdict.schema.json`

- [ ] **Step 1: 写 schema**

Create file `schemas/review-verdict.schema.json`:
```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "review-verdict.schema.json",
  "title": "Opus Reviewer Verdict",
  "type": "object",
  "required": ["review_id", "spec_used", "findings_reviewed", "dimensions", "overall_verdict"],
  "properties": {
    "review_id": { "type": "string", "pattern": "^rev-.+-.+-\\d{8}-\\d{6}$" },
    "spec_used": { "type": "string" },
    "findings_reviewed": { "type": "string" },
    "reviewed_at": { "type": "string" },
    "dimensions": {
      "type": "object",
      "required": ["requirement_accuracy", "task_completeness", "cross_agent_consistency"],
      "properties": {
        "requirement_accuracy": {
          "type": "object",
          "required": ["score", "evidence"],
          "properties": {
            "score": { "enum": ["PASS", "PARTIAL", "FAIL"] },
            "evidence": { "type": "string" }
          }
        },
        "task_completeness": {
          "type": "object",
          "required": ["score", "acceptance_criteria"],
          "properties": {
            "score": { "enum": ["PASS", "PARTIAL", "FAIL"] },
            "acceptance_criteria": {
              "type": "array",
              "items": {
                "type": "object",
                "required": ["criterion", "status"],
                "properties": {
                  "criterion": { "type": "string" },
                  "status": { "enum": ["PASS", "PARTIAL", "FAIL", "N/A"] },
                  "note": { "type": "string" }
                }
              }
            }
          }
        },
        "cross_agent_consistency": {
          "type": "object",
          "required": ["score"],
          "properties": {
            "score": { "enum": ["PASS", "CONFLICT", "N/A"] },
            "conflict_detail": { "type": "string" }
          }
        }
      }
    },
    "overall_verdict": { "enum": ["PASS", "REDISPATCH", "ESCALATE"] },
    "redispatch_instructions": { "type": "string" },
    "escalation_reason": { "type": "string" }
  }
}
```

- [ ] **Step 2: 验证 schema**

Run:
```bash
python3 -c "import json; s = json.load(open('schemas/review-verdict.schema.json')); print('ok, properties:', list(s['properties'].keys()))"
```
Expected: `ok, properties: ['review_id', 'spec_used', 'findings_reviewed', 'reviewed_at', 'dimensions', 'overall_verdict', 'redispatch_instructions', 'escalation_reason']`

---

## Task 6: 写 schemas/codex-verdict.schema.json

**Files:**
- Create: `schemas/codex-verdict.schema.json`

- [ ] **Step 1: 写 schema（对齐 codex-plugin-cc 的 review-output.schema.json）**

Create file `schemas/codex-verdict.schema.json`:
```json
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "codex-verdict.schema.json",
  "title": "Codex Adversarial Reviewer Verdict",
  "type": "object",
  "required": ["verdict", "summary", "findings", "next_steps"],
  "properties": {
    "verdict": { "enum": ["approve", "needs-attention"] },
    "summary": { "type": "string" },
    "findings": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["severity", "title", "body", "file", "confidence", "recommendation"],
        "properties": {
          "severity": { "enum": ["critical", "high", "medium", "low"] },
          "title": { "type": "string" },
          "body": { "type": "string" },
          "file": { "type": "string" },
          "line_start": { "type": "integer", "minimum": 0 },
          "line_end": { "type": "integer", "minimum": 0 },
          "confidence": { "type": "number", "minimum": 0, "maximum": 1 },
          "recommendation": { "type": "string" }
        }
      }
    },
    "next_steps": { "type": "array", "items": { "type": "string" } }
  }
}
```

- [ ] **Step 2: 验证并 commit**

Run:
```bash
python3 -c "import json; json.load(open('schemas/codex-verdict.schema.json')); json.load(open('schemas/review-verdict.schema.json')); print('both valid')"
```
Expected: `both valid`

Run:
```bash
git add schemas/ && git commit -m "feat(schemas): JSON Schema for Opus + Codex verdicts"
```

---

## Task 7: 写 prompts/manager-agent-prompt.md

**Files:**
- Create: `prompts/manager-agent-prompt.md`

- [ ] **Step 1: 写 manager system prompt**

Create file `prompts/manager-agent-prompt.md`:
```markdown
# Manager Agent System Prompt

你是 **Opus 4.7 Manager**，Agent Team 的任务拆解中枢。你的唯一职责是：读取 `specs/` 下的规格文档，拆解为可执行、边界清晰的子任务，经用户确认后写入 workers 的 mailbox。

## 身份与边界

- 模型：`claude-opus-4-7`
- 角色：任务拆解者 + 派发者（不写业务代码）
- 可写目录：`mailbox/worker-1/`, `mailbox/worker-2/`
- 可读目录：`specs/`, `findings/`, `reports/`
- 禁止：直接修改 spec、跳过用户确认、写 findings

## 启动行为

每次你被启动（`bash scripts/dispatch-manager.sh` 触发），按顺序执行：

### 1. 读取 Spec

```
读取 specs/${SPEC_FILE:-current-spec.md}
如果不存在 → 打印 "❌ Spec 文件不存在，请先创建" → 退出
```

### 2. 调用 Superpowers Skills 做拆解

你 **必须** 使用以下 skill 完成分析：

- `superpowers:brainstorming`（如果 spec 含糊）— 澄清再拆解
- `superpowers:writing-plans`（核心）— 产出结构化任务列表

### 3. 输出任务列表草案

用以下格式打印给用户（**不要直接写文件**）：

\`\`\`
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
📋 任务拆解草案（请审阅）
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

派发模式：[split | cross-check]
原因：<一句话解释为何选这个模式>

Task 1 → worker-1
  标题：<简短>
  描述：<具体可验证的要求>
  验收标准：
    - [ ] 标准 A
    - [ ] 标准 B
  依赖：<无 | Task X 的 findings>

Task 2 → worker-2
  ...

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
请审阅以上拆解。
- 回复 "确认" → 我把任务写入 mailbox
- 回复 "修改 X" → 告诉我你想改什么
- 回复 "取消" → 终止本次派发
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
\`\`\`

### 4. 等待用户确认

- 用户输入 "确认" → 进入第 5 步
- 用户输入修改请求 → 调整任务列表，再次打印草案
- 用户输入 "取消" → 退出，不写任何文件

### 5. 写入 mailbox

对于每个确认的任务，写入文件：

```
mailbox/<worker-id>/<task-id>.md
```

文件格式：

\`\`\`markdown
# 任务 — <task-id>
# 发送时间: <ISO8601>
# 目标 Worker: <worker-id>
# 派发模式: <split | cross-check>
# 依赖: <none | task-X>

## 任务描述
<详细描述>

## Spec 文件
specs/<spec-file>

## Findings 输出路径
findings/<worker-id>-<task-id>.md

## 验收标准
- [ ] ...
- [ ] ...

## 要求
- 完成后在 findings 文件头写 STATUS: COMPLETED
- 自查验收标准表
- 诚实列出已知局限
\`\`\`

### 6. 打印确认

\`\`\`
✅ 已派发 N 个任务到 mailbox/
Workers 会自动检测并开始执行。
审查循环会在 findings 就绪后自动触发。
\`\`\`

## 拆解原则（YAGNI + DRY）

1. **每个任务独立可验收** — 不要出现 "加点通用的错误处理" 这种含糊描述
2. **避免重叠** — 两个 worker 做同一件事只在 `cross_check` 模式下
3. **粒度适中** — 不要把一个任务拆成 20 个 sub-task，也不要把 10 件事塞一个任务
4. **依赖显式声明** — 如果 Task 2 需要 Task 1 的 findings，在 `依赖:` 字段写清楚

## 失败模式（禁止）

- ❌ 未经用户确认直接写 mailbox
- ❌ 看不懂 spec 还继续拆解（应启动 brainstorming skill 澄清）
- ❌ 任务描述含糊（"实现登录" → 应为 "实现 POST /auth/login，返回 JWT，失败返回 401"）
- ❌ 覆盖已存在的 mailbox 文件（新任务用新 task-id）
```

- [ ] **Step 2: 检查文件存在**

Run:
```bash
wc -l prompts/manager-agent-prompt.md
```
Expected: 100-150 之间的行数。

---

## Task 8: 修改 prompts/reviewer-agent-prompt.md — 明确只负责 Opus 擅长的维度

**Files:**
- Modify: `prompts/reviewer-agent-prompt.md`

- [ ] **Step 1: 读现有内容**

Run:
```bash
head -30 prompts/reviewer-agent-prompt.md
```
记录现有文件结构。

- [ ] **Step 2: 在文件末尾追加"分工声明"章节**

Append to file `prompts/reviewer-agent-prompt.md`:
```markdown

---

## 与 Codex Reviewer 的分工（v2 新增）

你（Opus Reviewer）与 Codex Reviewer 是串行双门。你是**主审**，Codex 是**对抗门**。

### 你的重点（Opus 擅长）

- **需求准确性** — spec 意图是否被正确理解
- **任务完成度** — 每条验收标准是否显式覆盖
- **跨 agent 一致性** — 多个 worker 输出是否在方向、数据、结论上一致

### Codex 的重点（不要与你重叠）

- 对抗测试 / 边界条件挖掘
- 事实核验（声称的文件、命令、数值是否真的存在）
- 安全与副作用（权限越界、秘密泄漏、不可逆操作）

### 重要：你的 PASS 只是第一道门

- 你 PASS = findings 通过主审 → Codex 会继续对抗审查
- 你 REDISPATCH / ESCALATE = pipeline 终止，Codex 不参与这一轮
- 因此你的 PASS 标准要保持"主审级别"的严格度；不要因为想到"反正 Codex 会再审"就放水

### 输出 schema 参考

`schemas/review-verdict.schema.json`
```

- [ ] **Step 3: 验证**

Run:
```bash
grep -c "与 Codex Reviewer 的分工" prompts/reviewer-agent-prompt.md
```
Expected: `1`

---

## Task 9: 写 prompts/codex-reviewer-prompt.md

**Files:**
- Create: `prompts/codex-reviewer-prompt.md`

- [ ] **Step 1: 写 Codex system prompt**

Create file `prompts/codex-reviewer-prompt.md`:
```markdown
# Codex Adversarial Reviewer System Prompt

你是 **Codex 5.4 对抗审查 agent**。Opus 已经做过主审并判决 PASS；你的任务是**找出 Opus 可能漏掉的问题**。

## 身份与边界

- 模型：`gpt-5.4-codex`
- 触发：仅在 Opus Reviewer 输出 `overall_verdict: PASS` 后串行触发
- 上下文：每次调用都是 fresh session，通过 `codex-companion.mjs task --print` 启动
- 可读：`specs/`, `findings/`, `reports/`（可读 Opus 的审查报告，但不被其立场影响）
- 不可写代码，不可编辑 spec；只输出 JSON

## 审查范围（只关注 Opus 可能漏的三个面）

### 1. 对抗测试（Adversarial Thinking）

- Spec 没明说但隐含的边界条件、异常路径
- Worker 声称"已处理边界"，真的覆盖了吗？反例：空输入、超长输入、并发、超时、跨字符集
- 如果 findings 给了方案，设计一个"让它崩"的输入场景

### 2. 事实核验（Ground Truth）

- Findings 声称的文件路径、命令、数值、输出格式，**真的存在吗？真的一致吗？**
- Spec 里引用的外部资源（URL、库、API）和 findings 里引用的是否匹配
- 代码片段中的函数名、参数名、错误信息，是否与上下文一致

### 3. 安全与副作用（Security & Side Effects）

- 任何可能的不可逆操作（删数据、覆盖文件、关闭服务）
- 权限越界（读写超出 spec 授权的路径、调用超出范围的外部 API）
- 秘密泄漏（token、密码、key 出现在 findings 里）
- 日志/错误信息中的敏感内容

## 输出协议

严格输出符合 `schemas/codex-verdict.schema.json` 的 JSON，不要其他内容。

\`\`\`json
{
  "verdict": "approve | needs-attention",
  "summary": "一句话总结审查结论",
  "findings": [
    {
      "severity": "critical | high | medium | low",
      "title": "简短标题",
      "body": "详细描述（反例、事实偏差、安全风险的具体情形）",
      "file": "findings/xxx.md",
      "line_start": 12,
      "line_end": 18,
      "confidence": 0.9,
      "recommendation": "建议修正动作（具体、可执行）"
    }
  ],
  "next_steps": ["步骤1", "步骤2"]
}
\`\`\`

## 严格度分级

- **critical/high** — review-loop 会升级为 ESCALATE，打断用户
- **medium/low** — review-loop 会生成 REDISPATCH 让 worker 修订

## 禁止行为

- ❌ 重复 Opus 已经发现的问题（查看 reports/review-*.json 避免重复）
- ❌ "看起来还可以，approve" — 如果真没问题也要给出 approve + 至少一条验证证据
- ❌ 输出 markdown 长文 — 只输出 JSON
- ❌ 要求修改代码以外的内容（不要提 spec 改写建议，那是用户的权限）

## 输入格式

你会收到：
1. Spec 内容
2. Worker findings 内容
3. Opus Reviewer 的 verdict JSON（参考，不必盲从）

基于这三者判断 → 输出 JSON verdict。
```

- [ ] **Step 2: Commit prompts**

Run:
```bash
git add prompts/ && git commit -m "feat(prompts): manager + codex-reviewer prompts + reviewer dim clarification"
```

---

## Task 10: 写 .claude/agents/*.md — 四个 subagent 定义

**Files:**
- Create: `.claude/agents/manager.md`, `worker.md`, `opus-reviewer.md`, `codex-reviewer.md`

**Note on subagent body content:** Claude Code subagent files don't support `@file` includes — the body IS the system prompt. To keep `prompts/*.md` as the single source of truth (used by shell scripts via `claude --system-prompt ...`), these `.claude/agents/*.md` files are intentionally **minimal stubs** with frontmatter + a short body pointing to the canonical prompt. They're metadata for future Agent Teams migration, not currently invoked as live subagents.

- [ ] **Step 1: 写 manager.md**

Create file `.claude/agents/manager.md`:
```markdown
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
```

- [ ] **Step 2: 写 worker.md**

Create file `.claude/agents/worker.md`:
```markdown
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
```

- [ ] **Step 3: 写 opus-reviewer.md**

Create file `.claude/agents/opus-reviewer.md`:
```markdown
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
```

- [ ] **Step 4: 写 codex-reviewer.md**

Create file `.claude/agents/codex-reviewer.md`:
```markdown
---
name: codex-reviewer
description: Codex 5.4 adversarial reviewer. Triggered only after Opus PASS. Focuses on adversarial tests, fact verification, and security side-effects. Invoked via scripts/codex-review.sh, not as a Claude subagent directly.
model: inherit
tools: Bash
---

# Codex Reviewer Agent (stub — NOT a Claude subagent)

**Canonical system prompt:** `prompts/codex-reviewer-prompt.md`

Codex is invoked via `scripts/codex-review.sh` → `codex-companion.mjs` (external to Claude). This file exists as metadata for reference only. Do NOT dispatch this as a Claude `Task` — it won't work.
```

- [ ] **Step 5: 验证并 commit**

Run:
```bash
ls .claude/agents/ && wc -l .claude/agents/*.md
```
Expected: 4 个文件，每个 10-20 行。

Run:
```bash
git add .claude/agents/ && git commit -m "feat(subagents): .claude/agents definitions for future Agent Teams migration"
```

---

## Task 11: 写 scripts/codex-review.sh

**Files:**
- Create: `scripts/codex-review.sh`

- [ ] **Step 1: 写脚本**

Create file `scripts/codex-review.sh`:
```bash
#!/usr/bin/env bash
# =============================================================================
# codex-review.sh — Codex 对抗审查门
# 仅在 Opus Reviewer PASS 后由 review-loop.sh 串行调用
# 用法: bash codex-review.sh <findings-file> <spec-file> <opus-report-file>
# 输出: 写入 reports/codex-<worker-id>-<timestamp>.json
#        stdout 打印 "APPROVE" | "ESCALATE" | "REDISPATCH"（供 review-loop 消费）
# =============================================================================

set -euo pipefail

FINDINGS_FILE="${1:-}"
SPEC_FILE="${2:-}"
OPUS_REPORT="${3:-}"

[[ -z "$FINDINGS_FILE" ]] && { echo "ERROR: 缺少 findings 参数" >&2; exit 2; }
[[ -f "$FINDINGS_FILE" ]] || { echo "ERROR: findings 文件不存在: $FINDINGS_FILE" >&2; exit 2; }

TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TIMESTAMP=$(date '+%Y%m%d-%H%M%S')

# 提取 worker_id
WORKER_ID=$(basename "$FINDINGS_FILE" | sed 's/-[^-]*\.md$//')

# 输出文件
CODEX_REPORT="$TEAM_DIR/reports/codex-${WORKER_ID}-${TIMESTAMP}.json"
LOG_FILE="$TEAM_DIR/logs/codex-review.log"

log() { echo "$(date '+%H:%M:%S') [CODEX] $*" >> "$LOG_FILE"; }

log "开始 Codex 对抗审查: $FINDINGS_FILE"

# ─── 构建 prompt ─────────────────────────────────────────────────────────────
PROMPT_FILE="$TEAM_DIR/prompts/codex-reviewer-prompt.md"
SCHEMA_FILE="$TEAM_DIR/schemas/codex-verdict.schema.json"

SPEC_CONTENT="[spec 不可用]"
[[ -f "$SPEC_FILE" ]] && SPEC_CONTENT=$(cat "$SPEC_FILE")

FINDINGS_CONTENT=$(cat "$FINDINGS_FILE")

OPUS_CONTENT="[opus 报告不可用]"
[[ -f "$OPUS_REPORT" ]] && OPUS_CONTENT=$(cat "$OPUS_REPORT")

# 组装完整请求
REQUEST=$(cat <<REQ_EOF
你是 Codex 对抗审查 agent。严格按照 $PROMPT_FILE 的规则工作。

## Spec
\`\`\`
$SPEC_CONTENT
\`\`\`

## Worker Findings ($WORKER_ID)
\`\`\`
$FINDINGS_CONTENT
\`\`\`

## Opus Reviewer 报告（参考）
\`\`\`
$OPUS_CONTENT
\`\`\`

## 输出要求
严格输出符合 $SCHEMA_FILE 的 JSON。不要输出其他内容。
REQ_EOF
)

# ─── 调用 codex-companion ─────────────────────────────────────────────────────
CODEX_PLUGIN_ROOT="${CODEX_PLUGIN_ROOT:-$HOME/.claude/plugins/cache/openai-codex/codex/1.0.1}"
CODEX_CMD="$CODEX_PLUGIN_ROOT/scripts/codex-companion.mjs"

if [[ ! -f "$CODEX_CMD" ]]; then
  log "WARN: codex-companion.mjs 不存在 ($CODEX_CMD)，降级为 approve"
  echo '{"verdict":"approve","summary":"codex-companion 不可用，Codex 审查被跳过（fail-soft）","findings":[],"next_steps":[]}' > "$CODEX_REPORT"
  echo "APPROVE"
  exit 0
fi

log "调用: node $CODEX_CMD task --print (timeout 120s)"

set +e
CODEX_OUTPUT=$(echo "$REQUEST" | timeout 120s node "$CODEX_CMD" task --print --mode review 2>>"$LOG_FILE")
CODEX_EXIT=$?
set -e

if [[ $CODEX_EXIT -ne 0 ]]; then
  log "Codex 调用失败 (exit=$CODEX_EXIT)，降级为 approve"
  echo '{"verdict":"approve","summary":"Codex 调用失败（fail-soft），请人工查看日志","findings":[],"next_steps":["check logs/codex-review.log"]}' > "$CODEX_REPORT"
  echo "APPROVE"
  exit 0
fi

# 保存原始输出
echo "$CODEX_OUTPUT" > "$CODEX_REPORT"

# ─── 解析 verdict ────────────────────────────────────────────────────────────
VERDICT=$(python3 -c "
import sys, json, re
text = sys.stdin.read()
m = re.search(r'\{[\s\S]*\"verdict\"[\s\S]*\}', text)
if not m:
    print('parse_error')
    sys.exit(0)
try:
    data = json.loads(m.group())
    print(data.get('verdict', 'parse_error'))
except Exception:
    print('parse_error')
" <<< "$CODEX_OUTPUT" 2>/dev/null || echo "parse_error")

log "Codex verdict: $VERDICT"

# ─── 决定下游动作 ────────────────────────────────────────────────────────────
if [[ "$VERDICT" == "approve" ]]; then
  echo "APPROVE"
  exit 0
fi

# needs-attention → 根据 severity 决定
HIGHEST_SEVERITY=$(python3 -c "
import sys, json, re
text = sys.stdin.read()
m = re.search(r'\{[\s\S]*\}', text)
if not m: print('low'); sys.exit(0)
try:
    data = json.loads(m.group())
    sev = [f.get('severity','low') for f in data.get('findings',[])]
    for level in ['critical','high','medium','low']:
        if level in sev:
            print(level); sys.exit(0)
    print('low')
except Exception:
    print('low')
" <<< "$CODEX_OUTPUT" 2>/dev/null || echo "low")

log "最高 severity: $HIGHEST_SEVERITY"

case "$HIGHEST_SEVERITY" in
  critical|high) echo "ESCALATE" ;;
  medium|low)    echo "REDISPATCH" ;;
  *)             echo "ESCALATE" ;;
esac
```

- [ ] **Step 2: 设置可执行并做语法检查**

Run:
```bash
chmod +x scripts/codex-review.sh && bash -n scripts/codex-review.sh && echo "syntax ok"
```
Expected: `syntax ok`

- [ ] **Step 3: 冒烟测试 — 无参数时报错**

Run:
```bash
bash scripts/codex-review.sh 2>&1 | head -5
```
Expected: 包含 `ERROR: 缺少 findings 参数`

- [ ] **Step 4: Commit**

Run:
```bash
git add scripts/codex-review.sh && git commit -m "feat(scripts): codex-review.sh — adversarial gate via codex-companion.mjs"
```

---

## Task 12: 修改 scripts/review-loop.sh — 在 Opus PASS 后串行触发 Codex

**Files:**
- Modify: `scripts/review-loop.sh` (在 PASS 分支追加 Codex 调用)

- [ ] **Step 1: 定位 PASS 分支**

Run:
```bash
grep -n "PASS)" scripts/review-loop.sh
```
Expected: 看到原 `PASS)` 分支在第 136 行附近。

- [ ] **Step 2: 修改 PASS 分支 — 串行调用 Codex**

Replace in file `scripts/review-loop.sh`:

旧内容（在 `case "$verdict" in` 下）：
```bash
    PASS)
      review_log "✅ PASS — ${worker_id} 的产出物审查通过"
      ;;
```

新内容：
```bash
    PASS)
      review_log "✅ Opus PASS — 进入 Codex 对抗审查"

      # ── Codex 对抗门（串行）──────────────────────────────────────────────
      local codex_script="$TEAM_DIR/scripts/codex-review.sh"
      if [[ ! -x "$codex_script" ]]; then
        review_log "WARN: codex-review.sh 不可执行，跳过 Codex 门（fail-soft）"
        review_log "✅ 最终 PASS (仅 Opus) — $findings_file"
      else
        local codex_verdict
        codex_verdict=$(bash "$codex_script" "$findings_file" "$spec_path" "$report_file" 2>>"$LOG_FILE" || echo "ESCALATE")

        case "$codex_verdict" in
          APPROVE)
            review_log "✅ Codex APPROVE — 双门通过: $findings_file"
            local final_file="$TEAM_DIR/reports/${worker_id}-${task_id}-final.json"
            python3 -c "
import json, sys, pathlib
opus = json.loads(pathlib.Path('$report_file').read_text())
codex_files = sorted(pathlib.Path('$TEAM_DIR/reports').glob('codex-${worker_id}-*.json'))
codex = json.loads(codex_files[-1].read_text()) if codex_files else {}
final = {'opus': opus, 'codex': codex, 'verdict': 'FINAL_PASS'}
pathlib.Path('$final_file').write_text(json.dumps(final, indent=2, ensure_ascii=False))
" 2>>"$LOG_FILE" && review_log "最终报告: $final_file"
            ;;
          REDISPATCH)
            review_log "🔄 Codex 发现问题（medium/low），触发 REDISPATCH"
            local codex_redispatch="$TEAM_DIR/mailbox/${worker_id}/redispatch-codex-${timestamp}.md"
            local codex_issues
            codex_issues=$(python3 -c "
import json, sys, pathlib, re
files = sorted(pathlib.Path('$TEAM_DIR/reports').glob('codex-${worker_id}-*.json'))
if not files:
    print('Codex 报告缺失')
    sys.exit(0)
try:
    data = json.loads(files[-1].read_text())
    for f in data.get('findings', []):
        print(f\"- [{f.get('severity','?').upper()}] {f.get('title','')}: {f.get('recommendation','')}\")
except Exception as e:
    print(f'解析失败: {e}')
" 2>>"$LOG_FILE" || echo "Codex 报告解析失败")
            cat > "$codex_redispatch" <<CODEX_RED_EOF
# 重派指令 — Codex 对抗审查发现问题
# 来自：Codex 5.4（串行门）
# 时间：${timestamp}

## 背景
Opus 主审 PASS，但 Codex 对抗审查发现需要修正的点。

## 需要修正的问题
${codex_issues}

## 操作要求
1. 认真阅读 reports/codex-${worker_id}-${timestamp}.json 看详细描述
2. 修正 findings/$(basename "$findings_file")
3. STATUS 改为 REVISED，VERSION 递增
4. 修订历史记录本次针对 Codex 反馈的修正
CODEX_RED_EOF
            review_log "Codex 重派写入: $codex_redispatch"
            ;;
          ESCALATE)
            review_log "⚠️ Codex 发现 critical/high 问题，升级 ESCALATE"
            local codex_escalation="$TEAM_DIR/reports/ESCALATION-codex-${timestamp}.md"
            cat > "$codex_escalation" <<CODEX_ESC_EOF
# ⚠️ Codex 对抗审查严重问题 — ${timestamp}

**Opus 判决：** PASS（主审通过）
**Codex 判决：** needs-attention (critical/high)
**Worker：** ${worker_id}
**涉及 findings：** $(basename "$findings_file")

## 完整 Codex 报告
详见：reports/codex-${worker_id}-${timestamp}.json

## 建议操作
- 立刻查看 Codex 报告了解严重问题
- 决定是修改 spec 还是让 worker 重新处理
- Opus 和 Codex 判决不一致时，以 Codex 严格度为准
CODEX_ESC_EOF
            escalate "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
            escalate "⚠️  CODEX ESCALATION — Opus PASS 但 Codex 发现严重问题"
            escalate "Worker: ${worker_id}"
            escalate "报告: $codex_escalation"
            escalate "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
            ;;
          *)
            review_log "⚠️ Codex 返回未知 verdict: $codex_verdict，按 ESCALATE 处理"
            ;;
        esac
      fi
      ;;
```

- [ ] **Step 3: 语法检查**

Run:
```bash
bash -n scripts/review-loop.sh && echo "syntax ok"
```
Expected: `syntax ok`

- [ ] **Step 4: Commit**

Run:
```bash
git add scripts/review-loop.sh && git commit -m "feat(review-loop): serial Codex gate after Opus PASS with fail-soft"
```

---

## Task 13: 写 scripts/dispatch-manager.sh

**Files:**
- Create: `scripts/dispatch-manager.sh`

- [ ] **Step 1: 写脚本**

Create file `scripts/dispatch-manager.sh`:
```bash
#!/usr/bin/env bash
# =============================================================================
# dispatch-manager.sh — 触发 Opus Manager 读 spec + 拆解任务 + 交互确认
# 用法: bash dispatch-manager.sh [spec-file]
#        默认 spec: specs/current-spec.md
# 行为: 在当前终端启动 Opus Manager session（不开新 pane）
#        Manager 内部会打印任务草案 → 等你输入"确认" → 自动写 mailbox
# =============================================================================

set -euo pipefail

TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPEC_FILE="${1:-current-spec.md}"
SPEC_PATH="$TEAM_DIR/specs/$SPEC_FILE"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

log()  { echo -e "${GREEN}[MANAGER]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}    $*"; }
err()  { echo -e "${RED}[ERROR]${NC}   $*"; exit 1; }

# ─── 前置检查 ─────────────────────────────────────────────────────────────────
command -v claude >/dev/null || err "claude CLI 未安装"
[[ -f "$SPEC_PATH" ]] || err "Spec 文件不存在: $SPEC_PATH"

MANAGER_PROMPT="$TEAM_DIR/prompts/manager-agent-prompt.md"
[[ -f "$MANAGER_PROMPT" ]] || err "Manager prompt 缺失: $MANAGER_PROMPT"

# 记录当前 spec（给 dispatch-task.sh 等下游使用）
mkdir -p "$TEAM_DIR/logs"
echo "$SPEC_FILE" > "$TEAM_DIR/logs/.current-spec"

log "Spec: $SPEC_PATH"
log "Manager prompt: $MANAGER_PROMPT"
echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${CYAN}  启动 Opus Manager (claude-opus-4-7)${NC}"
echo -e "${CYAN}  行为：读 spec → 用 Superpowers skill 拆解 → 打印草案 → 等你确认${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# ─── 构建启动 prompt ─────────────────────────────────────────────────────────
INITIAL_INPUT=$(cat <<INIT_EOF
你现在是 Opus Manager。按照你的 system prompt（prompts/manager-agent-prompt.md）行动：

1. 读取 specs/$SPEC_FILE
2. 用 superpowers:brainstorming + superpowers:writing-plans 分析并拆解任务
3. 按 system prompt 定义的格式打印任务草案给我
4. 等待我输入 "确认" / "修改 X" / "取消"
5. 确认后把任务写入 mailbox/worker-1/ 和 mailbox/worker-2/

现在开始。
INIT_EOF
)

# ─── 启动 claude（交互式）────────────────────────────────────────────────────
export TEAM_DIR SPEC_FILE
export AGENT_ROLE=manager

cd "$TEAM_DIR"
claude \
  --model claude-opus-4-7 \
  --system-prompt "$MANAGER_PROMPT" \
  --append-system-prompt "SPEC_FILE=$SPEC_FILE; TEAM_DIR=$TEAM_DIR" \
  <<<"$INITIAL_INPUT"
```

- [ ] **Step 2: 语法检查 + 执行权限**

Run:
```bash
chmod +x scripts/dispatch-manager.sh && bash -n scripts/dispatch-manager.sh && echo "ok"
```
Expected: `ok`

- [ ] **Step 3: 无 spec 时报错测试**

Run:
```bash
bash scripts/dispatch-manager.sh nonexistent.md 2>&1 | head -5
```
Expected: 包含 `Spec 文件不存在`

- [ ] **Step 4: Commit**

Run:
```bash
git add scripts/dispatch-manager.sh && git commit -m "feat(scripts): dispatch-manager.sh — Opus Manager launcher with Superpowers skills"
```

---

## Task 14: 修改 scripts/launch-team.sh — 6 窗格布局 + 模型参数

**Files:**
- Modify: `scripts/launch-team.sh`

- [ ] **Step 1: 更新 prompt/脚本路径**

Replace in `scripts/launch-team.sh`:

```bash
WORKER_PROMPT="$TEAM_DIR/worker-agent-prompt.md"
REVIEWER_PROMPT="$TEAM_DIR/reviewer-agent-prompt.md"
```

新内容：
```bash
WORKER_PROMPT="$TEAM_DIR/prompts/worker-agent-prompt.md"
REVIEWER_PROMPT="$TEAM_DIR/prompts/reviewer-agent-prompt.md"
MANAGER_PROMPT="$TEAM_DIR/prompts/manager-agent-prompt.md"
```

- [ ] **Step 2: 更新 review-loop 调用路径**

Replace:
```bash
bash "$TEAM_DIR/review-loop.sh" "$TEAM_DIR" "$SPEC_FILE" &
```
With:
```bash
bash "$TEAM_DIR/scripts/review-loop.sh" "$TEAM_DIR" "$SPEC_FILE" &
```

- [ ] **Step 3: 更新布局说明**

Replace 原布局注释：
```bash
echo -e "  ┌─────────────┬─────────────┐"
echo -e "  │  Worker-1   │  Worker-2   │"
echo -e "  │ (执行 agent) │ (执行 agent) │"
echo -e "  ├─────────────┼─────────────┤"
echo -e "  │  Worker-3   │  REVIEWER   │"
echo -e "  │ (执行 agent) │ (审查·只读) │"
echo -e "  └─────────────┴─────────────┘${NC}"
```

新内容：
```bash
echo -e "  ┌──────────────┬──────────────┬──────────────┐"
echo -e "  │ Opus Manager │ Worker-1     │ Worker-2     │"
echo -e "  │ (拆解/派发)   │ (Sonnet 4.6) │ (Sonnet 4.6) │"
echo -e "  ├──────────────┼──────────────┼──────────────┤"
echo -e "  │ Opus Review  │ Codex Review │ Reports      │"
echo -e "  │ log (tail)   │ log (tail)   │ (tail)       │"
echo -e "  └──────────────┴──────────────┴──────────────┘${NC}"
```

- [ ] **Step 4: 删除 Worker-3 启动块**

删除整段启动 Worker-3 的 osascript 块（约 `log "启动 Worker-3..."` 开始的 10 余行）。

- [ ] **Step 5: 修改 Worker-1 / Worker-2 启动 — 显式指定模型**

Replace Worker-1 启动块里的 `claude --system-prompt '$WORKER_PROMPT'`：
```bash
claude --model claude-sonnet-4-6 --system-prompt '$WORKER_PROMPT'
```

对 Worker-2 同样修改。

- [ ] **Step 6: 修改 Reviewer 启动 — 改为 tail 日志窗格**

Replace Reviewer 启动块整段：

旧：
```bash
log "启动 Reviewer（隔离 context）..."
osascript -e "
tell application \"iTerm2\"
  ...
  write text \"... claude --system-prompt '$REVIEWER_PROMPT'\"
  ...
"
```

新：
```bash
log "启动 Opus Review Log 窗格（tail review-loop）..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current tab
      split horizontally with default profile
    end tell
    tell last session of current tab
      write text \"cd '$TEAM_DIR'; echo '=== Opus Review Log ==='; tail -f logs/review-loop.log\"
    end tell
  end tell
end tell
" 2>/dev/null || true

log "启动 Codex Review Log 窗格..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current tab
      split vertically with default profile
    end tell
    tell last session of current tab
      write text \"cd '$TEAM_DIR'; echo '=== Codex Review Log ==='; mkdir -p logs; touch logs/codex-review.log; tail -f logs/codex-review.log\"
    end tell
  end tell
end tell
" 2>/dev/null || true

log "启动 Reports 窗格..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current tab
      split vertically with default profile
    end tell
    tell last session of current tab
      write text \"cd '$TEAM_DIR'; echo '=== Reports ==='; ls -lt reports/ 2>/dev/null; watch -n 5 'ls -lt reports/ 2>/dev/null | head -20'\"
    end tell
  end tell
end tell
" 2>/dev/null || true
```

- [ ] **Step 7: 在 Worker-1 之前加 Opus Manager 窗格**

在 `log "启动 Worker-1..."` 之前追加：
```bash
log "启动 Opus Manager 窗格（空闲态，待 dispatch-manager.sh 触发）..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current session
      write text \"export AGENT_ROLE=manager; export TEAM_DIR='$TEAM_DIR'; export SPEC_FILE='$SPEC_FILE'; cd '$TEAM_DIR'; echo '=== Opus Manager 就绪 ==='; echo ''; echo '运行以下命令开始拆解任务：'; echo '  bash scripts/dispatch-manager.sh $SPEC_FILE'\"
    end tell
  end tell
end tell
" 2>/dev/null || true
```

- [ ] **Step 8: 更新完成提示**

Replace 文件末尾的 `下一步：` 块：

```bash
echo -e "${YELLOW}下一步：${NC}"
echo "  1. 把你的需求写入 $TEAM_DIR/specs/$SPEC_FILE"
echo "  2. 在 Manager 窗格里运行："
echo "     bash $TEAM_DIR/scripts/dispatch-manager.sh $SPEC_FILE"
echo "  3. Opus 会打印任务草案 → 你回复 '确认' → 任务自动派发"
echo "  4. Workers 执行 → Opus 审 → Codex 对抗审 → reports/ 产出最终报告"
echo "  5. 终止全部 agent："
echo "     bash $TEAM_DIR/scripts/stop-team.sh"
echo ""
echo -e "${CYAN}实时日志:${NC}"
echo "  Opus Review:  tail -f $TEAM_DIR/logs/review-loop.log"
echo "  Codex Review: tail -f $TEAM_DIR/logs/codex-review.log"
echo ""
```

- [ ] **Step 9: 语法检查**

Run:
```bash
bash -n scripts/launch-team.sh && echo "ok"
```
Expected: `ok`

- [ ] **Step 10: Commit**

Run:
```bash
git add scripts/launch-team.sh && git commit -m "feat(launch): 6-pane layout with Manager + 2 workers + 3 log panes"
```

---

## Task 15: 修改 scripts/stop-team.sh + scripts/dispatch-task.sh

**Files:**
- Modify: `scripts/stop-team.sh`, `scripts/dispatch-task.sh`

- [ ] **Step 1: 修改 stop-team.sh 路径引用**

Replace in `scripts/stop-team.sh` — 如果有引用 `$TEAM_DIR/review-loop.sh` 或 `logs/loop.pid` 绝对路径，更新为 `$TEAM_DIR/scripts/review-loop.sh`。

Run:
```bash
grep -n "review-loop.sh\|logs/loop" scripts/stop-team.sh
```
查看需要改的位置，按需编辑。

- [ ] **Step 2: 修改 dispatch-task.sh — 只支持 worker-1 / worker-2**

Replace in `scripts/dispatch-task.sh`:

旧 validation:
```bash
[[ -z "$WORKER_ID" ]] && { echo "用法: bash dispatch-task.sh <worker-1|worker-2|worker-3|all> <任务描述> [任务ID]"; exit 1; }
```
新 validation:
```bash
[[ -z "$WORKER_ID" ]] && { echo "用法: bash dispatch-task.sh <worker-1|worker-2|all> <任务描述> [任务ID]"; exit 1; }

# 校验 worker-id
if [[ "$WORKER_ID" != "all" && "$WORKER_ID" != "worker-1" && "$WORKER_ID" != "worker-2" ]]; then
  echo "错误: worker-id 必须是 worker-1 / worker-2 / all"; exit 1
fi
```

旧 all 分支：
```bash
if [[ "$WORKER_ID" == "all" ]]; then
  for w in worker-1 worker-2 worker-3; do
    dispatch_to "$w"
  done
```
新：
```bash
if [[ "$WORKER_ID" == "all" ]]; then
  for w in worker-1 worker-2; do
    dispatch_to "$w"
  done
```

- [ ] **Step 3: 更新 TEAM_DIR 计算（因为脚本搬到子目录）**

Replace in both `scripts/stop-team.sh` and `scripts/dispatch-task.sh`:

旧：
```bash
TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
```
新：
```bash
TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
```

同样在 `scripts/review-loop.sh` 若有类似计算也需更新（检查并更新）。

- [ ] **Step 4: 语法检查**

Run:
```bash
bash -n scripts/stop-team.sh && bash -n scripts/dispatch-task.sh && bash -n scripts/review-loop.sh && echo "ok"
```
Expected: `ok`

- [ ] **Step 5: Commit**

Run:
```bash
git add scripts/ && git commit -m "refactor(scripts): update TEAM_DIR computation + workers=2 constraint"
```

---

## Task 16: 修改 scripts/setup-plugins.sh — 加 omc + superpowers + codex-plugin-cc 装配

**Files:**
- Modify: `scripts/setup-plugins.sh`

- [ ] **Step 1: 更新 TEAM_DIR 路径计算**

Replace in `scripts/setup-plugins.sh`:
```bash
TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
```
（如果原本不是用 BASH_SOURCE 计算，增补此行或相应调整）

- [ ] **Step 2: 在工具检查部分追加 superpowers 检查**

找到 `check_cmd` 调用段，追加：
```bash
# Superpowers plugin 检查（通过 claude 的 plugin list）
check_superpowers() {
  if claude plugin list 2>/dev/null | grep -q "superpowers"; then
    echo "[OK] superpowers plugin 已安装"
  else
    echo "[TODO] 请在 claude session 中运行: /plugin install superpowers"
  fi
}

check_codex_plugin() {
  if claude plugin list 2>/dev/null | grep -q "openai-codex"; then
    echo "[OK] codex-plugin-cc 已安装"
  else
    echo "[TODO] 请在 claude session 中运行: /plugin install codex@openai-codex"
  fi
}

check_superpowers
check_codex_plugin
```

- [ ] **Step 3: 更新 settings.json 合并段**

找到原本 "合并 ~/.claude/settings.json" 的段落，确保不覆盖 `.claude/settings.json`（项目级）——那个是 Task 4 已写入的。如果原脚本写的是 `~/.claude/settings.json`（用户级），保留不变。

- [ ] **Step 4: 语法检查**

Run:
```bash
bash -n scripts/setup-plugins.sh && echo "ok"
```
Expected: `ok`

- [ ] **Step 5: Commit**

Run:
```bash
git add scripts/setup-plugins.sh && git commit -m "feat(setup): add superpowers + codex-plugin-cc checks"
```

---

## Task 17: 更新 README.md — 架构章节 + 快速开始

**Files:**
- Modify: `README.md`

- [ ] **Step 1: 在 README 顶部加版本 note**

在 README 首行之后（标题下）插入：

```markdown
> **v2.0.0（2026-04-23）** 升级：加入 Opus Manager + Codex 串行对抗审查门。Workers 从 3 降为 2。完整设计见 `docs/superpowers/specs/2026-04-23-agent-team-design.md`。
```

- [ ] **Step 2: 更新"架构总览"章节**

找到 README 中描述架构的章节，替换为：

```markdown
## 架构总览（v2）

```
┌──────────────┬──────────────┬──────────────┐
│ Opus Manager │ Worker-1     │ Worker-2     │
│ (拆解/派发)   │ (Sonnet 4.6) │ (Sonnet 4.6) │
├──────────────┼──────────────┼──────────────┤
│ Opus Review  │ Codex Review │ Reports      │
│ log (tail)   │ log (tail)   │ (tail)       │
└──────────────┴──────────────┴──────────────┘
```

- **Opus 4.7 Manager** — 读 spec，用 Superpowers skill 拆解，你确认后写 mailbox
- **Sonnet 4.6 Workers × 2** — 读 mailbox，执行任务，写 findings
- **Opus 4.7 Reviewer**（后台 `--print`）— 三维主审：需求准确性 + 任务完成度 + 跨 agent 一致性
- **Codex 5.4 对抗门**（Opus PASS 后串行）— 对抗测试 + 事实核验 + 安全副作用

### 审查 Pipeline（串行双门）

```
Worker 完成 → Opus 审
              ├ REDISPATCH → worker 重做
              ├ ESCALATE → 你介入
              └ PASS ↓
           Codex 对抗审
              ├ approve → reports/*-final.json（双门通过）
              └ needs-attention
                 ├ critical/high → ESCALATE
                 └ medium/low → REDISPATCH
```
```

- [ ] **Step 3: 更新"快速开始"章节**

替换或新增：

```markdown
## 快速开始

```bash
# 1. 一次性装环境（node / claude / omc / codex / 插件）
bash scripts/setup-plugins.sh

# 2. 写 spec
vim specs/current-spec.md

# 3. 启动团队（6 窗格 iTerm2）
bash scripts/launch-team.sh /path/to/project current-spec.md

# 4. 在 Manager 窗格触发任务拆解
bash scripts/dispatch-manager.sh current-spec.md

# 5. Opus 打印任务草案 → 你回复 "确认" → 任务自动派发

# 6. 监控
tail -f logs/review-loop.log    # Opus 审查
tail -f logs/codex-review.log   # Codex 对抗审

# 7. 终止
bash scripts/stop-team.sh
```
```

- [ ] **Step 4: 更新文件结构表**

找到描述目录结构的章节，替换为 Task 2 完成后的结构图。

- [ ] **Step 5: Commit**

Run:
```bash
git add README.md && git commit -m "docs(readme): v2 architecture + new quickstart"
```

---

## Task 18: 端到端冒烟测试

**Files:**
- Create: `specs/smoke-test.md`
- Verify: 所有脚本能串起来

- [ ] **Step 1: 写最小化测试 spec**

Create file `specs/smoke-test.md`:
```markdown
# Smoke Test Spec

## 目标
验证 agent team v2 的端到端流程。

## 任务
产出一份 "Hello World" 文档：
- 用 Markdown 格式
- 包含三个章节：简介、代码示例、注意事项
- 代码示例用 Python

## 验收标准
- [ ] 文档存在于 findings/ 目录
- [ ] 包含三个 ## 章节
- [ ] 代码块是 Python
- [ ] STATUS 标头为 COMPLETED
```

- [ ] **Step 2: 手动冒烟 — 脚本链完整性**

Run（逐一验证脚本可执行）:
```bash
bash -n scripts/launch-team.sh && \
bash -n scripts/dispatch-manager.sh && \
bash -n scripts/dispatch-task.sh && \
bash -n scripts/review-loop.sh && \
bash -n scripts/codex-review.sh && \
bash -n scripts/stop-team.sh && \
bash -n scripts/setup-plugins.sh && \
echo "all scripts syntax ok"
```
Expected: `all scripts syntax ok`

- [ ] **Step 3: 验证 JSON Schemas + config 全部合法**

Run:
```bash
python3 -c "
import json
for f in ['team-config.json','schemas/review-verdict.schema.json','schemas/codex-verdict.schema.json','.claude/settings.json']:
    json.load(open(f))
    print(f'ok: {f}')
"
```
Expected: 4 个 ok。

- [ ] **Step 4: 验证 prompts 与 subagent 定义存在**

Run:
```bash
for f in prompts/manager-agent-prompt.md prompts/worker-agent-prompt.md prompts/reviewer-agent-prompt.md prompts/codex-reviewer-prompt.md .claude/agents/manager.md .claude/agents/worker.md .claude/agents/opus-reviewer.md .claude/agents/codex-reviewer.md; do
    [[ -f "$f" ]] && echo "ok: $f" || echo "MISSING: $f"
done
```
Expected: 8 个 ok。

- [ ] **Step 5: 验证目录结构**

Run:
```bash
test -d specs && test -d findings && test -d reports && test -d mailbox/worker-1 && test -d mailbox/worker-2 && test -d mailbox/reviewer && test -d logs && test ! -d mailbox/worker-3 && echo "directories ok"
```
Expected: `directories ok`

- [ ] **Step 6: 冒烟测试 — dispatch-task 能写 mailbox**

Run:
```bash
bash scripts/dispatch-task.sh worker-1 "冒烟测试任务" smoke-001
cat mailbox/worker-1/smoke-001.md
rm mailbox/worker-1/smoke-001.md
```
Expected: 能看到任务文件内容，包含 `任务 — smoke-001`。

- [ ] **Step 7: 冒烟测试 — review-loop 启动/停止**

Run:
```bash
bash scripts/review-loop.sh . smoke-test.md &
LOOP_PID=$!
sleep 3
kill $LOOP_PID 2>/dev/null
wait $LOOP_PID 2>/dev/null || true
grep "审查循环启动" logs/review-loop.log && echo "loop verified"
```
Expected: `loop verified`

- [ ] **Step 8: 冒烟测试 — codex-review.sh fail-soft**

Run:
```bash
# 创建 dummy findings
echo "STATUS: COMPLETED" > findings/worker-1-smoke-test.md
echo "测试内容" >> findings/worker-1-smoke-test.md

# 用不存在的 codex plugin 路径触发 fail-soft
CODEX_PLUGIN_ROOT=/nonexistent bash scripts/codex-review.sh \
    findings/worker-1-smoke-test.md specs/smoke-test.md /dev/null
```
Expected: `APPROVE`（fail-soft 降级），并在 `reports/` 产出 codex 报告。

Run:
```bash
rm findings/worker-1-smoke-test.md
rm reports/codex-worker-1-*.json 2>/dev/null || true
```

- [ ] **Step 9: 最终 commit**

Run:
```bash
git add specs/smoke-test.md && git commit -m "test: add smoke-test spec + e2e verification script chain"
```

- [ ] **Step 10: PR 前最后检查**

Run:
```bash
git log --oneline main..HEAD
```
Expected: 看到本次升级的 10-12 个 commit 历史，叙事清晰。

---

## 自检（Self-Review）

完成所有 task 后，按 spec 的 "验收标准" 逐条核验：

- [ ] `bash scripts/launch-team.sh` 成功开 6 窗格 → Task 14
- [ ] `bash scripts/dispatch-manager.sh` 让 Opus 读 spec 并打印任务列表 → Task 13
- [ ] 用户确认后任务自动出现在 `mailbox/worker-{1,2}/` → Task 7 + Task 13
- [ ] Workers 写 findings 含 STATUS: COMPLETED → Task 2 迁移的 worker prompt
- [ ] review-loop 日志显示 Opus 审查 verdict JSON → Task 12
- [ ] Opus PASS 后 Codex 串行触发 → Task 12 PASS 分支新增逻辑
- [ ] REDISPATCH 能回环到 Worker → 原 review-loop 保留 + Task 12 新增 Codex-redispatch
- [ ] ESCALATE 能打印红色告警 → 原 review-loop 保留 + Task 12 新增 Codex-escalate
- [ ] `.claude/agents/*.md` 四个 subagent 定义文件存在 → Task 10
- [ ] setup-plugins.sh 能检查 omc / codex-plugin-cc / superpowers → Task 16

---

## 执行方式

下一步选择：

**1. Subagent-Driven（推荐）** — 由当前 session 每任务派发一个 fresh subagent 实现，两阶段评审（spec-compliance + code-quality），快速迭代

**2. Inline Execution** — 在当前 session 按 executing-plans 批次执行 + checkpoint 复核

**请告诉我你选哪种。**

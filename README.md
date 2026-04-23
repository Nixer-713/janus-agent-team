# 异步审查驱动 Agent Team

## 架构总览

```
你（用户）
    │
    │  写需求 spec，启动，下任务
    ▼
┌─────────────────────────────────────────────────────────────────┐
│                        launch-team.sh                           │
│                       iTerm2 4-pane 布局                        │
│                                                                 │
│  ┌─────────────────┐  ┌─────────────────┐                      │
│  │   Worker-1      │  │   Worker-2      │                      │
│  │  (执行 agent)   │  │  (执行 agent)   │                      │
│  │  独立 context   │  │  独立 context   │                      │
│  └────────┬────────┘  └────────┬────────┘                      │
│           │  findings/          │  findings/                    │
│  ┌────────▼─────────┐  ┌───────▼──────────────────────────┐    │
│  │   Worker-3      │  │       REVIEWER (上下文隔离)       │    │
│  │  (执行 agent)   │  │  只读 specs/ + findings/          │    │
│  │  独立 context   │  │  输出结构化 JSON 报告             │    │
│  └─────────────────┘  │  ↓ PASS → 无动作                 │    │
│                        │  ↓ REDISPATCH → 自动写 mailbox   │    │
│                        │  ↓ ESCALATE → 打断你             │    │
│                        └──────────────────────────────────┘    │
│                                                                 │
│  后台守护: review-loop.sh (每 8s 轮询 findings/)               │
└─────────────────────────────────────────────────────────────────┘
```

### 关键设计原则

**审查 agent 上下文零污染：**
- 每次审查启动全新的 `claude --print` 会话（无持久化 context）
- 只允许读取 `specs/` 和 `findings/`，禁止写代码
- worker 无法向 reviewer 注入任何上下文

**异步重派循环：**
- `review-loop.sh` 在后台每 8 秒扫描 `findings/` 目录
- 发现新文件自动触发审查
- 低风险问题自动写 `mailbox/worker-X/redispatch-*.md`
- 高风险问题写 `reports/ESCALATION-*.md` 并终端打断你

**工具组合：**
- `oh-my-claudecode (omc)` — 多 pane 布局管理
- `Claude Code Superpowers` — `/task`、`/broadcast` 增强命令
- `codex-plugin-cc` — `/codex:adversarial-review` 对抗性审查
- `Agent Teams 实验标志` — 官方 lead/teammate 框架

---

## 文件结构

```
agent-team/
├── README.md                   ← 本文件
├── team-config.json            ← 角色、阈值、路径配置
├── reviewer-agent-prompt.md    ← 审查 agent 系统 prompt（隔离版）
├── worker-agent-prompt.md      ← worker agent 系统 prompt 模板
│
├── launch-team.sh              ← 一键启动（开 4 个 pane）
├── dispatch-task.sh            ← 向 worker 发送任务
├── stop-team.sh                ← 停止全部 agent
├── review-loop.sh              ← 审查循环守护进程
├── setup-plugins.sh            ← 一键安装依赖 + 更新 settings.json
│
├── specs/                      ← 你的需求规格文件放这里
│   └── current-spec.md         ← 默认 spec 文件（你来写）
│
├── findings/                   ← worker 产出物放这里（worker 写）
│   └── worker-1-task-001.md
│
├── reports/                    ← 审查报告（reviewer 写）
│   ├── review-worker-1-*.json
│   └── ESCALATION-*.md         ← 需要你介入时出现
│
├── mailbox/                    ← 消息传递目录
│   ├── reviewer/
│   ├── worker-1/
│   │   ├── task-001.md         ← 新任务
│   │   └── redispatch-*.md     ← 审查 agent 发来的重派指令
│   ├── worker-2/
│   └── worker-3/
│
└── logs/
    ├── review-loop.log         ← 审查循环日志
    └── loop.pid                ← 守护进程 PID
```

---

## 使用流程

### 第一次使用（环境准备）

```bash
# 1. 运行一键安装（会更新 ~/.claude/settings.json）
bash setup-plugins.sh

# 2. 在 Claude Code 会话中安装插件
/plugin install openai/codex-plugin-cc
/plugin install superpowers

# 3. 重启 Claude Code 让 settings 生效
```

### 每次使用

```bash
# Step 1: 把这个文件夹复制到你的工作目录（或直接在此目录用）
cp -r agent-team ~/your-project/agent-team
cd ~/your-project

# Step 2: 写需求 spec
cat > agent-team/specs/current-spec.md << 'EOF'
# 需求规格

## 核心意图
[一句话描述你想做什么]

## 验收标准
1. [可验证的标准 1]
2. [可验证的标准 2]
3. [可验证的标准 3]

## 约束
- [必须满足的约束]

## 输出格式
[期望的产出物格式]
EOF

# Step 3: 启动 Agent Team
bash agent-team/launch-team.sh ~/your-project current-spec.md
# → 会自动打开 iTerm2 4-pane 布局，审查循环后台启动

# Step 4: 向 worker 分派任务
bash agent-team/dispatch-task.sh worker-1 "分析登录模块的安全边界" auth-review
bash agent-team/dispatch-task.sh worker-2 "梳理用户权限模型设计方案" permission-design
bash agent-team/dispatch-task.sh worker-3 "评估现有 API 接口的一致性" api-audit

# Step 5: 在对应 pane 里通知 worker（或 worker 会自动检查 mailbox）
# 在 worker-1 pane 中输入：
# 请检查 mailbox/worker-1/ 有新任务，按任务要求完成并写入 findings/

# Step 6: 观察审查循环（实时日志）
tail -f agent-team/logs/review-loop.log
```

### 处理 ESCALATION

当终端出现 `⚠️ ESCALATION` 时：

```bash
# 查看升级报告
cat agent-team/reports/ESCALATION-*.md

# 修改 spec 澄清歧义
vi agent-team/specs/current-spec.md

# 或者直接告知对应 worker（在对应 pane 中输入指令）

# 如果需要手动重派
bash agent-team/dispatch-task.sh worker-1 "重新理解需求后，重做 auth-review 任务" auth-review-v2
```

### 使用 Codex 对抗性审查（可选）

在任意 worker pane 或 Claude Code 会话中，对已完成的 findings 进行 Codex 对抗审查：

```
/codex:adversarial-review findings/worker-1-auth-review.md
```

结果自动保存，review-loop 会在下次轮询时一并纳入一致性审查。

### 停止

```bash
bash agent-team/stop-team.sh
# 然后在各 worker pane 中输入 /exit 或 Ctrl+C
```

---

## 常见问题

**iTerm2 分屏没打开？**
AppleScript 权限问题。打开系统设置 → 隐私与安全 → 辅助功能，确认终端和 iTerm2 已获权限。

**reviewer agent 总是输出 ESCALATE？**
多半是 spec 文件太模糊。在 `specs/current-spec.md` 里把验收标准写得更具体，每条都能判断 pass/fail。

**worker 没有处理 mailbox 里的任务？**
worker 的 Claude Code 实例需要手动触发。在对应 pane 中输入：`请检查 mailbox/worker-X/ 有新任务`。

**review-loop.sh 报错 `claude: command not found`？**
`PATH` 问题。在脚本开头加 `export PATH="$PATH:$(npm bin -g)"`，或者确认 `which claude` 有输出。

**token 成本太高？**
把 `POLL_INTERVAL` 从 8 改成更大的值（如 30），减少 reviewer 触发频率。只给真正需要审查的核心任务用这套流程。

---

## 快捷命令速查

| 操作 | 命令 |
|------|------|
| 首次安装 | `bash setup-plugins.sh` |
| 启动 team | `bash launch-team.sh ~/project spec.md` |
| 发任务给 worker-1 | `bash dispatch-task.sh worker-1 "任务描述" task-id` |
| 广播给所有 worker | `bash dispatch-task.sh all "全局通知"` |
| 查看实时日志 | `tail -f logs/review-loop.log` |
| 查看审查报告 | `ls reports/` |
| 查看升级报告 | `cat reports/ESCALATION-*.md` |
| Codex 对抗审查 | `/codex:adversarial-review findings/xxx.md` |
| 停止 team | `bash stop-team.sh` |

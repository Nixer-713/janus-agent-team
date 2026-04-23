# 异步审查驱动 Agent Team

> **v2.0.0（2026-04-23）** 升级：加入 Opus Manager + Codex 串行对抗审查门。Workers 从 3 降为 2。完整设计见 `docs/superpowers/specs/2026-04-23-agent-team-design.md`，实施计划见 `docs/superpowers/plans/2026-04-23-agent-team-implementation.md`。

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
├── README.md                          # 本文件
├── team-config.json                   # v2 config
├── .claude/
│   ├── settings.json                  # 项目级 CC 设置
│   └── agents/                        # subagent 定义（未来迁移用）
├── prompts/                           # 4 个 system prompt
├── scripts/                           # 7 个 bash 脚本
├── schemas/                           # 2 个 JSON schema
├── specs/                             # 你的 spec
├── findings/                          # worker 输出
├── reports/                           # 审查报告 + final
├── mailbox/worker-{1,2}/              # 任务投递
├── mailbox/reviewer/                  # 审查消息
├── logs/                              # 运行时日志
└── docs/superpowers/                  # 设计 + 计划文档
```

---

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

---

## 使用流程

### 第一次使用（环境准备）

```bash
# 1. 运行一键安装（会更新 ~/.claude/settings.json）
bash scripts/setup-plugins.sh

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

# Step 3: 启动 Agent Team（6 窗格布局）
bash agent-team/scripts/launch-team.sh ~/your-project current-spec.md
# → 会自动打开 iTerm2 6-pane 布局，Opus Manager + 2 Workers + 3 log panes

# Step 4: 在 Manager 窗格触发任务拆解
bash agent-team/scripts/dispatch-manager.sh current-spec.md
# Opus 打印任务草案 → 你回复 "确认" → 任务自动写入 mailbox/

# Step 5: 在对应 pane 里通知 worker（或 worker 会自动检查 mailbox）
# 在 worker-1 pane 中输入：
# 请检查 mailbox/worker-1/ 有新任务，按任务要求完成并写入 findings/

# Step 6: 观察审查循环（实时日志）
tail -f agent-team/logs/review-loop.log    # Opus 审查
tail -f agent-team/logs/codex-review.log   # Codex 对抗审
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
bash agent-team/scripts/dispatch-task.sh worker-1 "重新理解需求后，重做 auth-review 任务" auth-review-v2
```

### 使用 Codex 对抗性审查（可选手动触发）

在任意 worker pane 或 Claude Code 会话中，对已完成的 findings 进行 Codex 对抗审查：

```
/codex:adversarial-review findings/worker-1-auth-review.md
```

结果自动保存，review-loop 会在下次轮询时一并纳入一致性审查。v2 中 Codex 审查已自动串联在 Opus PASS 之后，通常无需手动触发。

### 停止

```bash
bash agent-team/scripts/stop-team.sh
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

**Codex 对抗审没有触发？**
检查 `scripts/codex-review.sh` 可执行权限 (`chmod +x scripts/codex-review.sh`)，以及 `$CODEX_PLUGIN_ROOT/scripts/codex-companion.mjs` 是否存在。

---

## 快捷命令速查

| 操作 | 命令 |
|------|------|
| 首次安装 | `bash scripts/setup-plugins.sh` |
| 启动 team | `bash scripts/launch-team.sh ~/project spec.md` |
| 触发 Manager 拆解 | `bash scripts/dispatch-manager.sh spec.md` |
| 发任务给 worker-1 | `bash scripts/dispatch-task.sh worker-1 "任务描述" task-id` |
| 广播给所有 worker | `bash scripts/dispatch-task.sh all "全局通知"` |
| 查看 Opus 审查日志 | `tail -f logs/review-loop.log` |
| 查看 Codex 对抗审日志 | `tail -f logs/codex-review.log` |
| 查看审查报告 | `ls reports/` |
| 查看升级报告 | `cat reports/ESCALATION-*.md` |
| Codex 对抗审查（手动） | `/codex:adversarial-review findings/xxx.md` |
| 停止 team | `bash scripts/stop-team.sh` |

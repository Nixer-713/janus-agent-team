#!/usr/bin/env bash
# =============================================================================
# launch-team.sh — 异步审查驱动 Agent Team 启动脚本
# 用法: ./launch-team.sh [项目目录] [spec文件名]
# 示例: ./launch-team.sh ~/myproject current-spec.md
# =============================================================================

set -euo pipefail

# ─── 参数 ────────────────────────────────────────────────────────────────────
PROJECT_DIR="${1:-$(pwd)}"
SPEC_FILE="${2:-current-spec.md}"
TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ─── 环境变量 ─────────────────────────────────────────────────────────────────
# Spec non-goal: CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS not enabled (see docs/superpowers/specs/2026-04-23-agent-team-design.md)
export CLAUDE_TEAM_NAME="audit-drive-team"

# ─── 颜色输出 ─────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log()  { echo -e "${GREEN}[LAUNCH]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}   $*"; }
err()  { echo -e "${RED}[ERROR]${NC}  $*"; exit 1; }

# ─── 前置检查 ─────────────────────────────────────────────────────────────────
log "检查依赖..."

check_cmd() {
  command -v "$1" &>/dev/null || err "$1 未安装。请先安装：$2"
}

check_cmd claude  "npm install -g @anthropic-ai/claude-code"
check_cmd omc     "npm install -g oh-my-claudecode"
check_cmd codex   "npm install -g @openai/codex"

# iTerm2 Python API 检查（非阻塞警告）
if ! python3 -c "import iterm2" 2>/dev/null; then
  warn "iterm2 Python 模块未找到。分屏模式将降级为 tmux。"
  warn "若要 iTerm2 分屏：iTerm2 → Settings → General → Magic → 勾选 Enable Python API"
  DISPLAY_MODE="tmux"
else
  DISPLAY_MODE="iterm2"
fi

# 目录检查
[[ -d "$PROJECT_DIR" ]] || err "项目目录不存在: $PROJECT_DIR"
[[ -f "$TEAM_DIR/specs/$SPEC_FILE" ]] || warn "Spec 文件不存在: $TEAM_DIR/specs/$SPEC_FILE，请在启动后创建"

log "项目目录: $PROJECT_DIR"
log "团队目录: $TEAM_DIR"
log "分屏模式: $DISPLAY_MODE"
log "Spec 文件: $SPEC_FILE"
echo ""

# ─── 清理上次残留 ─────────────────────────────────────────────────────────────
log "清理上次运行残留..."
rm -f "$TEAM_DIR"/mailbox/worker-*/task-*.md.processing 2>/dev/null || true
rm -f "$TEAM_DIR"/logs/loop.pid 2>/dev/null || true

# ─── 启动审查循环（后台）─────────────────────────────────────────────────────
log "启动审查循环守护进程..."
bash "$TEAM_DIR/scripts/review-loop.sh" "$TEAM_DIR" "$SPEC_FILE" &
LOOP_PID=$!
echo $LOOP_PID > "$TEAM_DIR/logs/loop.pid"
log "审查循环 PID: $LOOP_PID"

# ─── 构建 omc team 命令 ──────────────────────────────────────────────────────
# omc team 格式: omc team [N:model ...] "task"
# 我们起 3 个 worker + 1 个独立 reviewer session

WORKER_PROMPT="$TEAM_DIR/prompts/worker-agent-prompt.md"
REVIEWER_PROMPT="$TEAM_DIR/prompts/reviewer-agent-prompt.md"
MANAGER_PROMPT="$TEAM_DIR/prompts/manager-agent-prompt.md"

log "启动 Worker + Reviewer pane 布局..."
echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${CYAN}  布局说明:"
echo -e "  ┌──────────────┬──────────────┬──────────────┐"
echo -e "  │ Opus Manager │ Worker-1     │ Worker-2     │"
echo -e "  │ (拆解/派发)   │ (Sonnet 4.6) │ (Sonnet 4.6) │"
echo -e "  ├──────────────┼──────────────┼──────────────┤"
echo -e "  │ Opus Review  │ Codex Review │ Reports      │"
echo -e "  │ log (tail)   │ log (tail)   │ (tail)       │"
echo -e "  └──────────────┴──────────────┴──────────────┘${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# 使用 omc team 起 worker 实例（3 个 claude worker）
# omc 会自动分配 pane，每个 worker 独立 context
cd "$PROJECT_DIR"

WORKER_INIT="
export WORKER_ID=worker-\$WORKER_NUM
export TEAM_DIR='$TEAM_DIR'
export SPEC_FILE='$SPEC_FILE'
echo '=== Worker Agent \$WORKER_ID 启动 ==='
echo '任务目录: $TEAM_DIR'
echo '请检查 mailbox/\$WORKER_ID/ 获取任务'
claude --system-prompt '$WORKER_PROMPT'
"

# 启动 3 个 worker
log "配置当前窗格为 Opus Manager 窗格（待 dispatch-manager.sh 触发）..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current session
      write text \"export AGENT_ROLE=manager; export TEAM_DIR='$TEAM_DIR'; export SPEC_FILE='$SPEC_FILE'; cd '$TEAM_DIR'; clear; echo '=== Opus Manager 就绪 ==='; echo ''; echo '运行以下命令开始拆解任务：'; echo '  bash scripts/dispatch-manager.sh $SPEC_FILE'\"
    end tell
  end tell
end tell
" 2>/dev/null || true

log "启动 Worker-1..."
WORKER_NUM=1 osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current session
      split vertically with default profile
    end tell
    tell last session of current tab
      write text \"export WORKER_ID=worker-1; export TEAM_DIR='$TEAM_DIR'; export SPEC_FILE='$SPEC_FILE'; cd '$PROJECT_DIR'; echo '=== Worker-1 就绪 ==='; echo '检查 mailbox/worker-1/ 获取任务'; claude --model claude-sonnet-4-6 --system-prompt '$WORKER_PROMPT'\"
    end tell
  end tell
end tell
" 2>/dev/null || warn "iTerm2 AppleScript 失败，将在当前终端显示。改用手动开启 pane。"

log "启动 Worker-2..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current tab
      split horizontally with default profile
    end tell
    tell last session of current tab
      write text \"export WORKER_ID=worker-2; export TEAM_DIR='$TEAM_DIR'; export SPEC_FILE='$SPEC_FILE'; cd '$PROJECT_DIR'; echo '=== Worker-2 就绪 ==='; claude --model claude-sonnet-4-6 --system-prompt '$WORKER_PROMPT'\"
    end tell
  end tell
end tell
" 2>/dev/null || true


log "启动 Opus Review Log 窗格（tail review-loop）..."
osascript -e "
tell application \"iTerm2\"
  tell current window
    tell current tab
      split horizontally with default profile
    end tell
    tell last session of current tab
      write text \"cd '$TEAM_DIR'; echo '=== Opus Review Log ==='; mkdir -p logs; touch logs/review-loop.log; tail -f logs/review-loop.log\"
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
      write text \"cd '$TEAM_DIR'; echo '=== Reports ==='; mkdir -p reports; ls -lt reports/ 2>/dev/null; echo '---'; echo 'watch reports/ (每5秒刷新):'; watch -n 5 'ls -lt reports/ 2>/dev/null | head -20'\"
    end tell
  end tell
end tell
" 2>/dev/null || true

# ─── 完成提示 ─────────────────────────────────────────────────────────────────
echo ""
log "所有 agent 已启动！"
echo ""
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
echo "  Opus Review:  tail -f logs/review-loop.log  (run from $TEAM_DIR)"
echo "  Codex Review: tail -f logs/codex-review.log  (run from $TEAM_DIR)"
echo ""

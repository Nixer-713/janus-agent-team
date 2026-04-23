#!/usr/bin/env bash
# =============================================================================
# stop-team.sh — 停止全部 agent 和审查循环
# =============================================================================

TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m'

echo -e "${RED}[STOP]${NC} 停止审查循环..."
if [[ -f "$TEAM_DIR/logs/loop.pid" ]]; then
  LOOP_PID=$(cat "$TEAM_DIR/logs/loop.pid")
  kill "$LOOP_PID" 2>/dev/null && echo -e "${GREEN}[STOP]${NC} 审查循环已停止 (PID: $LOOP_PID)" || echo "审查循环已不在运行"
  rm -f "$TEAM_DIR/logs/loop.pid"
fi

echo -e "${GREEN}[STOP]${NC} 完成。各 worker pane 请在对应终端手动退出 claude 会话（Ctrl+C 或输入 /exit）。"

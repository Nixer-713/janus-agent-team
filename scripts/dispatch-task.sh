#!/usr/bin/env bash
# =============================================================================
# dispatch-task.sh — 向指定 worker 发送任务
# 用法: bash dispatch-task.sh <worker-id> <task-description> [task-id]
# 示例: bash dispatch-task.sh worker-1 "分析登录模块的安全边界" auth-review
# =============================================================================

set -euo pipefail

TEAM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKER_ID="${1:-}"
TASK_DESC="${2:-}"
TASK_ID="${3:-task-$(date '+%Y%m%d%H%M%S')}"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

[[ -z "$WORKER_ID" ]] && { echo "用法: bash dispatch-task.sh <worker-1|worker-2|all> <任务描述> [任务ID]"; exit 1; }
[[ -z "$TASK_DESC" ]] && { echo "错误: 任务描述不能为空"; exit 1; }

# 校验 worker-id
if [[ "$WORKER_ID" != "all" && "$WORKER_ID" != "worker-1" && "$WORKER_ID" != "worker-2" ]]; then
  echo "错误: worker-id 必须是 worker-1 / worker-2 / all"
  exit 1
fi

dispatch_to() {
  local wid="$1"
  local mailbox_dir="$TEAM_DIR/mailbox/$wid"
  mkdir -p "$mailbox_dir"
  local task_file="$mailbox_dir/${TASK_ID}.md"

  cat > "$task_file" << TASK_EOF
# 任务 — ${TASK_ID}
# 发送时间: $(date '+%Y-%m-%d %H:%M:%S')
# 目标 Worker: ${wid}

## 任务描述
${TASK_DESC}

## Spec 文件
specs/$(cat "$TEAM_DIR/logs/.current-spec" 2>/dev/null || echo "current-spec.md")

## Findings 输出路径
findings/${wid}-${TASK_ID}.md

## 要求
- 完成后在 findings 文件头写 STATUS: COMPLETED
- 自查验收标准表
- 诚实列出已知局限

TASK_EOF

  echo -e "${GREEN}[DISPATCH]${NC} 任务已发送 → $wid | ID: $TASK_ID"
  echo -e "${YELLOW}提示：${NC} 在 $wid 的 pane 中运行：cat $task_file"
}

if [[ "$WORKER_ID" == "all" ]]; then
  for w in worker-1 worker-2; do
    dispatch_to "$w"
  done
else
  dispatch_to "$WORKER_ID"
fi

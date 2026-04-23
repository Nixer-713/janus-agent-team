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

# 准备 Manager 的初始指令，写入一个人类可读文件，由用户在 Manager session 内贴入或复制执行
INITIAL_INPUT_FILE="$TEAM_DIR/logs/.manager-initial-input"
cat > "$INITIAL_INPUT_FILE" <<INIT_EOF
$INITIAL_INPUT
INIT_EOF

echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${CYAN}  Manager 启动指令已准备好，见：${NC}"
echo -e "${CYAN}  $INITIAL_INPUT_FILE${NC}"
echo ""
echo -e "${CYAN}  即将进入 Opus Manager 交互式会话。${NC}"
echo -e "${CYAN}  建议做法：${NC}"
echo -e "${CYAN}    1. 启动后，把上述文件内容作为第一条消息发给 Manager${NC}"
echo -e "${CYAN}    2. 或运行：cat '$INITIAL_INPUT_FILE' 然后手动贴入${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# 启动 Claude 交互式会话（保留 TTY stdin 给用户）
cd "$TEAM_DIR"
claude \
  --model claude-opus-4-7 \
  --system-prompt "$MANAGER_PROMPT" \
  --append-system-prompt "运行时上下文：当前 spec 文件为 specs/$SPEC_FILE，团队根目录为 $TEAM_DIR。所有路径以此为基准。"

#!/usr/bin/env bash
# =============================================================================
# setup-plugins.sh — 一键安装所有依赖插件并更新 settings.json
# 运行一次即可，不需要重复执行
# =============================================================================

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

log()  { echo -e "${GREEN}[SETUP]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $*"; }
err()  { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${CYAN}  Agent Team 插件一键安装脚本${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# ─── Step 1: 检查 Node.js 版本 ───────────────────────────────────────────────
log "检查 Node.js 版本..."
NODE_VERSION=$(node --version 2>/dev/null | sed 's/v//' | cut -d. -f1 || echo "0")
if [[ "$NODE_VERSION" -lt 18 ]]; then
  err "Node.js 版本过低（当前 v${NODE_VERSION}），需要 >= 18.18。请先升级 Node.js。"
fi
log "Node.js v$(node --version) ✓"

# ─── Step 2: 安装 oh-my-claudecode ──────────────────────────────────────────
log "安装 oh-my-claudecode (omc)..."
if command -v omc &>/dev/null; then
  log "omc 已安装: $(omc --version 2>/dev/null || echo '版本未知') ✓"
else
  npm install -g oh-my-claudecode && log "omc 安装成功 ✓" || warn "omc 安装失败，请手动运行: npm install -g oh-my-claudecode"
fi

# ─── Step 3: 安装 codex-plugin-cc ────────────────────────────────────────────
log "安装 codex CLI..."
if command -v codex &>/dev/null; then
  log "codex 已安装 ✓"
else
  npm install -g @openai/codex && log "codex 安装成功 ✓" || warn "codex 安装失败，请手动运行: npm install -g @openai/codex"
fi

log "在 Claude Code 中安装 codex-plugin-cc..."
log "(需要先登录 Claude Code，此命令需要在 claude 会话中执行)"
echo ""
echo -e "${YELLOW}  请在 Claude Code 会话中手动执行：${NC}"
echo -e "  /plugin install openai/codex-plugin-cc"
echo ""

# ─── Step 4: 安装 Superpowers plugin ─────────────────────────────────────────
log "Superpowers plugin..."
echo -e "${YELLOW}  请在 Claude Code 会话中手动执行：${NC}"
echo -e "  /plugin install superpowers"
echo -e "  （或按 Superpowers 官方 README 安装）"
echo ""

# ─── Claude Code 插件检查 ─────────────────────────────────────────────────────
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
    echo "[TODO] 请在 claude session 中运行: /plugin marketplace add openai/codex-plugin-cc && /plugin install codex@openai-codex"
  fi
}

check_superpowers
check_codex_plugin

# ─── Step 5: 更新 ~/.claude/settings.json ────────────────────────────────────
SETTINGS_FILE="$HOME/.claude/settings.json"
log "更新 $SETTINGS_FILE ..."

# 备份
if [[ -f "$SETTINGS_FILE" ]]; then
  cp "$SETTINGS_FILE" "${SETTINGS_FILE}.backup.$(date '+%Y%m%d%H%M%S')"
  log "已备份原 settings.json ✓"

  # 用 Python 合并 JSON（保留原有配置）
  python3 << PYEOF
import json, sys

with open("$SETTINGS_FILE", "r") as f:
    settings = json.load(f)

# 注入 Agent Teams 标志
settings.setdefault("env", {})
settings["env"]["CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS"] = "1"

# 预批准常用权限（避免每个 teammate 都弹窗）
settings.setdefault("permissions", {})
settings["permissions"].setdefault("allow", [])
auto_allow = [
    "Bash(cat:*)",
    "Bash(ls:*)",
    "Bash(grep:*)",
    "Read(*)",
    "Write(findings/*)",
    "Write(reports/*)",
    "Write(mailbox/*)",
    "Write(logs/*)"
]
for perm in auto_allow:
    if perm not in settings["permissions"]["allow"]:
        settings["permissions"]["allow"].append(perm)

with open("$SETTINGS_FILE", "w") as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)

print("settings.json 更新成功")
PYEOF

else
  # 从零创建
  mkdir -p "$HOME/.claude"
  cat > "$SETTINGS_FILE" << SETTINGS_EOF
{
  "env": {
    "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1"
  },
  "permissions": {
    "allow": [
      "Bash(cat:*)",
      "Bash(ls:*)",
      "Bash(grep:*)",
      "Read(*)",
      "Write(findings/*)",
      "Write(reports/*)",
      "Write(mailbox/*)",
      "Write(logs/*)"
    ]
  }
}
SETTINGS_EOF
  log "settings.json 创建成功 ✓"
fi

# ─── Step 6: 验证 iTerm2 Python API ──────────────────────────────────────────
log "检查 iTerm2 Python API..."
if python3 -c "import iterm2" 2>/dev/null; then
  log "iTerm2 Python API 已可用 ✓"
else
  warn "iTerm2 Python API 未启用。"
  echo -e "  请操作：${YELLOW}iTerm2 → Settings → General → Magic → 勾选 Enable Python API${NC}"
  echo -e "  然后运行：pip3 install iterm2 --break-system-packages"
fi

# ─── 完成 ─────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  安装完成！${NC}"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""
echo -e "下一步："
echo -e "  1. 在 Claude Code 中安装插件（见上方提示）"
echo -e "  2. 重启 Claude Code 让设置生效"
echo -e "  3. 将此文件夹复制到你的工作目录并运行："
echo -e "     ${CYAN}bash launch-team.sh ~/your-project current-spec.md${NC}"
echo ""

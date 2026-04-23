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
WORKER_ID=$(basename "$FINDINGS_FILE" | sed -E 's/^(worker-[0-9]+)-.*/\1/')

# 输出文件
CODEX_REPORT="$TEAM_DIR/reports/codex-${WORKER_ID}-${TIMESTAMP}.json"
LOG_FILE="$TEAM_DIR/logs/codex-review.log"

mkdir -p "$TEAM_DIR/logs" "$TEAM_DIR/reports"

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

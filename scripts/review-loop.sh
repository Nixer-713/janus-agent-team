#!/usr/bin/env bash
# =============================================================================
# review-loop.sh — 审查循环守护进程
# 轮询 findings/ 目录，发现新产出物后触发 reviewer agent
# 小问题自动重派，大问题打断用户
# 用法: bash review-loop.sh [TEAM_DIR] [SPEC_FILE]
# =============================================================================

set -euo pipefail

TEAM_DIR="${1:-$(pwd)}"
SPEC_FILE="${2:-current-spec.md}"
POLL_INTERVAL=8   # 秒，轮询间隔
LOG_FILE="$TEAM_DIR/logs/review-loop.log"

# 颜色
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

log()      { echo -e "$(date '+%H:%M:%S') ${GREEN}[LOOP]${NC}     $*" | tee -a "$LOG_FILE"; }
review_log(){ echo -e "$(date '+%H:%M:%S') ${CYAN}[REVIEW]${NC}   $*" | tee -a "$LOG_FILE"; }
warn()     { echo -e "$(date '+%H:%M:%S') ${YELLOW}[WARN]${NC}     $*" | tee -a "$LOG_FILE"; }
escalate() { echo -e "$(date '+%H:%M:%S') ${RED}[ESCALATE]${NC} $*" | tee -a "$LOG_FILE"; }

mkdir -p "$TEAM_DIR/logs"
log "审查循环启动。团队目录: $TEAM_DIR | Spec: $SPEC_FILE"
log "轮询间隔: ${POLL_INTERVAL}s"

# 已审查文件记录（避免重复触发）
REVIEWED_CACHE="$TEAM_DIR/logs/.reviewed-cache"
touch "$REVIEWED_CACHE"

# ─── 核心审查函数 ─────────────────────────────────────────────────────────────
run_review() {
  local findings_file="$1"
  local worker_id
  worker_id=$(basename "$findings_file" | sed -E 's/^(worker-[0-9]+)-.*/\1/')
  local timestamp
  timestamp=$(date '+%Y%m%d-%H%M%S')
  local report_file="$TEAM_DIR/reports/review-${worker_id}-${timestamp}.json"

  review_log "开始审查: $findings_file (worker: $worker_id)"

  # 检查 findings 是否已完成（避免审查 IN_PROGRESS 的文件）
  local status
  status=$(head -5 "$findings_file" | grep "STATUS:" | awk '{print $2}' || echo "UNKNOWN")
  if [[ "$status" == "IN_PROGRESS" ]]; then
    review_log "跳过（仍在进行中）: $findings_file"
    return 0
  fi

  # ── 构建审查 prompt ──────────────────────────────────────────────────────────
  local spec_path="$TEAM_DIR/specs/$SPEC_FILE"
  local spec_content=""
  if [[ -f "$spec_path" ]]; then
    spec_content=$(cat "$spec_path")
  else
    warn "Spec 文件不存在: $spec_path，审查将基于有限信息进行"
    spec_content="[Spec 文件未找到，请仅评估 findings 的内部完整性]"
  fi

  local findings_content
  findings_content=$(cat "$findings_file")

  # 检查同一任务是否有其他 worker findings（一致性审查）
  local task_id
  task_id=$(basename "$findings_file" | sed "s/${worker_id}-//;s/\.md$//")
  local other_findings=""
  for f in "$TEAM_DIR"/findings/*-"${task_id}".md; do
    if [[ -f "$f" && "$f" != "$findings_file" ]]; then
      other_findings+="=== $(basename "$f") ===\n$(cat "$f")\n\n"
    fi
  done

  # ── 调用 reviewer agent（新建隔离 context）──────────────────────────────────
  review_log "调用 reviewer agent（隔离 context）..."

  local review_prompt="你是审查 agent。严格按照 prompts/reviewer-agent-prompt.md 的规则工作。

## 当前任务
审查 ${worker_id} 的 findings 文件。

## 需求规格（SPEC）
\`\`\`
${spec_content}
\`\`\`

## Worker Findings（${worker_id}）
\`\`\`
${findings_content}
\`\`\`

$(if [[ -n "$other_findings" ]]; then
  echo "## 其他 Worker Findings（一致性审查用）"
  echo "\`\`\`"
  echo -e "$other_findings"
  echo "\`\`\`"
fi)

## 输出要求
1. 输出严格符合 reviewer-agent-prompt.md 定义的 JSON 格式
2. 在 JSON 之前，用一行中文概括核心发现
3. 不要输出 JSON 以外的长篇分析
4. overall_verdict 必须是 PASS、REDISPATCH 或 ESCALATE 三者之一
"

  local review_output
  review_output=$(echo "$review_prompt" | claude --print --system-prompt "$TEAM_DIR/prompts/reviewer-agent-prompt.md" 2>>"$LOG_FILE" || echo '{"overall_verdict":"ESCALATE","escalation_reason":"reviewer agent 调用失败，请手动检查"}')

  # ── 解析 JSON verdict ────────────────────────────────────────────────────────
  local verdict
  verdict=$(echo "$review_output" | python3 -c "
import sys, json, re
text = sys.stdin.read()
# 提取 JSON 块
match = re.search(r'\{[\s\S]*\"overall_verdict\"[\s\S]*\}', text)
if match:
    try:
        data = json.loads(match.group())
        print(data.get('overall_verdict','ESCALATE'))
    except:
        print('ESCALATE')
else:
    print('ESCALATE')
" 2>/dev/null || echo "ESCALATE")

  # 写报告
  echo "$review_output" > "$report_file"
  review_log "报告写入: $report_file | Verdict: $verdict"

  # ── 根据 verdict 执行动作 ────────────────────────────────────────────────────
  case "$verdict" in
    PASS)
      review_log "✅ Opus PASS — 进入 Codex 对抗审查"

      # ── Codex 对抗门（串行）──────────────────────────────────────────────
      local codex_script="$TEAM_DIR/scripts/codex-review.sh"
      if [[ ! -x "$codex_script" ]]; then
        review_log "WARN: codex-review.sh 不可执行，跳过 Codex 门（fail-soft）"
        review_log "✅ 最终 PASS (仅 Opus) — $findings_file"
      else
        local codex_verdict
        local _codex_raw
        _codex_raw=$(bash "$codex_script" "$findings_file" "$spec_path" "$report_file" 2>>"$LOG_FILE" || echo "ESCALATE")
        codex_verdict=$(echo "$_codex_raw" | tr -d '[:space:]')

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
            mkdir -p "$(dirname "$codex_redispatch")"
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
            review_log "⚠️ Codex 返回未知 verdict: '$codex_verdict'，按 ESCALATE 处理"
            local codex_unknown_file="$TEAM_DIR/reports/ESCALATION-codex-unknown-${timestamp}.md"
            cat > "$codex_unknown_file" <<CODEX_UNK_EOF
# ⚠️ Codex 返回未知 verdict — ${timestamp}

**Opus 判决：** PASS
**Codex 返回值：** "$codex_verdict"
**Worker：** ${worker_id}
**涉及 findings：** $(basename "$findings_file")

## 背景
Codex 对抗审查应返回 APPROVE / REDISPATCH / ESCALATE 之一，但实际返回了无法识别的字符串。
这通常意味着 codex-review.sh 自身出现问题。

## 建议操作
- 查看 logs/codex-review.log 了解 codex 调用情况
- 查看 logs/review-loop.log 了解上下文
- 如 codex 正常但本 review-loop 解析出错，请上报
CODEX_UNK_EOF
            escalate "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
            escalate "⚠️  CODEX UNKNOWN VERDICT — '$codex_verdict'"
            escalate "Worker: ${worker_id}"
            escalate "报告: $codex_unknown_file"
            escalate "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
            ;;
        esac
      fi
      ;;

    REDISPATCH)
      review_log "🔄 REDISPATCH — 触发自动重派到 ${worker_id}"
      local redispatch_file="$TEAM_DIR/mailbox/${worker_id}/redispatch-${timestamp}.md"

      # 从报告提取重派指令
      local redispatch_instructions
      redispatch_instructions=$(echo "$review_output" | python3 -c "
import sys, json, re
text = sys.stdin.read()
match = re.search(r'\{[\s\S]*\}', text)
if match:
    try:
        data = json.loads(match.group())
        instr = data.get('redispatch_instructions','请按审查报告修正问题')
        print(instr if instr else '请按审查报告修正问题')
    except:
        print('请按审查报告修正问题，详见报告文件')
else:
    print('请按审查报告修正问题')
" 2>/dev/null || echo "请按审查报告修正问题")

      cat > "$redispatch_file" << REDISPATCH_EOF
# 重派指令 — ${timestamp}
# 来自：审查 agent（自动触发）
# 目标：${worker_id}

## 审查结论
你的 findings 文件（$(basename "$findings_file")）未通过审查，需要修正。

## 修正要求
${redispatch_instructions}

## 参考报告
详细审查报告见：reports/review-${worker_id}-${timestamp}.json

## 操作要求
1. 重新读取 specs/${SPEC_FILE}（不要依赖上次理解）
2. 完成修正后更新 findings/$(basename "$findings_file")
3. 在文件头将 STATUS 改为 REVISED，VERSION 递增
4. 修订历史中记录本次修正内容

REDISPATCH_EOF
      review_log "重派指令写入: $redispatch_file"
      ;;

    ESCALATE)
      local escalation_reason
      escalation_reason=$(echo "$review_output" | python3 -c "
import sys, json, re
text = sys.stdin.read()
match = re.search(r'\{[\s\S]*\}', text)
if match:
    try:
        data = json.loads(match.group())
        print(data.get('escalation_reason','未知原因，请查看完整报告'))
    except:
        print('JSON 解析失败，请查看报告文件')
else:
    print('无法解析报告')
" 2>/dev/null || echo "请查看报告文件")

      local escalation_file="$TEAM_DIR/reports/ESCALATION-${timestamp}.md"
      cat > "$escalation_file" << ESCALATION_EOF
# ⚠️ 需要你介入 — ${timestamp}

**问题等级：** 高风险
**涉及 Worker：** ${worker_id}
**触发文件：** $(basename "$findings_file")
**问题描述：** ${escalation_reason}

## 完整审查报告
见：reports/review-${worker_id}-${timestamp}.json

## 建议操作
- 查看上述报告了解详情
- 修改 specs/${SPEC_FILE} 或直接告知对应 worker 的 pane
- 若需重派，运行：bash dispatch-task.sh ${worker_id} "修正指令"

ESCALATION_EOF

      escalate "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
      escalate "⚠️  ESCALATION — 需要你介入！"
      escalate "Worker: ${worker_id}"
      escalate "原因: ${escalation_reason}"
      escalate "报告: $escalation_file"
      escalate "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
      ;;
  esac

  # 标记为已审查（path+mtime — REVISED 后 mtime 变化会自动重审）
  local _mtime
  _mtime=$(stat -f "%m" "$findings_file" 2>/dev/null || stat -c "%Y" "$findings_file" 2>/dev/null || echo "0")
  echo "${findings_file}|${_mtime}" >> "$REVIEWED_CACHE"
}

# ─── 主轮询循环 ──────────────────────────────────────────────────────────────
log "进入轮询循环..."

while true; do
  # 扫描所有 findings 文件
  for findings_file in "$TEAM_DIR"/findings/*.md; do
    [[ -f "$findings_file" ]] || continue

    # 跳过已审查（基于 path+mtime 支持 REVISED 重新审查）
    _mtime=$(stat -f "%m" "$findings_file" 2>/dev/null || stat -c "%Y" "$findings_file" 2>/dev/null || echo "0")
    _cache_key="${findings_file}|${_mtime}"
    if grep -qxF "$_cache_key" "$REVIEWED_CACHE" 2>/dev/null; then
      continue
    fi

    # 跳过 REVISED 版本（等待稳定后再次审查）
    local_status=$(head -5 "$findings_file" | grep "STATUS:" | awk '{print $2}' || echo "UNKNOWN")
    if [[ "$local_status" == "REVISING" ]]; then
      continue
    fi

    # 触发审查
    run_review "$findings_file"
  done

  sleep "$POLL_INTERVAL"
done

#!/usr/bin/env bash
# run-codex.sh — 双発デリベレーション Skill の Codex 腕起動ラッパー
#
# 役割: Codex(OpenAI) に独立解/赤チーム等を実行させ、結果をファイルへ書き出す。
# 設計: 出力はファイル＝唯一の真実（stdout は流さない）。stall 検出と fail-loud を内蔵。
#
# 借用元: TandemKit（ファイル書出し規律・JSONL mtime liveness）/ poteto(fail-loud)。
#
# 使い方:
#   run-codex.sh --prompt <prompt.md> --out <out.md> [--root <read-root>] [--ceiling-min N] [--stall-min M]
#
# 前提（Mac, このマシンの運用知見）:
#   - codex は ~/.local/bin/codex（PATH 外・フルパス必須）。ChatGPT サブスク認証済。
#   - `timeout` コマンドは Mac に無い（使うと exit127）→ 自前ポーリングで上限管理。
#   - 実行は --dangerously-bypass-approvals-and-sandbox -C <root>（接地確保）。

set -euo pipefail

CODEX_BIN="${CODEX_BIN:-$HOME/.local/bin/codex}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"  # 既定 read-root = リポジトリ root
CEILING_MIN=20   # ハード上限（分）
STALL_MIN=10     # 無進捗（出力ファイル mtime 更新なし）の許容（分）
PROMPT=""
OUT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prompt) PROMPT="$2"; shift 2;;
    --out)    OUT="$2"; shift 2;;
    --root)   ROOT="$2"; shift 2;;
    --ceiling-min) CEILING_MIN="$2"; shift 2;;
    --stall-min)   STALL_MIN="$2"; shift 2;;
    *) echo "run-codex: unknown arg: $1" >&2; exit 2;;
  esac
done

[[ -z "$PROMPT" || -z "$OUT" ]] && { echo "run-codex: --prompt と --out は必須" >&2; exit 2; }
[[ ! -f "$PROMPT" ]] && { echo "run-codex: prompt が無い: $PROMPT" >&2; exit 2; }
[[ ! -x "$CODEX_BIN" ]] && { echo "run-codex: codex が無い/実行不可: $CODEX_BIN" >&2; exit 2; }

mkdir -p "$(dirname "$OUT")"
LOG="${OUT%.md}.codexlog"

# Codex をバックグラウンド起動（出力は --output-last-message でファイルへ）
"$CODEX_BIN" exec --dangerously-bypass-approvals-and-sandbox -C "$ROOT" \
  --output-last-message "$OUT" - < "$PROMPT" > "$LOG" 2>&1 &
PID=$!

start=$(date +%s)
last_size=-1; last_change=$start
while kill -0 "$PID" 2>/dev/null; do
  sleep 5
  now=$(date +%s)
  # ハード上限
  if (( now - start > CEILING_MIN*60 )); then
    kill "$PID" 2>/dev/null || true
    echo "run-codex: ハード上限 ${CEILING_MIN}分 を超過。中断。" >&2
    exit 124
  fi
  # stall 検出（ログサイズが STALL_MIN 分変化なし）
  cur_size=$(wc -c < "$LOG" 2>/dev/null || echo 0)
  if [[ "$cur_size" != "$last_size" ]]; then last_size=$cur_size; last_change=$now; fi
  if (( now - last_change > STALL_MIN*60 )); then
    kill "$PID" 2>/dev/null || true
    echo "run-codex: ${STALL_MIN}分 無進捗（stall）。中断。" >&2
    exit 125
  fi
done
wait "$PID" || { echo "run-codex: codex が非ゼロ終了。ログ: $LOG" >&2; exit 1; }

# fail-loud: 出力が空/欠落なら成功扱いしない
if [[ ! -s "$OUT" ]]; then
  echo "run-codex: 出力が空/欠落: $OUT（黙ってスキップせず失敗として扱う）。ログ: $LOG" >&2
  exit 1
fi

echo "run-codex: OK -> $OUT ($(wc -c < "$OUT") bytes)"

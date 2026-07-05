#!/usr/bin/env bash
# run-codex.sh — Codex (OpenAI) arm launcher for the dual-engine deliberation Skill.
#
# Role: run Codex to produce an independent solution / red-team pass and write the
# result to a file. The output file is the single source of truth (stdout is not
# streamed). Stall detection and fail-loud behavior are built in.
#
# Requirements:
#   - Codex CLI resolved via `command -v codex`, falling back to ~/.local/bin/codex.
#   - Requires Codex CLI authenticated via `codex login` (ChatGPT subscription)
#     or an OpenAI API key — see README.
#   - Uses portable self-polling because timeout(1) is not universally available
#     (e.g., macOS). The hard ceiling and stall detection are enforced in-loop.
#
# Usage:
#   run-codex.sh --prompt <prompt.md> --out <out.md>
#                [--root <read-root>]        # default: $PWD (recommended: pass explicitly)
#                [--model <id>]              # default: CLI default (flag omitted)
#                [--effort <low|medium|high>]
#                [--sandbox <read-only|workspace-write|danger-full-access>]  # default: read-only
#                [--dangerous]               # explicit opt-in: bypass approvals AND sandbox
#                [--ceiling-min N]           # default: 20
#                [--stall-min M]             # default: 10
#
# Exit codes:
#   0    success (non-empty output written)
#   1    codex exited non-zero, or output file empty/missing
#   2    usage / argument error
#   124  hard ceiling exceeded (killed)
#   125  stall: no log growth for --stall-min minutes (killed)
#   127  Codex CLI not found (see README for installation)

set -euo pipefail

# Codex binary: prefer PATH, then the standard user-local install path.
CODEX_BIN="${CODEX_BIN:-$(command -v codex || true)}"
[[ -z "$CODEX_BIN" ]] && CODEX_BIN="$HOME/.local/bin/codex"

ROOT="$PWD"          # default read-root; callers are encouraged to pass --root explicitly
CEILING_MIN=20       # hard ceiling (minutes)
STALL_MIN=10         # allowed no-progress window (minutes; measured by log-file growth)
PROMPT=""
OUT=""
MODEL=""             # empty => omit --model, defer to CLI default
EFFORT=""            # empty => omit reasoning-effort override
SANDBOX="read-only"  # read-only is sufficient: output is written by --output-last-message
DANGEROUS=0          # 1 => --dangerously-bypass-approvals-and-sandbox (explicit opt-in only)

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prompt)      PROMPT="$2"; shift 2;;
    --out)         OUT="$2"; shift 2;;
    --root)        ROOT="$2"; shift 2;;
    --model)       MODEL="$2"; shift 2;;
    --effort)      EFFORT="$2"; shift 2;;
    --sandbox)     SANDBOX="$2"; shift 2;;
    --dangerous)   DANGEROUS=1; shift;;
    --ceiling-min) CEILING_MIN="$2"; shift 2;;
    --stall-min)   STALL_MIN="$2"; shift 2;;
    *) echo "run-codex: unknown arg: $1" >&2; exit 2;;
  esac
done

[[ -z "$PROMPT" || -z "$OUT" ]] && { echo "run-codex: --prompt and --out are required" >&2; exit 2; }
[[ ! -f "$PROMPT" ]] && { echo "run-codex: prompt not found: $PROMPT" >&2; exit 2; }
if [[ -n "$EFFORT" && ! "$EFFORT" =~ ^(low|medium|high)$ ]]; then
  echo "run-codex: --effort must be one of: low|medium|high (got: $EFFORT)" >&2; exit 2
fi
if [[ ! "$SANDBOX" =~ ^(read-only|workspace-write|danger-full-access)$ ]]; then
  echo "run-codex: --sandbox must be one of: read-only|workspace-write|danger-full-access (got: $SANDBOX)" >&2; exit 2
fi
[[ ! -x "$CODEX_BIN" ]] && { echo "run-codex: Codex CLI not found. See README for installation." >&2; exit 127; }

mkdir -p "$(dirname "$OUT")"
LOG="${OUT%.md}.codexlog"

# Assemble the codex invocation as an argv array so flags are pushed conditionally.
CODEX_ARGS=(exec)
if [[ "$DANGEROUS" == "1" ]]; then
  # Explicit opt-in only: skips all approvals AND the sandbox. EXTREMELY DANGEROUS —
  # intended solely for environments that are already externally sandboxed.
  CODEX_ARGS+=(--dangerously-bypass-approvals-and-sandbox)
else
  CODEX_ARGS+=(--sandbox "$SANDBOX")
fi
[[ -n "$MODEL" ]]  && CODEX_ARGS+=(--model "$MODEL")
[[ -n "$EFFORT" ]] && CODEX_ARGS+=(-c "model_reasoning_effort=\"$EFFORT\"")
CODEX_ARGS+=(-C "$ROOT" --output-last-message "$OUT" -)

# Launch Codex in the background; output goes to the file via --output-last-message.
"$CODEX_BIN" "${CODEX_ARGS[@]}" < "$PROMPT" > "$LOG" 2>&1 &
PID=$!

start=$(date +%s)
last_size=-1; last_change=$start
while kill -0 "$PID" 2>/dev/null; do
  sleep 5
  now=$(date +%s)
  # Hard ceiling.
  if (( now - start > CEILING_MIN*60 )); then
    kill "$PID" 2>/dev/null || true
    echo "run-codex: hard ceiling ${CEILING_MIN}min exceeded. Aborting." >&2
    exit 124
  fi
  # Stall detection: no growth in the log file for STALL_MIN minutes.
  cur_size=$(wc -c < "$LOG" 2>/dev/null || echo 0)
  if [[ "$cur_size" != "$last_size" ]]; then last_size=$cur_size; last_change=$now; fi
  if (( now - last_change > STALL_MIN*60 )); then
    kill "$PID" 2>/dev/null || true
    echo "run-codex: stalled ${STALL_MIN}min (no log growth). Aborting." >&2
    exit 125
  fi
done
wait "$PID" || { echo "run-codex: codex exited non-zero. Log: $LOG" >&2; exit 1; }

# fail-loud: never treat an empty/missing output as success.
if [[ ! -s "$OUT" ]]; then
  echo "run-codex: output empty/missing: $OUT (treated as failure, not silently skipped). Log: $LOG" >&2
  exit 1
fi

echo "run-codex: OK -> $OUT ($(wc -c < "$OUT") bytes)"

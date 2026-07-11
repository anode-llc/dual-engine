#!/usr/bin/env bash
# new-run.sh — deterministic run-directory setup for the dual-engine deliberation Skill.
#
# Role: resolve WHERE run artifacts go and create the run directory, so the
# orchestrator never constructs the path by hand. Prose-only instructions let
# the run directory drift with the caller's working directory (and, in one
# historical case, land inside the skill installation itself); this script
# makes the location mechanical and reproducible.
#
# Resolution order (first match wins):
#   1. --runs-root <dir>       explicit flag
#   2. $DUAL_ENGINE_RUNS_DIR   environment override
#   3. <git toplevel of $PWD>/.dual-engine/runs   (anchors to the project root,
#                                                  independent of the subdirectory
#                                                  the session happens to run in)
#   4. $PWD/.dual-engine/runs  (only when not inside a git repository)
#
# Usage:
#   new-run.sh --slug <short-kebab-slug> [--runs-root <dir>]
#
# Output:
#   Prints the ABSOLUTE path of the created run directory on stdout (one line,
#   nothing else). Diagnostics go to stderr.
#
# Behavior notes:
#   - Timestamp format is fixed: <YYYYMMDDTHHMMSS> local time (e.g. 20260711T093015).
#   - The slug is normalized to kebab-case ([a-z0-9-]); an empty result is an error.
#   - On the FIRST creation of the runs root, a `.gitignore` (ignore-all) is
#     dropped inside it so artifacts stay out of version control by default.
#     Existing runs roots are left untouched — delete or edit that file if you
#     want to commit run artifacts.
#   - Refuses to create the run directory inside the plugin installation itself.
#
# Exit codes:
#   0  success
#   2  usage / argument error
#   3  refused: resolved location falls inside the plugin/skill installation

set -euo pipefail

SLUG=""
RUNS_ROOT_FLAG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --slug)      SLUG="${2:-}"; shift 2;;
    --runs-root) RUNS_ROOT_FLAG="${2:-}"; shift 2;;
    -h|--help)   sed -n '2,37p' "$0"; exit 0;;
    *) echo "new-run: unknown arg: $1" >&2; exit 2;;
  esac
done

# --- normalize slug to kebab-case -------------------------------------------
if [[ -z "$SLUG" ]]; then
  echo "new-run: --slug <short-kebab-slug> is required" >&2
  exit 2
fi
SLUG="$(printf '%s' "$SLUG" \
  | tr '[:upper:]' '[:lower:]' \
  | sed -e 's/[^a-z0-9]/-/g' -e 's/--*/-/g' -e 's/^-//' -e 's/-$//')"
if [[ -z "$SLUG" ]]; then
  echo "new-run: slug is empty after normalization (use letters/digits/hyphens)" >&2
  exit 2
fi

# --- resolve the runs root ---------------------------------------------------
abspath() {
  # Print the physical absolute path of $1 (which may not exist yet).
  local target="$1" dir base
  case "$target" in
    /*) ;;
    *) target="$PWD/$target";;
  esac
  dir="$(dirname "$target")"
  base="$(basename "$target")"
  if [[ -d "$target" ]]; then
    (cd "$target" && pwd -P)
  elif [[ -d "$dir" ]]; then
    printf '%s/%s\n' "$(cd "$dir" && pwd -P)" "$base"
  else
    # Parent does not exist yet either; return the lexically joined path.
    printf '%s\n' "$target"
  fi
}

if [[ -n "$RUNS_ROOT_FLAG" ]]; then
  RUNS_ROOT="$(abspath "$RUNS_ROOT_FLAG")"
  RESOLVED_BY="--runs-root flag"
elif [[ -n "${DUAL_ENGINE_RUNS_DIR:-}" ]]; then
  RUNS_ROOT="$(abspath "$DUAL_ENGINE_RUNS_DIR")"
  RESOLVED_BY="DUAL_ENGINE_RUNS_DIR env var"
elif TOPLEVEL="$(git rev-parse --show-toplevel 2>/dev/null)" && [[ -n "$TOPLEVEL" ]]; then
  RUNS_ROOT="$TOPLEVEL/.dual-engine/runs"
  RESOLVED_BY="git toplevel ($TOPLEVEL)"
else
  RUNS_ROOT="$(cd "$PWD" && pwd -P)/.dual-engine/runs"
  RESOLVED_BY="\$PWD (not a git repository)"
fi

# --- guard: never write inside the plugin installation ----------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
PLUGIN_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd -P)"   # scripts -> deliberate -> skills -> plugin root
case "$RUNS_ROOT/" in
  "$PLUGIN_ROOT"/*)
    echo "new-run: refusing to create the run directory inside the plugin installation: $RUNS_ROOT" >&2
    echo "new-run: run from your project, or pass --runs-root / set DUAL_ENGINE_RUNS_DIR" >&2
    exit 3
    ;;
esac

# --- create the runs root (drop a default .gitignore on first creation) -----
if [[ ! -d "$RUNS_ROOT" ]]; then
  mkdir -p "$RUNS_ROOT"
  printf '*\n!.gitignore\n' > "$RUNS_ROOT/.gitignore"
  echo "new-run: created runs root with default .gitignore (delete it to track artifacts)" >&2
fi

# --- create the run directory (fixed timestamp format, collision-safe) ------
TS="$(date +%Y%m%dT%H%M%S)"
RUN_DIR="$RUNS_ROOT/$TS-$SLUG"
if [[ -e "$RUN_DIR" ]]; then
  n=2
  while [[ -e "$RUN_DIR-$n" ]]; do n=$((n + 1)); done
  RUN_DIR="$RUN_DIR-$n"
fi
mkdir -p "$RUN_DIR"

echo "new-run: resolved via $RESOLVED_BY" >&2
printf '%s\n' "$RUN_DIR"

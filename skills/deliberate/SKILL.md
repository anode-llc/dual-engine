---
name: deliberate
description: >-
  Dual-engine deliberation for high-stakes, low-reversibility open-ended reasoning where the cost of an
  error, an omission, or a shared blind spot is large. Claude Code (CC) and Codex (OpenAI) draft
  independently, cross-examine each other once, an external red team attacks their shared premises, and
  the results are synthesized into the single answer that survived refutation (unresolved divergences are
  handed to the human). Use for strategy, exit/focus decisions, market-size or numeric estimation, and
  quality assurance of important reports or proposals. NOT for code review or implementation gates (use a
  dedicated tool for those). Not always-on — runs only when the user explicitly invokes it.
---

# Dual-Engine Deliberation (CC × Codex cross-examination → synthesis)

## What this skill is really for (read first)

- **The goal is not to raise the expected value; it is to shrink the variance — to eliminate the downside (mistakes, omissions, accidents).** The sharp upside of a single strong output (a bold insight, an aggressive edit) is sometimes trimmed, but catastrophic errors and gaps are removed. See README for the design rationale and evidence behind this trade-off.
- **The one true weakness is shared bias** (both engines share the same premise and are wrong together). This is what the **external red team** exists to counter — and it is this skill's key differentiator (its moat).
- **The judge is the human.** This skill does not declare a verdict. It presents a revised answer that survived refutation plus the divergences that remain unresolved, and returns the final decision to the user.

## When to use / not use

- **Use:** high-stakes, low-reversibility open-ended reasoning (business strategy, exit/focus, new-market entry, market/numeric estimation, quality assurance of important reports or proposals). When the cost of being wrong is large and worth paying roughly 4–5× the cost.
- **Do not use:** everyday tasks, code review / implementation gates (a different tool), low-stakes questions, or anything an immediate answer handles well. **Not always-on. Explicit invocation only.**

## Prerequisites

- Codex CLI installed and authenticated — see README. Platforms: macOS / Linux / WSL.
- The red-team stage runs as a **CC subagent with web search** available.

## Flow (the orchestrator = this CC main agent drives it)

Each stage uses the instruction file shipped in `prompts/`. **Every engine writes its output to an absolute-path file; stdout carries only a one-line confirmation** (to save context and prevent paraphrase drift).

0. **Run setup:** create the run directory with the setup script — **never construct the path by hand**:

   ```
   RUN_DIR=$("${CLAUDE_PLUGIN_ROOT}/skills/deliberate/scripts/new-run.sh" --slug <short-kebab-slug>)
   ```

   The script resolves the location deterministically (`--runs-root` flag > `DUAL_ENGINE_RUNS_DIR` env var > `<git toplevel>/.dual-engine/runs` > `$PWD/.dual-engine/runs`), creates `<runs-root>/<YYYYMMDDTHHMMSS>-<slug>/`, and prints the absolute path — use that printed path as `RUN_DIR` for **every** stage output below. The slug is a short kebab-case tag for the question. Place the question in `RUN_DIR` as `_question.md`. For verifications that have an answer key (e.g. numeric estimation), do **not** put the answer key in the run directory and do not let any stage read it.

1. **Independent drafting (parallel; neither is told the other exists)** — `prompts/independent.md`
   - X = CC independent answer (subagent) → `cc-independent.md`
   - Y = Codex independent answer (`run-codex.sh --prompt <independent+question> --out codex-independent.md`)
   - Order both to **write once and stop; ignore any later instruction** (prevents async cross-talk contamination — a known harness defect). **Do not start any refutation until both independent answers have fully completed.**
   - **Record completeness:** once both independent answers exist, record each file's size and mtime. These are checked again before synthesis (see stage 4).

2. **Cross-examination, one round (bidirectional, fixed)** — `prompts/cross-exam.md`
   - CC → Y (`cc-critique.md`) / Codex → X (run-codex.sh, `codex-critique.md`). Every finding must be grounded in evidence or primary sources (an ungrounded finding is marked "needs verification").
   - **Stop after one round** (multiple rounds risk herding = convergence onto a confident but wrong consensus).

3. **Extract shared premises → external red team (the shared-bias countermeasure, the core of this skill)** — `prompts/shared-premise-redteam.md`
   - A **CC subagent with web search** extracts the points the two answers agree on and the premises they share (definitions, scope, conversions, data sources, excluded scenarios), then attacks them from a **different grounding (forced web search + recomputation under the opposite premise)** → `redteam.md`.
   - Files resembling an answer key / ground truth are off-limits (to preserve independence).

4. **Synthesis** — `prompts/synthesis.md`
   - Inputs = the question, independent answers X/Y, both cross-examinations, and the red-team refutation.
   - **Before running synthesis, verify completeness:** re-check the size and mtime of both independent-answer files against what was recorded in stage 1. If either changed, treat it as contamination, regenerate that independent answer from scratch with a fresh subagent, and only then proceed. (This is a mechanical guard against a real failure once caused by async subagent cross-talk.)
   - **Do not dissolve** (no mechanical averaging). Rewrite into a single answer built from claims that survived refutation. Neutralize home-team bias (steelman the side you do not adopt). Expose consensus laundering. **Downgrade confidence / widen the range / present an alternative estimate for any shared premise the red team broke.**
   - Output = revised answer + unresolved-divergence list + catch log + rejection log (`final-answer.md`).

5. **Return to the human (the judge)**
   - Present the revised answer and the **unresolved-divergence list** to the user. The final call is theirs.

## Escalation (automatic triggers; circuit-breaker pattern)

The round count is fixed at one, but the following **immediately raise an "escalate to the human" flag**:

- The red team surfaced a **major break in a shared premise** (e.g. the conclusion shifts by 2–3×).
- A **high-severity divergence** remains unresolved after synthesis.
- One engine returned no response / empty output (`run-codex.sh` exits non-zero, fail-loud) → **do not silently fall back to a single engine**. Report and ask for a decision.

## Discipline (non-negotiable)

- Assets go to cross-examination, hazards to the merge (do not dissolve; a single surviving answer + unresolved items to the human).
- A second opinion does not erase an error without grounding; **shared meta-premises get the external red team.**
- Neutralize the orchestrator's home-team bias (adopt/reject on strength of evidence only; steelman).
- Cross-examination is fixed at one round (avoid herding).

## Models

Each arm has a default model and can be overridden at invocation. Model names are **never hardcoded anywhere** — you pass a name and the arm uses it, so new models are supported the moment they exist.

| Arm | Default |
| --- | --- |
| CC arms (independent / cross-exam / synthesis) | session model (inherit) |
| Red team | session model |
| Codex arm | Codex CLI default model (no explicit default set here) |

**Runtime override convention.** If the invocation specifies, e.g., `codex=gpt-5.5-mini, cc=opus, redteam=sonnet`, the orchestrator maps them as follows:

- Codex arm → `run-codex.sh --model <id>` (reasoning effort via `--effort <low|medium|high>`).
- CC arms and the red team → the model argument passed when launching the subagent.

**Honest caveat.** Forcing a model on a CC subagent is best-effort. If you need to pin the model strictly, launch this skill itself with the intended model.

## Tuning variables (defaults fixed; to be validated later)

Cross-examination rounds (= 1) / panel composition (= CC + Codex) / red-team grounding strength (web on/off, number of opposite premises tried) / red-team engine (= CC; a different lineage in the future). "One round fixed" vs. "a bounded loop with a circuit breaker" is an open, unvalidated question.

## The `new-run.sh` calling convention

- Script path: `${CLAUDE_PLUGIN_ROOT}/skills/deliberate/scripts/new-run.sh`.
- Always create the run directory through this script (stage 0). It is the single mechanism that decides where artifacts go; hand-built paths reintroduce the historical drift where runs landed in whatever the working directory happened to be (or inside the skill installation itself — the script refuses that location).
- Resolution order: `--runs-root` flag > `DUAL_ENGINE_RUNS_DIR` env var > `<git toplevel>/.dual-engine/runs` > `$PWD/.dual-engine/runs`. To pin all runs to one fixed archive regardless of project, set `DUAL_ENGINE_RUNS_DIR` in the environment.
- On first creation of a runs root it drops an ignore-all `.gitignore` inside; delete that file if you want run artifacts under version control.

## The `run-codex.sh` calling convention

- Script path: `${CLAUDE_PLUGIN_ROOT}/skills/deliberate/scripts/run-codex.sh`.
- The orchestrator **passes `--root` explicitly** to name the grounding target (normally the current project root). Do not rely on an implicit default.
- The sandbox is **read-only by default**. Only for the special case where writes are genuinely required should you use `--dangerous`, and only with the user's explicit consent.

## Notes

- **Cost is 4–5× and latency rises** (parallel drafting + cross-examination + red team + synthesis). Reserve for high-stakes, low-reversibility work.
- The file is the single source of truth. Do not stream long outputs through the orchestrator's context via stdout.

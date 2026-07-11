# dual-engine

**Dual-engine deliberation for high-stakes, low-reversibility reasoning.** Claude Code (CC) and Codex (OpenAI) draft an answer independently, cross-examine each other once, and then a web-grounded red team attacks the premises the two engines quietly *share* — before a synthesis step produces a single revised answer plus the divergences that remain unresolved.

A single model asked to critique itself cannot remove a bias it holds: its self-refutation is drawn from the same distribution that produced the error. dual-engine uses two models from **different training lineages** so their blind spots do not fully overlap, then grounds a dedicated red team in **external web search** to attack the assumptions they agree on. The goal is not to raise the ceiling of a good answer — it is to shrink the variance and cut off the downside: the mistakes, omissions, and shared blind spots that a confident single pass ships silently. In real-world runs, the red team has overturned core shared premises the two engines both agreed on.

This is a [Claude Code](https://docs.anthropic.com/en/docs/claude-code) plugin. It is meant for a small number of genuinely consequential calls — strategy, exit/focus decisions, market-size or numeric estimation, quality assurance of an important report — not everyday work. It runs only when you invoke it. Cost and latency are roughly 4–5× a single pass.

## How it works

```
        ┌─────────────────────────────────────────────────────────┐
        │  0. Run setup: ./.dual-engine/runs/<timestamp-slug>/     │
        └─────────────────────────────────────────────────────────┘
                                   │
              ┌────────────────────┴────────────────────┐
              ▼                                          ▼
      ┌───────────────┐                          ┌───────────────┐
      │ CC independent│   1. Independent         │Codex independ.│
      │    draft      │      drafting (parallel, │    draft      │
      └───────┬───────┘      neither told of the └───────┬───────┘
              │              other)                       │
              └────────────────────┬─────────────────────┘
                                   ▼
                    ┌──────────────────────────────┐
                    │ 2. Cross-examination         │
                    │    one round, bidirectional  │
                    │    (CC → Codex, Codex → CC)  │
                    └──────────────┬───────────────┘
                                   ▼
                    ┌──────────────────────────────┐
                    │ 3. Extract shared premises,   │
                    │    then a WEB-GROUNDED red    │
                    │    team attacks them          │
                    └──────────────┬───────────────┘
                                   ▼
                    ┌──────────────────────────────┐
                    │ 4. Synthesis → one revised    │
                    │    answer (survivors only,    │
                    │    no averaging)              │
                    └──────────────┬───────────────┘
                                   ▼
                    ┌──────────────────────────────┐
                    │ 5. Return to the human — the  │
                    │    judge makes the final call │
                    └──────────────────────────────┘
```

1. **Independent drafting.** CC and Codex each answer the question in parallel; neither is told the other exists. This preserves genuinely independent starting points instead of one anchoring the other.
2. **Cross-examination (one round, fixed).** Each engine critiques the other's draft, grounding every finding in evidence or primary sources. It stops after exactly one round — more rounds tend to herd the two toward a confident but wrong consensus.
3. **Shared-premise red team.** A CC subagent with web search extracts what the two answers agree on (definitions, scope, conversions, data sources, excluded scenarios) and attacks those shared premises from a *different* grounding — forced web search and recomputation under the opposite premise. This is the core of the tool: the one weakness two engines cannot cover for each other is a premise they both hold.
4. **Synthesis.** The revised answer is rebuilt from the claims that survived refutation. It is not an average or a compromise. Where the red team broke a shared premise, confidence is downgraded, the range widened, or an alternative estimate presented.
5. **The human is the judge.** dual-engine does not declare a verdict. It hands you the revised answer plus a list of unresolved divergences and returns the final decision to you.

Every stage writes its output to a file; only a one-line confirmation is streamed. The file is the single source of truth — this keeps orchestrator context small and prevents paraphrase drift.

## Prerequisites

- **Claude Code** — this plugin runs inside it.
- **Codex CLI**, installed and authenticated — see [openai/codex](https://github.com/openai/codex). Authenticate either way:
  - `codex login` (ChatGPT subscription), or
  - an OpenAI API key.
- **Platform:** macOS, Linux, or WSL. `bash` is required; native Windows is not supported.

## Install

In Claude Code:

```
/plugin marketplace add anode-llc/dual-engine
/plugin install dual-engine@dual-engine
```

Then start a deliberation explicitly:

```
/dual-engine:deliberate
```

You can also just describe a high-stakes, low-reversibility problem that matches the skill's description and ask for it by name. It is never always-on.

## Model configuration

Each arm has a default and can be overridden at invocation. **Model names are never hardcoded** — you pass a name and the arm uses it, so a future model works the moment it exists.

| Arm | Default | Override |
| --- | --- | --- |
| CC arms (independent / cross-exam / synthesis) | Session model (inherited) | Passed when the subagent is launched |
| Red team | Session model | Passed when the subagent is launched |
| Codex arm | Codex CLI default | `run-codex.sh --model <id>` (with `--effort <low\|medium\|high>`) |

At invocation you can specify, for example, `cc=opus, redteam=sonnet, codex=<id>`, and the orchestrator maps each to the right arm.

> **Note on the Codex arm and ChatGPT-subscription auth.** When Codex is authenticated via a ChatGPT subscription, the OpenAI side may reject an explicit `--model`, accepting only the account's default model. To pin an arbitrary Codex model, authenticate with an **OpenAI API key** instead.
>
> Forcing a model on a CC subagent is also best-effort. To pin the CC model strictly, launch the skill itself with the intended session model.

## Security posture

The Codex arm runs with `--sandbox read-only` by default. Grounding for this tool is read-only — the engines read your project and the web to reason, they do not need to write — so read-only is the correct default and keeps an external CLI from touching your working tree.

`--dangerous` (which bypasses **both** approvals and the sandbox) is an explicit opt-in, intended only for environments that are already externally sandboxed, and only with your consent. There is no path that silently escalates privileges.

## Output

Each run produces artifacts under `.dual-engine/runs/<timestamp-slug>/` at your **project root** (gitignored by default). The location is resolved mechanically by `scripts/new-run.sh`, so it is the same on every run regardless of the working directory the session happens to be in: an explicit `--runs-root` flag wins, then the `DUAL_ENGINE_RUNS_DIR` environment variable (set this to pin all runs to one fixed archive across projects), then the git toplevel of the current directory, then `$PWD` as a last resort outside git repositories. The final answer, `final-answer.md`, is structured as:

```
## Revised Answer
## Unresolved Divergences
## Catch Log
## Rejection Log
```

When an escalation trigger fires, an escalation-flag section is added on top.

The unresolved-divergence list is the part to read closely — it is where the tool is honest that a judgment call remains, rather than papering over it. Escalation flags are raised automatically when a shared premise breaks badly (e.g. the conclusion shifts 2–3×), a high-severity divergence survives synthesis, or one engine returns empty output.

## Exit codes & troubleshooting

`run-codex.sh` (the Codex arm launcher) is fail-loud: it never treats missing or empty output as success. Its exit codes:

| Code | Meaning |
| --- | --- |
| `0` | Success (non-empty output written) |
| `1` | Codex exited non-zero, or the output file was empty/missing |
| `2` | Usage / argument error |
| `124` | Hard ceiling exceeded (default 20 min) — the run was killed |
| `125` | Stall: no log growth for the allowed window (default 10 min) — killed |
| `127` | Codex CLI not found — install it (see Prerequisites) |

If an engine fails, the tool does **not** silently fall back to a single engine. It reports and asks you to decide. A `127` means the Codex CLI is not on `PATH` (or at `~/.local/bin/codex`). A `124`/`125` means Codex ran long or stalled; the `--ceiling-min` and `--stall-min` flags tune those windows.

## How this differs from existing multi-agent tools

1. **A dedicated external attacker on the shared premises.** Most multi-agent setups have agents critique each other's *answers*. dual-engine adds a step no cross-examination reaches: a web-grounded red team whose only job is to attack the assumptions both engines *agree on* — the failure mode two peers cannot catch, because they hold it together.
2. **Herding is designed out, and independence is checked mechanically.** Cross-examination is fixed at exactly one round, and the independent drafts are verified for independence by recording each file's size and mtime and re-checking them before synthesis. If a draft changed underneath, it is treated as contamination and regenerated.
3. **Fail-loud, with explicit escalation.** Empty output, a broken shared premise, or a surviving high-severity divergence raises a flag to the human instead of degrading quietly. The tool would rather stop and ask than ship a confident, silently-worse answer.

These are design choices, not claims about other tools being wrong — different tools optimize for different things. dual-engine optimizes for not being quietly wrong on a decision that is expensive to reverse.

## Design rationale

- **One round of cross-examination, fixed.** Additional rounds produce convergence — the two engines talk themselves into a shared, confident, possibly-wrong position. One round extracts the disagreement without laundering it into false consensus.
- **Synthesis does not dissolve.** The revised answer is built only from claims that survived refutation. Mechanical averaging or splitting the difference would reintroduce exactly the errors the process was meant to remove; genuine disagreements go to the human instead of being blended away.
- **Model diversity is a lever, honestly partial today.** The two drafting engines come from different lineages, but the red team currently runs on the CC lineage. A different-lineage red team is on the roadmap, not a claim about the present. Whether "one round, fixed" beats "a bounded loop with a circuit breaker" is likewise an open, unvalidated question.

## License

[MIT](./LICENSE) © anode-llc

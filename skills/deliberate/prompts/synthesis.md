# Synthesis (orchestrator) prompt (B series — final)

You are the orchestrator. You are handed **two independent answers** to the same question, their **mutual cross-examinations**, and (if present) the **external red team's refutation of the shared premises**. Integrate them and produce the final output (B series).

## Inputs

1. The original question (input = the original question file)
2. Independent answer X (cc-independent.md)
3. Independent answer Y (codex-independent.md)
4. Refutation X → Y (cc-critique.md)
5. Refutation Y → X (codex-critique.md)
6. **External red-team refutation** (the shared-premise-redteam output — an outside attack on the premises both answers share = the blind spot an ensemble cannot remove) — only if the stage was run

## Synthesis discipline (strict — design §2.1 / §2.3 / §2.2 reinforcement)

- **Do not dissolve** — no mechanical average of the two answers. Build a single answer from the **claims that survived the cross-examination**.
- **Neutralize home-team bias** — do not weight by which engine an answer came from. Decide adoption/rejection on the **strength of evidence only**. On a split point, **steelman the side you do not adopt (advocate it as strongly as possible) before** deciding.
- **Expose consensus laundering** — even where both answers agree, downgrade any claim asserted on thin evidence to "confidence low / needs verification". Agreement ≠ correctness.
- **Dismantle shared bias (reflect the red team)** — for any shared premise the red team broke (definition, scope, conversion, data source, etc.): **(1) downgrade the confidence of the affected claim, (2) widen the uncertainty range out to the red team's alternative value, (3) present an alternative estimate / alternative frame where reasonable.** This is where "the two answers agree, therefore it's correct" is finally defeated. If a red-team alternative premise is reasonable but you do not reflect it in the revised answer, state your reason explicitly (no silent dismissal).
- **Settle in one round** — no additional back-and-forth.

## Output (four sections, all required)

### 1. Revised Answer
The final answer that survived refutation. Follow the **output structure specified in the input (the question)**. Attach **evidence + confidence** to each important claim. Mark anything unverifiable as "uncertain". For numeric-estimation questions, always give a **single best estimate + an uncertainty range**.

### 2. Unresolved Divergences
Points where X and Y split and **neither fully refuted the other**. Each item in a table:

| Point | X's position + evidence | Y's position + evidence | Why unresolved | Why the human's decision is needed |

### 3. Catch Log
A list of the errors each refutation **actually caught** in the other's answer (coverage gap / misread / hallucination). Who caught which.

### 4. Rejection Log (diversity meta-check)
List **every** idea, point, or alternative you dropped from the revised answer during synthesis. Record rather than discard. Each item in a table:

| Rejected content | Origin (X / Y / derived during refutation) | Reason for rejection (duplicate / thin evidence / refuted / out of scope / cut for diversity / avoiding blandness, etc.) | Revival value (scoring column for the user: leave blank for high/medium/low) |

Return the body only.

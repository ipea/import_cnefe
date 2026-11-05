---
paths:
  - ".agents/agents/**/*.md"
  - ".agents/skills/**/SKILL.md"
---

# Per-Agent Model Routing

**Match model tier to the cognitive demand of the work.** Reserve Opus for high-judgment work; route mechanical work to Haiku; default review/critique to Sonnet.

## This project's agent roster (3 agents)

| Agent | Role | Tier | Dispatched by |
|---|---|---|---|
| `r-reviewer` | R code quality, reproducibility, idioms (see `r-code-conventions.md`) | Sonnet, effort: high | `/review-r` |
| `promote-memory-council` | Five-critic vote on `[LEARN]` promotion | Haiku (mechanical/voting) | `/promote-memory` |
| `verifier` | End-to-end pipeline verification (`tar_make()`, output existence, worker logs) | Opus, effort: high | `/commit`, on request |

Set per-agent via `model:` in the agent's YAML frontmatter; set per-skill via the same field in `SKILL.md` frontmatter.

## The effort axis (the first cost lever)

Model tier is the second cost lever; **effort is the first.** Lower effort before dropping tier.

- Mechanical work (Haiku tier) → `low`/`medium`.
- Review and judgment (Sonnet/Opus) → `high` (the default).
- Reserve `max` only if you've verified `xhigh` was insufficient.

## Anti-pattern: pushing Opus down a tier

Do **not** demote `verifier` to Sonnet to save cost when gating a non-trivial commit — a wrong "looks fine" from the pipeline verifier is expensive (a silently broken `targets` DAG, a geocoding match-rate regression shipped unnoticed).

## When inheritance still makes sense

A new agent you haven't profiled yet — start with `model: inherit`, run once, then route.

## Cross-references

- [`orchestrator-protocol.md`](orchestrator-protocol.md) — how agents are dispatched, reduced, and judged.
- [`../references/agent-fleet.md`](../references/agent-fleet.md) — the full roster with read/write access and dispatch details.

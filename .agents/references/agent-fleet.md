# Agent Fleet Manifest

The 3 specialist subagents in this project, what each is for, the model tier it runs at ([`model-routing.md`](../rules/model-routing.md)), and which skill dispatches it. Reviewers are **read-only** (they report findings); only a fixer would edit files, and none of the current roster does.

> **Keep this in sync** with `.agents/agents/*.md` frontmatter (`model:`/`effort:`) and with `model-routing.md` when the roster changes.

## High-judgment tier — Opus, effort: high

| Agent | Role | Read/Write | Dispatched by |
|---|---|---|---|
| `verifier` | End-to-end pipeline verification: `targets::tar_make()` succeeds, csv/parquet outputs exist for every UF × year × file type | read-only | `/commit`, on request |

## Review / critique tier — Sonnet, effort: high

| Agent | Role | Read/Write | Dispatched by |
|---|---|---|---|
| `r-reviewer` | R code quality, reproducibility, `targets` idioms, CNEFE ingestion pitfalls | read-only | `/review-r` |

## Mechanical / voting tier — Haiku

| Agent | Role | Read/Write | Dispatched by |
|---|---|---|---|
| `promote-memory-council` | Five-critic vote on `[LEARN]` promotion (generality/staleness/redundancy/evidence/format) | read-only | `/promote-memory` |

## Cross-references

- [`../rules/model-routing.md`](../rules/model-routing.md) — the tiering rationale.
- [`../rules/orchestrator-protocol.md`](../rules/orchestrator-protocol.md) — how the fleet is fanned out and reduced.
- [`orchestration-schemas.md`](orchestration-schemas.md) — the `FINDING`/`SCORECARD` shape a reviewer returns.

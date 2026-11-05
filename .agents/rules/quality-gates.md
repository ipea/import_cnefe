---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Quality Review & Scoring Rubrics

> **Framing:** Thresholds here are **advisory only**, applied by judgment inside the `/review-r` and `/commit` skills — there is no `quality_score.py`-style scoring script and no pre-commit hook in this repo beyond `.agents/hooks/git-guardrails.py` (a `PreToolUse` hook that blocks a small set of destructive git commands and warns on hardcoded machine paths). Don't claim enforcement that doesn't exist; a direct `git commit` is never blocked on these thresholds.

## Thresholds

- **80/100 = Commit** -- good enough to save
- **90/100 = Merge to main** -- outputs ready for downstream consumers
- **95/100 = Excellence** -- aspirational

## `targets` Pipeline Code (`R/`, `_targets.R`)

| Severity | Issue | Deduction |
|----------|-------|-----------|
| Critical | `tar_make()` fails for the touched target | -100 |
| Critical | New hardcoded absolute path | -20 |
| Critical | Missing/duplicated UF in outputs, or columns mislabeled (positional rename against a changed source header) | -20 |
| Major | IBGE codes/CEP coerced to numeric (leading zeros lost) | -15 |
| Major | Coordinate parsing change without NA-share + bounding-box report | -10 |
| Major | `library()`/`require()` inside an `R/` function body | -10 |
| Minor | Long lines (>100 chars) without a math-comment justification | -1 |
| Minor | Missing Roxygen `@param`/`@return` on a new exported-style function | -1 |

## Enforcement (the `/review-r` and `/commit` skills)

- **Score < 80:** `/commit` halts and lists blocking issues. Override with an explicit signal ("commit anyway") + reason, logged in the commit body.
- **Score < 90:** Allowed, with a warning and recommendations.
- **Direct `git commit`:** unenforced beyond `git-guardrails.py`'s narrow destructive-command/hardcoded-path checks — there is no repo-wide pre-commit quality gate. If you want one, it would need to be built (see `[LEARN]` note left for this in `MEMORY.md` if raised).

## Quality Reports

Generated **only at merge time**, using `templates/quality-report.md`. Save to `quality_reports/merges/YYYY-MM-DD_[branch-name].md`.

## Tolerance Thresholds (pipeline reruns)

See `replication-protocol.md` for the tolerance contract used when a refactor's rerun is compared against a prior run's saved outputs (row counts per UF, lat/lon NA share, column schema).

---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Pipeline Orchestrator (Simplified)

**For `targets` pipeline code (`R/`, `_targets.R`)** — use this simplified loop instead of the full multi-agent orchestrator in `orchestrator-protocol.md`.

## The Simple Loop

```
Plan approved → orchestrator activates
  │
  Step 1: IMPLEMENT — Add/edit target(s) in _targets.R and the backing R/ function(s)
  │
  Step 2: VERIFY — Run the pipeline, check outputs
  │         targets::tar_make() completes without error for the touched target(s)
  │         targets::tar_visnetwork() / tar_outdated() shows no unintended downstream invalidation
  │         parquet outputs land in data/parquet/cnefe/{year}/{file}/ (27 UFs each); faces in data/parquet/faces/{year}/ (1 file per year)
  │         Row counts per UF + lat/lon NA share (before vs. after) reported, not silently changed
  │         If verification fails → fix → re-verify
  │
  Step 3: SCORE — Apply quality-gates rubric (review-r checklist)
  │
  └── Score >= 80?
        YES → Done (commit when user signals)
        NO  → Fix blocking issues, re-verify, re-score
```

**No 5-round loops. No multi-agent reviews. Just: write, run, verify, done.**

## Verification Checklist

- [ ] `targets::tar_make()` completes without error for the affected target(s) (use `names = tar_name()` scoping to avoid a full-pipeline rerun during iteration)
- [ ] No orphaned/broken downstream targets (`targets::tar_outdated()` reflects only the intended invalidation)
- [ ] All packages referenced via `pkg::fun()` inside `R/` (see `r-code-conventions.md` §1)
- [ ] No new hardcoded absolute paths
- [ ] One csv + one parquet per UF × year × file type (`arquivos`, `coordenadas`) at the expected path
- [ ] For parsing/rename changes: row counts, column names and lat/lon bounding box reported before vs. after, not just changed silently

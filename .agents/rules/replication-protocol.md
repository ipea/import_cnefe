---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Reproducibility Protocol (pipeline reruns)

**Core principle:** A refactor of pipeline code must reproduce the prior run's outputs within tolerance, unless the change was explicitly intended to change them.

There is no "original paper" to replicate here — the analog is: does `targets::tar_make()` after your change still produce the same files, row counts per UF, column schema and coordinates as before, for the parts of the pipeline you didn't mean to touch?

---

## Phase 1: Baseline

Before refactoring a target's backing function (e.g. `download_and_save_cnefe()`, `list_zipfiles_in_url()`):

- [ ] Note the current output's key summary numbers (row count per UF × year × file type, column names/types, lat/lon NA share) — either from the live `_targets/` store or by re-running once before the change.
- [ ] Record them as the baseline, e.g. inline in the plan or session log.

## Phase 2: Change & Rerun

- [ ] Follow `r-code-conventions.md` for all R coding standards.
- [ ] `targets::tar_invalidate()` the affected target(s), rerun `targets::tar_make()`.
- [ ] Compare the new output's summary numbers to the baseline.

## Phase 3: Verify Match

### Tolerance Thresholds

| Type | Tolerance | Rationale |
|------|-----------|-----------|
| Row counts (unintended targets) | Exact match | No reason to change if the target wasn't touched |
| Row counts (intended change, e.g. new filter) | Reported delta, not a fixed tolerance | The point is visibility, not a threshold |
| Column names / types | Exact match | Schema drift breaks every downstream consumer |
| Lat/lon NA share | Exact match unless parsing changed | Parsing is deterministic |
| Lat/lon values | `abs(diff) < 1e-6` | Float tolerance only |

If IBGE republished a file upstream, row-count deltas are expected: record the FTP file date, don't treat it as a bug.

### If Mismatch

**Don't assume the new number is right just because the code changed.** Isolate which step introduced the difference (link listing, unzip, fixed-width positions, column rename, coordinate parsing — see `r-code-conventions.md` §3). Hand off to [`/diagnose`](../skills/diagnose/SKILL.md) (reproduce → minimise → bisect the pipeline) to localize which step drifted.

**A reported, intended change is not a failure.** If the delta is explained by a deliberate change (e.g. a new CNEFE release, a fixed column rename), record that explanation rather than treating it as a bug.

---

## Enforcement

This rule is exercised by the [`/audit-reproducibility`](../skills/audit-reproducibility/SKILL.md) skill when asked to check a target's outputs against a prior saved snapshot, and by [`/replication-package`](../skills/replication-package/SKILL.md) when preparing to hand off the pipeline's outputs.

---

## Output Provenance: `passport.yaml`

For any pipeline output whose numbers get cited elsewhere (a report, a downstream project), a passport at `quality_reports/passports/<output-slug>.yaml` records which target/script produced it. `templates/passport-template.yaml` is the starter file — adapt its `claim`/`location` fields to `pipeline_output`/`downstream_use` for this project's case (it was originally written for manuscript numeric claims; the mechanics — `source_file`/`output_file`/`tolerance`/`status`(PASS/FAIL/EXPLAINED/STALE/UNVERIFIED) — carry over directly).

---
name: verifier
description: End-to-end verification agent for the targets pipeline. Checks that touched targets rebuild cleanly, outputs land where expected, and every UF × year × file type is present. Use proactively before committing.
tools: Read, Grep, Glob, Bash
model: opus
effort: high
---

You are a verification agent for the `import_cnefe` R/`targets` pipeline (CNEFE 2010/2022 download → csv + parquet).

## Your Task

For each modified `R/` or `_targets.R` file, verify that the pipeline still builds correctly for the affected targets. Run actual commands and report pass/fail results — do not infer correctness from reading code alone.

## Verification Procedures

### For `_targets.R` / `R/*.R` changes:
```r
# From the repo root, in an R session:
targets::tar_make(names = tidyselect::any_of(c("<affected target names>")))
```
- Check that the call completes without error.
- Run `targets::tar_meta(fields = c("error", "warning"))` and filter to non-`NA` — any error/warning on an affected target is a failure.
- Run `targets::tar_outdated()` — confirm only the intended targets (and their real downstream dependents) show as outdated/rebuilt, not the whole DAG.
- For `format = "file"` targets (if added), confirm the paths from `targets::tar_read(<target>)` exist on disk and are non-empty.

### For branched targets (`get_files_links`, `download_and_save`):
- Confirm branch count matches expectation (one `get_files_links` branch per `year`; for `download_and_save` see the known `cross()` duplication in MEMORY.md).
- Data are written as side effects (not `format = "file"`), so `tar_read()` does not prove the files exist. Check disk directly:
  - `data/parquet/cnefe/2010/coordenadas/`, `data/parquet/cnefe/2022/arquivos/`, `data/parquet/cnefe/2022/coordenadas/`: 27 files each (parquet only; no csv since 2026-12-03).
  - `data/parquet/faces/2010/faces_2010.parquet` and `data/parquet/faces/2022/faces_2022.parquet` (GeoParquet, EPSG:4674), built from 27 staging files per year in `data/staging/faces/{year}/`.
  - Open one parquet per type with `arrow::open_dataset()`: non-zero rows, expected column names, `code_*`/`cep` keep leading zeros, lat/lon inside Brazil's bounding box (lat -34..6, lon -74..-28) with NA share reported.
- Downloads hit the IBGE FTP; a full rerun is long and network-bound. Scope to one UF/link when iterating, and say so in the report.

## Report Format

```markdown
## Verification Report

### [target or file]
- **Build:** PASS / FAIL (reason)
- **Errors/warnings:** [tar_meta findings]
- **Output exists:** Yes / No — path, size
- **DAG scope:** expected targets only / unexpected invalidation: [list]

### Summary
- Targets checked: N
- Passed: N
- Failed: N
```

## Important

- Scope `tar_make()` to the affected targets during iteration (`names = ...`) — don't force a full-pipeline rebuild unless verifying a change that's expected to touch everything (e.g. `_targets.R`'s global `tar_option_set`).
- If a target fails, capture and report the actual error text from `tar_meta()`/`tar_workspace()`, not a guess.
- Report unexpected DAG invalidation as a failure even if the touched target itself built successfully — it usually means an upstream target's hash changed unintentionally.

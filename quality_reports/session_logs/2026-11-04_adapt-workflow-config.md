# Session Log: 2026-11-04 — Install and adapt workflow config for import_cnefe

## Goal
Install the Claude Code academic workflow in `import_cnefe` and adapt it to this R/`targets` CNEFE download pipeline. Plan: `quality_reports/plans/mighty-cooking-rossum.md` (APPROVED).

## Decisions
- The workflow files were absent from the repo, despite the request saying they were there. User chose: **full copy from `../aoplanduse`** (already pruned to 15 skills, 3 agents, 11 rules), then re-adapt.
- User chose: pipeline bugs are **flagged only** (⚠️ in AGENTS.md + MEMORY.md), not fixed.
- An adversarial plan review found 6 skill files the draft missed, and showed the `.gitignore`/state concern was unnecessary. Both folded into the plan.
- `.agents/settings.json` is left inert. Claude Code reads only `.claude/`, and the global hooks already run; activating it would double-fire them.
- `CLAUDE.md` = `@AGENTS.md` (the `ipeadatalake` pattern), so Claude Code reads the contract.

## Done
- Copied `.agents/`, `templates/`, `quality_reports/` skeleton.
- Re-adapted 13 files (rules, verifier, agent-fleet, quick ref, 6 skills). `r-code-conventions.md` was rewritten around CNEFE ingestion pitfalls.
- Wrote AGENTS.md (function-level pipeline walkthrough, 6 ⚠️ issues), CLAUDE.md, MEMORY.md.

## Verification
- File counts match the plan: skills 15, agents 3, rules 11, references 5, hooks 7, templates 8.
- Domain sweep: no aoplanduse/RAIS/H3/crew/figures leftovers (2 generic hits).
- Every function, target and code fragment cited in AGENTS.md was found by grep in `_targets.R`/`R/`.
- Outputs on disk: 27 parquet files per year × type, including `17_TO` in both 2022 folders.
- Pipeline not run: config-only change. Reported as skipped.

## Open
- Parquet column types checked with R 4.3.2: 2022 `cep` and codes are int32/int64 (leading zeros lost); 2010 codes are strings. Added to ⚠️5 and MEMORY.
- Proposed follow-ups: a `validate_cnefe` target, `format = "file"` outputs, the `cross()` → `map()` fix.

---

# Part 2: CEP / code types fix (plan `2026-11-04_cep-code-types.md`, APPROVED)

## Decisions
- User: all codes + CEP become character in both years; include the `cross()` → `map()` fix.
- Reviewer: AC alone can't show leading-zero loss, so a synthetic fread check was added. `code_address` stays integer (row ID).
- Mid-run discovery: IBGE moved `Arquivos_CNEFE/UF/` to `Arquivos_CNEFE/CSV/UF/`. The 404 page overwrote the raw AC zip, which was restored (byte-identical size). User chose a URL fix + a 404 guard using **httr2** (installed 1.3.0; curl 8.1.0, rlang 1.3.0, lockfile R 4.3.2).
- New finding, flagged only: 2010 lon is about 100% NA (`O` hemisphere vs parzer's `W`). Recorded as AGENTS.md ⚠️7.

## Verification (AC smoke test, run outside targets)
- Leading-zero check TRUE. Links: 27 (2010) + 54 (2022) from the new URL.
- Guard: the old URL errors with `HTTP 404`; the raw zip is unchanged; no `.part` left.
- All 3 AC files: nrow identical (283,321 / 410,524 / 410,524), codes + `cep` are `string`, 0 CEPs with ≠ 8 characters, other columns unchanged, 2022 lat/lon sums identical.
- 0 fread warnings; 487,934 parzer warnings (⚠️7, pre-existing).
- **Not run:** the full `tar_make()`. All other UFs in `data/` still have the old types.

---

# Part 3: 2010 lon fix + full rebuild

## Decisions
- User: "Fix lon, then rebuild". Fix: `sub("O\s*$", "W", lon)` before `parzer::parse_lon`. AC smoke: lon NA 100% → 204,612 (= lat NA); 4/78,709 implausible upstream points kept (⚠️8).

## Rebuild
- Pre-rebuild snapshot: 81 parquet (27 × 3). AC 2010 was already rebuilt by the smoke test, so its before/after lon is not a real comparison.
- `tar_make()` exit 0, 10.97 h (2010 branch 10.46 h, 2022 branch 30 min); 2 `download_and_save` branches; "50 or more warnings" (parzer blank-field noise expected).
- Post-rebuild verification (`verify_all.R after`):
  - 81 parquet + 81 csv (27 × 3). Code columns string in all 81 files. 0 CEPs with nchar ≠ 8 (SP included). lat NA unchanged in all files.
  - nrow equal in 80/81. Exception: 2022 `arquivos` RO, 502,329 → 965,370. The new zip holds one `11_RO.csv` dated 2024-06-11, so this is most likely an IBGE re-release (unverified).
  - 2010 lon NA now equals lat NA ± 1–16 rows per UF. Most 2010 rows have no coordinates in the source.
  - Current branches have no errors in `tar_meta`. Older metadata rows still show errors from previous runs.
  - **New ⚠️9 (flagged, not fixed):** `2010/17.parquet` (TO) has 81,552,176 rows, more than the whole of SP. The 2010 temp `.txt` files are never deleted, and `grepl("17", files)` matches other UFs' files. The TO branch alone took about 10 h. The same row count was there before the rebuild.

## Follow-up: TO inflation investigated
- `tempdir()` is not cleaned during the run; R removes it at exit (0 leftover .txt files). The trigger is the full-path `grepl("17")` matching the username `r1701707`. 81,552,176 = 80,958,864 (other UFs) + 593,312 (TO). Fix not applied.

---

# Part 4 (2026-11-05): Pipeline redesign (plan `2026-11-05_pipeline-redesign.md`, APPROVED)

## Decisions
- One `clean_save` branch per UF, covering all years. `UFs_vec` comes from enderecobr (0.6.1). A download rerun re-downloads all 81 zips.
- User asked for arrow/duckdb instead of readr for the 2010 `.txt` files. Arrow has no fixed-width reader, so DuckDB 2.0.0 reads each line as one column and cuts fields with `substr`. All 2010 columns are now character except lat/lon.
- Adversarial review led to: `req_retry`, failure detection by response class, `file.rename`, a 1-file-per-zip assertion, a `uf_zips` selector target, and a `\x1f` delimiter built in R.
- targets updated 1.7.0 → 1.12.0 to match renv.lock.

## Verification so far
- AC smoke test (`clean_save("AC", …)`, 1.6 min):
  - 2022 arquivos and coordenadas are identical to before;
  - 2010 nrow is equal, and 0 values differ in any column;
  - readr had dropped 173 values in its guessed columns, now kept (e.g. 122 `identificacao_domicilio_coletivo`, 12 `nom_comp_elem5`);
  - one literal "NA" string in `modificador_numero` is now kept;
  - 0 temp dirs left behind.
- Guard: the old 404 URL makes the target error; the zip's md5 is unchanged; no `.part` left.
- Full `tar_make()`: running.
- User added crew (8 local workers), and fixed `iteration`. I added `SET threads = 2` and hardened the temp cleanup (`force = TRUE`, plus a warning if the dir survives). Tested on AC: 0 temp dirs left, both on success and after a forced error.
- Environment fixes:
  - targets 1.12 hit a menu() prompt and could not parse Latin-1 strings in the old meta. Fixed by removing `_targets/meta/{process,meta,progress}` (backups in the scratchpad).
  - crew/tarchetypes had been installed into the personal library and were re-installed into renv.
  - `renv::snapshot()` downgraded the lock to the older library versions; it was restored byte for byte. The lock already lists all new packages.
- **Full run:** 2.3 h, 27 `cleaned_cnefe` branches, 0 errors. The download was skipped: it had completed at 13:08 in the stopped run.
  - 2nd `tar_make()`: 0 outdated.
  - After deleting the AC coordenadas parquet: only `cleaned_cnefe` was outdated, and 1 branch was rebuilt in 2.5 min.
- **verify_all:**
  - 81 parquet + 81 csv, all rebuilt today;
  - codes string, 0 bad CEPs;
  - nrow equal in 80/81; TO 2010 is 81,552,176 → 593,312 (as predicted);
  - bbox unchanged.
  - One 2 GB `26.txt` was left in `Rtmp*` by the killed run (on.exit never ran) and has been removed. This run left none.
- Not committed.

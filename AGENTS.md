# AGENTS.md

**Project:** import_cnefe **Institution:** IPEA (Instituto de Pesquisa Econômica Aplicada) **Branch:** main

------------------------------------------------------------------------

## What this project does

`import_cnefe` downloads the IBGE **CNEFE** (Cadastro Nacional de Endereços para Fins Estatísticos) for the 2010 and 2022 Censuses, by UF, from `ftp.ibge.gov.br`. It writes each file as `.parquet`, with standardized column names (csv output dropped 2026-12-03).

The pipeline is an R [`targets`](https://books.ropensci.org/targets/) workflow (`_targets.R`), with `renv` for dependencies (R 4.3), `httr2`/`rvest`/`RCurl` for download and link scraping, and `duckdb`/`data.table`/`arrow` for reading and writing. The UF branches run in parallel through `crew`.

------------------------------------------------------------------------

## Core Principles

- **Plan first.** Enter plan mode before non-trivial tasks and save plans to `quality_reports/plans/`.
- **Verify after.** After any pipeline change, run the affected `targets::tar_make()` scope. Confirm the 27 UFs × year × file type exist on disk (see `.agents/agents/verifier.md`).
- **The `targets` DAG is the single source of truth.** `_targets.R` + `R/*.R` define what gets built. The data files themselves are written as side effects and are not tracked by `targets` (see ⚠️6).
- **Minimal interventions.** Change only what the request requires. Flag the bugs you find (⚠️ here and in MEMORY.md); don't silently fix them.
- **Quality gates are advisory.** See "Quality" below.
- **`[LEARN]` tags.** When corrected, save `[LEARN:category] wrong → right` to [MEMORY.md](MEMORY.md).

------------------------------------------------------------------------

## Folder Structure

```
import_cnefe/
├── AGENTS.md / CLAUDE.md        # This file / Claude Code entry point (imports AGENTS.md)
├── MEMORY.md                    # [LEARN] entries
├── .agents/                     # Rules, skills, agents, hooks (portable copy; see "Agent config" below)
├── _targets.R                   # Pipeline definition (source()s R/*.R)
├── _targets/                    # targets store
├── R/
│   ├── list_files_in_url.R      #   list_zipfiles_in_url(year): scrape FTP for .zip links
│   ├── download_raw_cnefe.R     #   download_raw_cnefe(links): parallel httr2 download of all zips
│   ├── clean_save.R             #   clean_save(uf, zips): unzip, read (DuckDB for 2010), write parquet
│   ├── utils.R                  #   detect_year_from_string(), extract_url()
│   └── script_coordenada_enderecos.R  # LEGACY standalone script, not sourced (⚠️4)
├── data_raw/{year}/{file}/{UF}/ # Downloaded .zip files (gitignored)
├── data/parquet/{year}/{file}/       # Outputs (gitignored)
├── quality_reports/             # Plans, session logs, merge reports, specs
├── templates/                   # Session log, quality report, spec, etc.
├── run.R / run.sh               # tar_make() helper / nohup batch launcher
└── renv.lock, renv/, import_cnefe.Rproj
```

`{file}` is `arquivos` (2022 full address file) or `coordenadas` (2022 coordinates-only file; **all 2010 files land here too**, see Step 2).

------------------------------------------------------------------------

## Commands

``` r
renv::restore()                 # lock records R 4.6.1 + Matrix 1.7-5 (needs R >= 4.4); this server runs R 4.3.2 (C:/Program Files/R/R-4.3.2), so Matrix 1.7-5 cannot be installed here (see ⚠️12)
targets::tar_make()             # full run: long, downloads ~all UFs from IBGE FTP
targets::tar_outdated()
targets::tar_visnetwork()
targets::tar_read(get_files_links)
```

``` bash
./run.sh    # nohup nice -4 R CMD BATCH run.R &
```

Git on this UNC share needs `git -c safe.directory=* ...` (repo owned by Administrators; see MEMORY.md).

------------------------------------------------------------------------

## Quality (advisory)

| Score | Checkpoint    | Meaning                                  |
|-------|---------------|------------------------------------------|
| 80    | Commit        | Good enough to save                      |
| 90    | Merge to main | Outputs ready for downstream consumers   |
| 95    | Excellence    | Aspirational                             |

These scores are applied by judgment in `/review-r` and `/commit` (`.agents/rules/quality-gates.md`). There is no scoring script and no repo pre-commit hook.

------------------------------------------------------------------------

## Agent config

- **Loaded by Claude Code:** this file (via `CLAUDE.md` → `@AGENTS.md`) and the user's global `~/.claude/` (rules, skills, agents, hooks, settings).
- **Not auto-loaded:** `.agents/`. Claude Code only reads `.claude/`. `.agents/` is the portable, project-adapted copy for collaborators and other agents, and it is authoritative for project-specific rules: `r-code-conventions.md`, `quality-gates.md`, `orchestrator-research.md`, `replication-protocol.md`, and `agents/verifier.md`. Read those before pipeline work.
- `.agents/settings.json` is **inert**. Do not copy it to `.claude/settings.json`: the same hooks already run from `~/.claude/settings.json`, so every hook would fire twice.

## Skills Quick Reference

Bodies are in `.agents/skills/`.
- **Pipeline:** `/review-r`, `/diagnose`, `/audit-reproducibility`.
- **Environment / handoff:** `/capture-environment`, `/replication-package`.
- **Framing:** `/interview-me`.
- **Meta:** `/commit` `/learn` `/new-skill` `/checkpoint` `/context-status` `/compress-session` `/deep-audit` `/promote-memory` `/permission-check`.

------------------------------------------------------------------------

## Pipeline main steps

**Target chain:** `year` (`c(2010, 2022)`) → `get_files_links` (`list_zipfiles_in_url(year)`, `pattern = map(year)`) → `local_raw_data_paths` (`download_raw_cnefe(get_files_links)`, all 81 links, `format = "file"`). `UFs_vec` (`enderecobr::codigos_estados$abrev_estado`, 27) → `uf_zips` (that UF's 3 zips, `map(UFs_vec)`, `format = "file"`) → `cleaned_cnefe` (`clean_save(UFs_vec, uf_zips)`, `map(UFs_vec, uf_zips)`, 27 branches, `format = "file"`). A re-released zip reruns only its UF's branch. Deleting an output reruns only that branch.

### Step 1: `list_zipfiles_in_url(year)` (`R/list_files_in_url.R`)

Link scraping uses `extract_url()` (`R/utils.R`): `RCurl::getURL` → `rvest::read_html` → `//td/a[@href]`.

- **2022:** scrapes two FTP folders under `.../Censo_Demografico_2022/`: `Coordenadas_enderecos/UF/` and `Arquivos_CNEFE/CSV/UF/`. IBGE moved the latter from `Arquivos_CNEFE/UF/` (found 2026-11-04; same files). The `.zip` names from both are pooled with `unique()`, and **each name is pasted onto both prefixes** (27 × 2 = 54 URLs). ⚠️2
- **2010:** scrapes `.../Censo_Demografico_2010/`. It drops the first link (parent dir) and any `.zip` at the top level, then descends into each UF folder. It keeps `.zip` names with `nchar == 6` (e.g. `11.zip`, one per UF; this excludes per-municipality files). 27 URLs.

### Step 2: `download_raw_cnefe(all_links)` (`R/download_raw_cnefe.R`)

- **Destinations:**
  - **File type:** `"arquivos"` if the URL contains `Arquivos_CNEFE`, else `"coordenadas"`. **Every 2010 file is therefore labeled `coordenadas`**, although 2010 files are full address records (`data/*/2010/coordenadas/`).
  - **Year:** `detect_year_from_string()`.
  - **UF:** a regex on the file name (`NN_UF.zip`), else the parent folder name.
  - **Path:** `data_raw/{year}/{file}/{UF}/{zip}`.
- **Download:** all 81 links in one `httr2::req_perform_parallel()` (`max_active = 6`, `req_retry(max_tries = 3)`, `ssl_verifypeer = 0`) to `.part` files.
  - Successful files are `file.rename()`d over the zip.
  - Failures (responses that aren't `httr2_response`) `stop()` the target with the URLs, after the good zips are saved. A failed download never overwrites a good zip.
- **Returns** the 81 zip paths (`format = "file"`).

### Step 3: `clean_save(abbrev_uf, zip_paths)` (`R/clean_save.R`), one branch per UF

- **Selection:** the UF's zips are picked by folder name (`basename(dirname(p)) == abbrev_uf`). Exactly 3 are required: 2010, 2022 `arquivos`, 2022 `coordenadas`.
- **`clean_save_one_zip()`:** unzips with `system("unzip -q ...")` into its own `tempfile("cnefe_")`. It checks the exit status and asserts that the zip holds exactly 1 file. The dir and its `.txt`/`.csv` are deleted `on.exit`, also on error. `year`/`file` come from the path segments.
- **Read 2010** with `read_cnefe_2010()`, which uses **DuckDB**:
  - in-memory, `SET threads = 2`;
  - `read_csv` of whole lines (`\x1f` delimiter, latin-1), then `NULLIF(trim(substr(...)), '')` for the 34 fields (`positions_start`/`positions_end`, ending at col 558);
  - **every column is character** except `lat`/`lon`, which are parsed with `parzer` after `O`→`W` (⚠️7). parzer returns NaN for blanks; these are set to NA, i.e. null in parquet (⚠️12).
  - readr used to guess types and dropped values (173 in AC alone), and turned the literal string "NA" into NA. Both are now kept.
- **Read 2022 `arquivos`:** `fread` with `colClasses` (codes + `CEP` as character), then a **positional** rename to 34 names (⚠️5).
- **Read 2022 `coordenadas`:** `fread` (`COD_UF, COD_MUN` as character), then a positional rename to 6 names, reordered.
- **Write:** `arrow::write_parquet` → `data/parquet/{year}/{file}/{zipname}.parquet`. No csv since 2026-12-03 (user decision).
- **Returns** the 3 parquet paths (`format = "file"`).

**Parallelism:** a crew controller (`crew_controller_local`, workers = 50% of `parallelly::freeCores()`, i.e. 8 here) runs the UF branches concurrently.

**Current outputs (checked 2026-11-05):** 27 parquet files each in `2010/coordenadas`, `2022/arquivos`, and `2022/coordenadas`. Full run: 2.3 h, with the download skipped. Rebuilt 2026-12-03 with the updated packages (see ⚠️12): 2010 81,552,176 rows; 2022 111,102,875 rows in each folder (106,814,877 distinct addresses).

**Census-tract correction is not done here.** Fixing the tract of each 2022 address (codes that are not published 2022 tracts, points outside their tract) belongs to `ipeaGIT/padronizacao_cnefe` (`identificar_setores()`, `R/identificacao_setor.R`), which reads this repo's outputs through `ipeadatalake::ler_cnefe()`. A port was built here on 2026-11-09 and removed uncommitted on 2026-12-03 (user decision) to avoid two diverging implementations.

### ⚠️ Known issues

1. ~~Each link set is processed twice (`cross(year, get_files_links)`).~~ **RESOLVED 2026-11-04:** `pattern = map(get_files_links)`.
2. **2022 link construction** assumes the two FTP folders hold identically named `NN_UF.zip` files. That holds today (27 + 27 outputs) but breaks silently if IBGE renames one side.
3. The comment `#> erro no link 2022 para TO !!!!!!` in `download_and_save_cnefe.R` was in the old `download_and_save_cnefe.R` (removed 2026-11-05) and is probably stale. Both 2022 folders contain `17_TO` outputs, and the last commit is "all fixed". Unverified against the current FTP.
4. `R/script_coordenada_enderecos.R` is a legacy standalone script. It is not sourced by `_targets.R`, uses `future`/`furrr`, writes to `./coordenadas_enderecos/`, and ends with `rm(list = ls())`. Don't source it.
5. **The 2022 renames are positional** (still open). ~~2022 codes/`cep` are integers, so CEPs starting with 0 lose the zero (43.8% of SP rows).~~ **Code fixed 2026-11-04:** codes and `cep` are character in both years, verified on AC. `data/` was rebuilt 2026-11-05 and verified: codes are string in all 81 files, and 0 CEPs have nchar ≠ 8.
6. ~~Outputs are not tracked.~~ **RESOLVED 2026-11-05:** `cleaned_cnefe` returns the written paths with `format = "file"`. Verified: deleting `2022/coordenadas/12_AC.parquet` made only that branch outdated, and it was rebuilt in 2.5 min.
7. ~~2010 longitudes are almost all NA (raw DMS uses `O` for Oeste; parzer needs `W`).~~ **RESOLVED 2026-11-04:** `sub("O\s*$", "W", lon)` before `parse_lon`. Verified on AC: lon NA 100% → 204,612, matching lat NA and the blank raw fields exactly. Remaining noise: parzer warns `no digits detected` once per blank lat/lon (about 2 per row without coordinates).
8. **A few 2010 source coordinates are implausible.** In AC, 4 of 78,709 points fall outside the state and 2 outside Brazil (e.g. `-14.95, -75.13`). These are upstream IBGE values, kept as-is and not filtered. Brazil-wide bbox after the rebuild: lat −61.7…44.4, lon −84.6…5.6.
9. ~~2010 TO (`17.parquet`) has 81,552,176 rows.~~ **RESOLVED 2026-11-05** by the redesign: zips are selected by folder and each zip unzips into its own temp dir. TO now has 593,312 rows, as predicted. Original diagnosis below. **Root cause (confirmed 2026-11-05):** `files[grepl(substr(basename(link),1,2), files)]` runs on *full* paths. On this machine `tempdir()` is `C:\Users\r1701707\...`, and the username contains "17", so every path matches. The 2010 `.txt` files are never `unlink()`ed during the run, and `tar_make()` uses one callr session, so they pile up. TO is the last 2010 UF processed and reads all 27 files. Checks: 81,552,176 = 80,958,864 (other 26 UFs) + 593,312 (implied TO). Basename matching alone selects only `17.txt`. R does delete `tempdir()` at session exit (0 leftover `.txt` files in 79 `Rtmp*` dirs). The bug depends on the machine: other users' paths might not match. The TO branch takes about 10 h. Fix: match `^17` on `basename()` and `unlink()` the 2010 `.txt` files after reading.
10. **2022 RO `arquivos` changed upstream:** 502,329 → 965,370 rows. The new zip's single CSV is dated 2024-06-11 (most likely an IBGE re-release; unverified).
11. **2022 tract codes carry a trailing `P`** (16 chars; all 410,524 AC rows in `arquivos`). Its meaning is undocumented (provisional?). It is kept as-is in `code_sector`; downstream (padronizacao_cnefe) strips it.
12. ~~2010 missing lat/lon were stored as NaN, not null~~ (found 2026-12-03). parzer returns NaN for blank fields, and arrow writes NaN as a value. SQL engines (e.g. duckdb `count(lat)`) therefore counted them as present: 70,583,221 of 81,552,176 rows. **Fixed 2026-12-03:** `read_cnefe_2010()` now sets NaN to NA. Verified on AC: 204,612 NA, 0 NaN; duckdb `count(lat)` = 78,709. Done together with `renv::update()` (87 packages) and a snapshot. The snapshot also lowered the lockfile's R to 4.3.2 and Matrix to 1.6-5; both were reverted to R 4.6.1 and Matrix 1.7-5 (user decision). On this R 4.3.2 server `renv::status()` therefore reports Matrix and R as out of sync. This is expected. Full rebuild 2026-12-03 (34 min): 0 NaN in any file; 2022 `arquivos`/`coordenadas` are unchanged (rows and coordinate sums). 2010 then had 7 more NA lat and 9 more NA lon (10 UFs), because parzer 0.6.1 (up from 0.4.4) rejects DMS values with 60 minutes (e.g. `01 60 0.0000 S`), which 0.4.4 accepted. **User decision 2026-12-03:** carry them, 60′ → +1° (`carry_60_minutes()` before parzer; 7 lat + 7 lon raw values). Still NA, not handled: 2 lon with direction `L` (Leste; CE, SP) and 2 garbled `04 92 328.2000` (SP).

------------------------------------------------------------------------

## Contact / Repo

Repo: <https://github.com/ipea/import_cnefe> (formerly `ipeaGIT/import_cnefe`; GitHub reported the move on 2026-12-03, `origin` updated 2026-12-04).

New to `.agents/` and this workflow? See [`.agents/WORKFLOW_QUICK_REF.md`](.agents/WORKFLOW_QUICK_REF.md).

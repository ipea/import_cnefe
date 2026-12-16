# AGENTS.md

**Project:** import_cnefe **Institution:** IPEA (Instituto de Pesquisa Econômica Aplicada) **Branch:** main

------------------------------------------------------------------------

## What this project does

`import_cnefe` downloads the IBGE **CNEFE** (Cadastro Nacional de Endereços para Fins Estatísticos) for the 2010 and 2022 Censuses, by UF, from `ftp.ibge.gov.br`. It writes one national `.parquet` per year × file type (2010 `coordenadas`, 2022 `arquivos`, 2022 `coordenadas`), sorted by `code_state`, `code_muni`, with standardized column names (csv output dropped 2026-12-03; national files since 2026-12-14).

It also downloads the IBGE **faces de logradouro** (street-block faces; the geometry of CNEFE's sector + quadra + face IDs) for 2010 and 2022 from `geoftp.ibge.gov.br`, and writes one GeoParquet file per year (added 2026-12-08; see "Faces de logradouro" below).

The pipeline is an R [`targets`](https://books.ropensci.org/targets/) workflow (`_targets.R`), with `renv` for dependencies (R 4.6.1), `httr2`/`rvest`/`RCurl` for download and link scraping, and `duckdb`/`data.table`/`arrow` for reading and writing. The UF branches run in parallel through `crew`.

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
│   ├── clean_save.R             #   clean_save(uf, zips): unzip, read (DuckDB for 2010), write staging parquet; save_cnefe_national()
│   ├── utils.R                  #   detect_year_from_string(), extract_url()
│   ├── faces.R                  #   faces de logradouro: list, download, clean (duckspatial), combine per year
│   └── script_coordenada_enderecos.R  # LEGACY standalone script, not sourced (⚠️4)
├── data_raw/                    # Original .zip files (gitignored)
│   ├── cnefe/{year}/{file}/{UF}/
│   └── faces_logradouro/{year}/{UF}/
├── data/                        # Outputs (gitignored)
│   ├── parquet/cnefe/{year}/{file}/cnefe_{file}_{year}.parquet   # national, sorted by code_state, code_muni
│   ├── parquet/faces/{year}/faces_{year}.parquet
│   ├── staging/cnefe/{year}/{file}/{zipname}.parquet   # per-UF intermediate, combined into the national file
│   └── staging/faces/{year}/{UF}.parquet   # per-UF intermediate, combined into the yearly file
├── quality_reports/             # Plans, session logs, merge reports, specs
├── templates/                   # Session log, quality report, spec, etc.
├── run.R / run.sh               # tar_make() helper / nohup batch launcher
└── renv.lock, renv/, import_cnefe.Rproj
```

`{file}` is `arquivos` (2022 full address file) or `coordenadas` (2022 coordinates-only file; **all 2010 files land here too**, see Step 2).

------------------------------------------------------------------------

## Commands

``` r
renv::restore()                 # lock records R 4.6.1; run with C:/Program Files/R/R-4.6.1 (restored cleanly 2026-12-15, renv::status() in sync)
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

**Target chain:** `year` (`c(2010, 2022)`) → `get_files_links` (`list_zipfiles_in_url(year)`, `pattern = map(year)`) → `local_raw_data_paths` (`download_raw_cnefe(get_files_links)`, all 81 links, `format = "file"`). `UFs_vec` (`enderecobr::codigos_estados$abrev_estado`, 27) → `uf_zips` (that UF's 3 zips, `map(UFs_vec)`, `format = "file"`) → `cleaned_cnefe` (`clean_save(UFs_vec, uf_zips)`, `map(UFs_vec, uf_zips)`, 27 branches, `format = "file"`) → `cnefe_staging_by_group` (`split_cnefe_by_group()`: staging paths + md5, one list element per `cnefe_group`, i.e. `2010/coordenadas`, `2022/arquivos`, `2022/coordenadas`) → `cnefe_out` (`save_cnefe_national()`, `map(cnefe_group, cnefe_staging_by_group)`, 3 branches, `format = "file"`). A re-released zip reruns only its UF's branch and the national files whose staging changed. Deleting an output reruns only that branch.

### Step 1: `list_zipfiles_in_url(year)` (`R/list_files_in_url.R`)

Link scraping uses `extract_url()` (`R/utils.R`): `RCurl::getURL` → `rvest::read_html` → `//td/a[@href]`.

- **2022:** scrapes two FTP folders under `.../Censo_Demografico_2022/`: `Coordenadas_enderecos/UF/` and `Arquivos_CNEFE/CSV/UF/`. IBGE moved the latter from `Arquivos_CNEFE/UF/` (found 2026-11-04; same files). The `.zip` names from both are pooled with `unique()`, and **each name is pasted onto both prefixes** (27 × 2 = 54 URLs). ⚠️2
- **2010:** scrapes `.../Censo_Demografico_2010/`. It drops the first link (parent dir) and any `.zip` at the top level, then descends into each UF folder. It keeps `.zip` names with `nchar == 6` (e.g. `11.zip`, one per UF; this excludes per-municipality files). 27 URLs.

### Step 2: `download_raw_cnefe(all_links)` (`R/download_raw_cnefe.R`)

- **Destinations:**
  - **File type:** `"arquivos"` if the URL contains `Arquivos_CNEFE`, else `"coordenadas"`. **Every 2010 file is therefore labeled `coordenadas`**, although 2010 files are full address records (`data/parquet/cnefe/2010/coordenadas/cnefe_coordenadas_2010.parquet`).
  - **Year:** `detect_year_from_string()`.
  - **UF:** a regex on the file name (`NN_UF.zip`), else the parent folder name.
  - **Path:** `data_raw/cnefe/{year}/{file}/{UF}/{zip}` (under `cnefe/` since 2026-12-08).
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
  - `code_muni` is the 7-digit IBGE code, `paste0(code_state, code_muni)`: the 2010 layout only carries the 5-digit code within the state (user decision 2026-12-14). Stops unless every result matches `^[0-9]{7}$` (a regex, so a missing state's `"NA12345"` is caught).
- **Read 2022 `arquivos`:** `fread` with `colClasses` (codes, `CEP` and `VAL_COMP_ELEM1`–`5` as character; ⚠️16) and `na.strings = c("NA", "")`, so blank text fields are NULL as in 2010. Then a **positional** rename to 34 names (⚠️5).
- **Read 2022 `coordenadas`:** `fread` (`COD_UF, COD_MUN` as character), then a positional rename to 6 names, reordered.
  - Same rows as `arquivos` (checked 2026-12-10): 111,102,875 in both, with the same lat/lon to within 0.1 m. In AC, 4,757 of 410,524 `nv_geo_coord == 1` points differ by about 0.06 m, i.e. rounding in the last digit. The row order differs and the file has no key, so it can't be joined back to `arquivos`. It is kept as a light 6-column file (1.4 GB vs 4.0 GB). **User decision 2026-12-10:** keep the 2022 `coordenadas` download.
- **Write:** `arrow::write_parquet` → per-UF staging `data/staging/cnefe/{year}/{file}/{zipname}.parquet` (staging since 2026-12-14; before that `data/parquet/cnefe/...`). No csv since 2026-12-03 (user decision).
- **Returns** the 3 staging paths (`format = "file"`).

### Step 4: `save_cnefe_national(group, staging)` (`R/clean_save.R`), one branch per year × file (added 2026-12-14, user request)

- Stops unless the group has 27 staging files with an identical schema (column names and types; no silent casts).
- DuckDB (`threads = 4`, `memory_limit = '48GB'`, `temp_directory` under `data/staging/`): `COPY (SELECT * FROM read_parquet([...]) ORDER BY code_state, code_muni, filename, file_row_number) TO ... (FORMAT parquet, COMPRESSION snappy)`. Within a municipality the IBGE row order is kept, so the output is deterministic.
- Writes to `{out}.part` and checks that its row count equals the sum of the staging files. Only then is it `file.rename()`d over the output, so a failed or partial build never replaces the last good file. Paths in the SQL are escaped with `sql_quote()`.
- **Output:** `data/parquet/cnefe/{year}/{file}/cnefe_{file}_{year}.parquet`.

**Parallelism:** a crew controller (`crew_controller_local`, workers = 50% of `parallelly::freeCores()`, i.e. 8 here) runs the UF branches concurrently.

**Current outputs (rebuilt 2026-12-14 as national files; 1h20m run, download skipped, 0 errors):**

| file | rows | `code_muni` | size |
|---|---|---|---|
| `2010/coordenadas/cnefe_coordenadas_2010.parquet` (7-digit `code_muni` since a 2026-12-14 rerun) | 81,552,176 | 5,565 | 622 MB |
| `2022/arquivos/cnefe_arquivos_2022.parquet` | 111,102,875 | 5,570 | 3,234 MB (blanks as NULL since a 2026-12-14 rerun) |
| `2022/coordenadas/cnefe_coordenadas_2022.parquet` | 111,102,875 | 5,570 | 1,386 MB |

Verified: 27 states in each file. No row is out of `(code_state, code_muni)` order (checked by `file_row_number`). The 2022 lat/lon sums are identical in `arquivos` and `coordenadas`. 2010 `count(lat)` is 10,968,955. The 81 per-UF files are in `data/staging/cnefe/`. **Downstream:** the ipeadatalake copy and `ipeadatalake::ler_cnefe()` read per-UF paths and must switch to the national file names.

**Earlier outputs (checked 2026-11-05):** 27 parquet files each in `2010/coordenadas`, `2022/arquivos`, and `2022/coordenadas`. Full run: 2.3 h, with the download skipped. Rebuilt 2026-12-03 with the updated packages (see ⚠️12): 2010 81,552,176 rows; 2022 111,102,875 rows in each folder (106,814,877 distinct addresses). Moved under `data_raw/cnefe/` and `data/parquet/cnefe/` on 2026-12-08: all 81 re-downloaded zips were md5-identical to the old copies and the row counts unchanged (36 min run). Whoever copies the outputs to ipeadatalake (`//storage6/bases/DADOS/PUBLICO/CNEFE/parquet`) must read them from the new `cnefe/` paths. A UTF-8 audit (2026-12-08) found every string valid UTF-8 and no mojibake; the only non-ASCII values are correct accents in 169 rows of 2010.

**Census-tract correction is not done here.** Fixing the tract of each 2022 address (codes that are not published 2022 tracts, points outside their tract) belongs to `ipea/padronizacao_cnefe` (`identificar_setores()`, `R/identificacao_setor.R`), which reads this repo's outputs through `ipeadatalake::ler_cnefe()`. A port was built here on 2026-11-09 and removed uncommitted on 2026-12-03 (user decision) to avoid two diverging implementations.

### Faces de logradouro (`R/faces.R`; added 2026-12-08)

**Target chain** (independent of the CNEFE targets): `faces_year` (`c(2010, 2022)`) → `faces_links` (`list_faces_zip_urls(year)`, `map(faces_year)`; data.frame year/uf/url) → `faces_links_grp` (`tar_group_by(year, uf)`, 54 groups) → `faces_raw` (`download_raw_faces()`, `map`, `format = "file"`) → `faces_uf` (`clean_save_faces()`, `map`, `format = "file"`) → `faces_uf_by_year` (`split_faces_by_year()`: staging paths + md5, one list element per year) → `faces_out` (`save_faces_year()`, `map(faces_year, faces_uf_by_year)`, `format = "file"`). A changed UF rebuilds only its own year's national file (review fix 2026-12-09).

- **Source** (`geoftp.ibge.gov.br/recortes_para_fins_estatisticos/malha_de_setores_censitarios/`):
  - **2022:** `censo_2022/base_de_faces_de_logradouros_versao_2022_censo_demografico/shp/`, one zip per UF (27, about 1 GB). Each zip holds `{UF}/{code_muni}_faces_de_logradouros_2022.shp`, one per municipality, with a `.cpg` declaring UTF-8.
  - **2010:** `censo_2010/base_de_faces_de_logradouros_versao_2010/{UF}/`, one zip per district (10,906, named by an 11-digit code). Each zip holds `{code}_face`, `{code}_setor` and `{code}_subdistrito` layers. Only `_face` is read. There is no `.cpg`; the DBF code-page byte (LDID) is `0x57`, i.e. Windows-1252.
- **Download:** `download_raw_faces()` copies the `.part` logic of `download_raw_cnefe()`, with `max_active = 2`. It is a separate function, so a faces change never invalidates the CNEFE download. One branch per year × UF: a failure reruns only that UF.
  - **Skips zips already on disk** (user decision 2026-12-15): a rerun after a failed download fetches only what is missing. A zip IBGE re-releases under the same name is therefore not refreshed; delete it to force a new download. Added because geoftp dropped many downloads on 2026-12-15 (39 of MS's in one attempt), and each rerun used to restart the whole UF.
  - On a flaky geoftp, `tar_make()` still stops at the first failed UF and cancels the rest. Pre-downloading by calling `download_raw_faces()` per UF in a retry loop (outside `tar_make()`) worked: 6,399 zips in 1h42m, 4 passes.
- **Read:** `clean_save_faces()`:
  - reads each `.shp` through GDAL (`/vsizip/`, `ST_Read` with `open_options = ['ENCODING=WINDOWS-1252' | 'UTF-8']`);
  - declares the exact columns and types per year (`faces_schema`) and stops on any other set;
  - takes the CRS from each `.prj` and runs `ST_Transform` to EPSG:4674 when it differs (all layers were 4674 on 2026-12-08);
  - stops if a layer has no `.prj`;
  - runs `SET disabled_compression_methods = 'roaring'` on its connection (⚠️17);
  - stops if a name contains mojibake: "Ã" followed by the Windows-1252 character of a UTF-8 trail byte 0x80–0xBF (`faces_mojibake_regex`). The first version checked only U+0080–U+00BF and missed accented capitals ("É" → "Ã‰"); fixed 2026-12-09.
- **Columns:** IBGE's names, lowercased (user decision). 2010: `id, cd_geo, cd_setor, cd_quadra, cd_face, nm_tipo_lo, nm_titulo_, nm_nome_lo, tot_res, tot_geral`. 2022: `cd_setor, cd_quadra, cd_face, nm_tip_log, nm_tit_log, nm_log, tot_res, tot_geral`. Both add `code_state` and `code_muni` (user decision), taken from the layer name: the first 7 digits of 2010 `{code_muni}{district}_face.shp` and 2022 `{code_muni}_faces_….shp`. `clean_save_faces()` stops unless the code is 7 digits starting with the UF's code. See ⚠️15. Codes are character. `tot_res`/`tot_geral` are INTEGER in both years (since 2026-12-09; GDAL reads the 2022 ones as DOUBLE, all whole numbers; a non-whole value stops the run).
- **`tot_res` / `tot_geral`:** address counts per face, not population or households. Checked against CNEFE 2022 in AC (2026-12-09): `tot_res` equals the face's private + collective dwelling addresses (`cod_especie` 1–2) on 95.6% of matched faces, and `tot_geral` equals all its addresses on 81.2%. For 2010 the AC sums are close, but the per-face equality is only 44% / 57%.
- **Write:** per-UF staging GeoParquet `data/staging/faces/{year}/{UF}.parquet`. `save_faces_year()` combines the 27 files through a `read_parquet([...])` view into `data/parquet/faces/{year}/faces_{year}.parquet`. Both go through `write_faces_parquet()`. GeoParquet convention (user decision, 2026-12-09):
  - the geometry column is named `geometry` and is always last;
  - `crs = "EPSG:4674"`;
  - `parquet_compression = "SNAPPY"`.

  Data go straight from duckdb to parquet, never through an sf/tibble, so there are no `tbl_df`/`tbl` classes to drop.
- **duckspatial notes:**
  - `ddbs_open_dataset()` needs `read_shp_mode = "GDAL"` for `/vsizip/`; the default `ST_ReadSHP` can't open zipped shapefiles. It takes a single path.
  - `sf` on this server has no Parquet driver: read the outputs with `duckspatial::ddbs_open_dataset()` (or duckdb).

**Other versions (not imported; user decision 2026-12-09: leave for later).** `censo_2010/` on the geoftp also holds `base_de_faces_de_logradouros_versao_{2019,2020,2021}/`, one zip per UF (e.g. `AC/ac_faces_de_logradouros_2019.zip`), plus a `1_Leia_me/`. Their schema/CRS/encoding are unchecked. CNEFE has no 2019 release; the only intercensal one is `Censo_Agropecuario_2017/Arquivos_CNEFE/`, also not imported.

**Current outputs (rebuilt 2026-12-09; re-cleaned the same day after the review fixes, 30 min: same rows/municipalities, `tot_*` now INTEGER in 2022, 0 errors, 14 no-face-layer warnings):** 10,906 + 27 zips; 27 + 27 staging files. Cleaning worker time 2.6 h; wall clock 28 min (8 crew workers). DF (`code_state` 53) is present in both years: 43,413 faces in 2010 and 51,952 in 2022. Its 19 subdistricts with a faces zip are exactly CNEFE 2010's 19.

| | rows | `code_muni` | CRS | invalid geom |
|---|---|---|---|---|
| `faces_2010.parquet` (901 MB) | 10,573,985 | 5,562 | 4674 | 76 (+1 null) |
| `faces_2022.parquet` (1,091 MB) | 13,854,932 | 5,570 | 4674 | 0 |

**Rebuilt 2026-12-15** from a fresh clone (R 4.6.1, all zips re-downloaded): rows, `code_muni`, states, invalid/null geometries, DF counts and column types identical to the table above. Final cleaning run 21 min. The CNEFE national files of the same rebuild are md5-identical to 2026-12-14.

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
12. ~~2010 missing lat/lon were stored as NaN, not null~~ (found 2026-12-03). parzer returns NaN for blank fields, and arrow writes NaN as a value. SQL engines (e.g. duckdb `count(lat)`) therefore counted them as present: 70,583,221 of 81,552,176 rows. **Fixed 2026-12-03:** `read_cnefe_2010()` now sets NaN to NA. Verified on AC: 204,612 NA, 0 NaN; duckdb `count(lat)` = 78,709. Done together with `renv::update()` (87 packages) and a snapshot. The snapshot also lowered the lockfile's R to 4.3.2 and Matrix to 1.6-5; both were reverted to R 4.6.1 and Matrix 1.7-5 (user decision). Under R 4.3.2 `renv::status()` therefore reported Matrix and R as out of sync. Since 2026-12-15 the project runs on R 4.6.1 (`C:/Program Files/R/R-4.6.1`), where the lockfile restores in full. Full rebuild 2026-12-03 (34 min): 0 NaN in any file; 2022 `arquivos`/`coordenadas` are unchanged (rows and coordinate sums). 2010 then had 7 more NA lat and 9 more NA lon (10 UFs), because parzer 0.6.1 (up from 0.4.4) rejects DMS values with 60 minutes (e.g. `01 60 0.0000 S`), which 0.4.4 accepted. **User decision 2026-12-03:** carry them, 60′ → +1° (`carry_60_minutes()` before parzer; 7 lat + 7 lon raw values). Still NA, not handled: 2 lon with direction `L` (Leste; CE, SP) and 2 garbled `04 92 328.2000` (SP).
16. ~~2022 `arquivos` `val_comp_elem5` had mixed types~~ (found 2026-12-14). `fread` guessed INT32 in AC, RR, TO and PB and VARCHAR in the other 23 UFs. This dropped leading zeros in those 4 UFs and blocked stacking the UFs. **RESOLVED 2026-12-14:** `VAL_COMP_ELEM1`–`5` are read as character. In the national file all five are VARCHAR, and 2,698 `val_comp_elem5` values start with `0`. Blank text values were `""` (fread's default), unlike 2010's NULL. **Fixed 2026-12-14 (review):** `na.strings = c("NA", "")`. Verified on all 22 text columns of the national file: 0 `""` left, and each column's new NULL count equals its old NULL + `""` count (e.g. `val_comp_elem1` 78,377,037). Rows unchanged; 2010 and 2022 `coordenadas` are byte-identical to before.
13. **Faces 2010 upstream gaps** (found 2026-12-08). These are kept as-is and not filtered:
    - 96 district zips in 14 UFs have no `_face` layer (only `_setor`/`_subdistrito`). They are skipped with a target warning that lists them, e.g. `ES/32001022800.zip`.
    - 2,469,942 of 10,573,985 rows have no `cd_setor`, `cd_quadra` or `cd_face`: only `id` and geometry. In the BH sample that is 1,801 of 7,142 faces, 153 of 797 km. They are NA in the raw `.dbf` too.
    - 3,752 rows carry placeholder sector codes (`777`, `00…`, `RU…`; 2–14 chars) instead of 15 digits.
    - 76 geometries are invalid and 1 is null.
    - **DF draws its faces as circles, not street lines** (found 2026-12-09). 43,383 of 43,413 DF faces are closed rings of 73 vertices, about 10 m across (median perimeter 31 m), each sitting on a block edge. The raw `.shp` files are the same, so this is IBGE's own representation. Elsewhere such circles are rare: 27 in MG and ≤ 8 in each of 9 other UFs. DF 2022 uses real lines. The circles are valid geometries, but at city scale they are too small to see, which is why DF 2010 looks empty in QGIS/mapview. **User decision 2026-12-09:** keep them as IBGE ships them; no conversion to points.
14. **Faces 2022 cover fewer faces than CNEFE** (AC check, 2026-12-08). The plan's bar was 95%. Of the 45,644 distinct CNEFE 2022 `(code_sector, num_quadra, num_face)` in AC:
    - 34,123 (74.8%) match a face;
    - 8,864 are in sectors absent from the faces file;
    - 2,657 are in sectors present there but not that quadra/face.

    By address the match is 67.3%. Faces 2022 also has `cd_quadra`/`cd_face` NA in 2,642,449 rows (3,071 of 44,858 in AC). These are reported, not fixed. Probably the faces cover mostly urban street faces; unverified.
15. ~~`code_state`/`code_muni` in faces came from `cd_setor`.~~ That made them NA for the 2010 rows without codes, and wrong for the placeholder codes (`77`, `00`, `RU`… showed up as states). **RESOLVED 2026-12-09 (user decision):** both now come from the layer name. Verified: 0 NA, 0 malformed and 27 states in both years. In 2010, 1,001 rows (0.01%) have a valid 15-digit `cd_setor` whose municipality differs from the layer's. Most are border faces coded to a neighbouring municipality (e.g. 2100873 vs 2114007); a few are digit errors (4124053 vs 1424053). `cd_setor` is kept as-is. 2022 has 0 such rows.
17. ~~DuckDB "Data Corruption Error: Corrupted Roaring segment" in `clean_save_faces()`~~ (found 2026-12-15). duckdb 2.0.1 intermittently corrupted the in-memory `faces` table built by repeated `INSERT`s; a different UF failed on each run (2022 AL, then 2022 PI). On 2022 AL it failed 1 of 3 runs as-is and 0 of 9 with roaring compression off. **RESOLVED 2026-12-15 (user decision):** `SET disabled_compression_methods = 'roaring'` after `ddbs_create_conn()`. Output unchanged (counts identical to 2026-12-09). The other duckdb steps read parquet directly and don't build such tables; they are unchanged. Drop the setting once duckdb fixes the bug.

------------------------------------------------------------------------

## Contact / Repo

Repo: <https://github.com/ipea/import_cnefe> (formerly `ipeaGIT/import_cnefe`; GitHub reported the move on 2026-12-03, `origin` updated 2026-12-04).

New to `.agents/` and this workflow? See [`.agents/WORKFLOW_QUICK_REF.md`](.agents/WORKFLOW_QUICK_REF.md).

# Plan: faces de logradouro pipeline + CNEFE path reorganization

**Status:** APPROVED 2026-12-07
**Date:** 2026-12-07
**Saved as:** after approval, copy to `quality_reports/plans/2026-12-07_faces-logradouro.md` and restore this file (`mighty-cooking-rossum.md`, the 2026-11-04 plan) from git. Plan mode can only write here.

## Context

IBGE publishes "faces de logradouro" (street-block faces) for the 2010 and 2022 Censuses. Each CNEFE address carries `code_sector` + `num_quadra` + `num_face`, so the faces dataset gives the geometry for CNEFE's own face IDs. The user wants it in this repo, under the same rules as CNEFE:
- raw files kept as the original zips;
- read the `.shp` files;
- parquet outputs;
- UTF-8 throughout, as in geobr.

This also moves the CNEFE folders under a `cnefe/` level.

**What IBGE publishes.** Checked from directory listings and HTTP HEAD; nothing downloaded yet.
- **2022:** `geoftp.ibge.gov.br/.../censo_2022/base_de_faces_de_logradouros_versao_2022_censo_demografico/shp/` holds 27 zips named `{UF}_faces_de_logradouros_2022_shp.zip`, 1,046 MB in total.
- **2010:** `.../censo_2010/base_de_faces_de_logradouros_versao_2010/{UF}/` holds 10,906 district zips named by number (e.g. `12000130500.zip`; AC has 23, MG 1,767). A `1_Leia_me/` folder has a PDF and a `.xls` layout.

**Decisions.**

| | Decision | Source |
|---|---|---|
| Raw | `data_raw/faces_logradouro/{year}/{UF}/{zip}` | User: keep the UF folder |
| CNEFE raw | `data_raw/cnefe/{year}/{file}/{UF}/{zip}` | User |
| Faces output | **one file per year**, `data/parquet/faces/{year}/faces_{year}.parquet`, written with **duckspatial** | User |
| CNEFE output | `data/parquet/cnefe/{year}/{file}/{zipname}.parquet` | User |
| CRS | transform every layer to **EPSG:4674** (SIRGAS 2000), as geobr does | User |
| Encoding | read with an explicit GDAL `ENCODING=<source>`, chosen from the step 0 evidence; all strings UTF-8, asserted | User + review |
| Codes | stay **character** and fixed width (not geobr's numeric cast) | AGENTS ⚠️5 |

Assumed (you can override): the output file is named `faces_{year}.parquet`, and IBGE's column names are standardized to snake_case. The CNEFE join keys are named exactly as in CNEFE: `code_sector`, `num_quadra`, `num_face`.

## Steps

### 0. Inspect samples (read-only, in the scratchpad)
1. Download 1 zip from 2022 (AC) and 3 from 2010 (AC, a large MG district, a capital), plus the 2010 readme `.xls`.
2. For each, record:
   - the layers inside;
   - whether it has a `.cpg` file or a DBF LDID (the code-page byte in the header);
   - the `.dbf` field types, especially whether the codes are numeric;
   - the CRS, the geometry type, and the key columns.
3. Confirm three things work:
   - `duckspatial::ddbs_read_vector()` reads `/vsizip/<zip>/<layer>.shp` with an `ENCODING` open option;
   - `ddbs_transform()` converts to 4674;
   - `ddbs_write_dataset()` writes a GeoParquet file that `ddbs_open_dataset()` reads back.

   If any of them fails, fall back to sf + geoarrow + `arrow::write_parquet` for that part, and say so.
4. Check that `extract_url()` (`R/utils.R`) parses the geoftp listings, with counts per 2010 UF matching the ones above.
5. Report the findings before writing the reader. A surprise is a decision for you, e.g. several layers per zip, or the faces sector code having a trailing `P`.

### 1. CNEFE path change (its own run)
- **Edits:** two string changes, `"./data_raw/"` → `"./data_raw/cnefe/"` in `R/download_raw_cnefe.R` and `"./data/parquet/"` → `"./data/parquet/cnefe/"` in `R/clean_save.R`. Nothing else needs to change:
  - `clean_save_one_zip()` takes year and file by counting folders up from the zip;
  - `uf_zips` selects zips by their parent folder;
  - the year and UF regexes run on URLs, not on local paths.
- **Run:** `tar_make()` re-downloads all 81 zips (about 8.6 GB), because `download_raw_cnefe()` never skips existing files, and rebuilds the 27 branches. Re-downloading is the simplest safe option. It also reveals any silent IBGE re-release.
- **Old trees** (`data_raw/{2010,2022}`, `data/parquet/{2010,2022}`) stay untouched until verification passes and you agree to delete them.
- **Verify:**
  - 81 zips and 27 × 3 parquet files exist at the new paths;
  - the md5 of each zip matches its old copy, or a mismatch is reported as a re-release;
  - row counts match the 2026-12-03 run (2010: 81,552,176; each 2022 folder: 111,102,875), or any difference is explained by a re-release;
  - `tar_outdated()` is empty.

### 2. Faces pipeline (new `R/faces.R`; targets independent of CNEFE's)
- **`faces_links`:** `list_faces_zip_urls(year)` maps over `faces_year = c(2010, 2022)` and returns a data.frame of year, UF and url.
  - 2022 scrapes `shp/`.
  - 2010 scrapes the 27 UF folders, keeping names that match `^\d+\.zip$`.
- **`faces_links_grp`:** `tarchetypes::tar_group_by(..., year, uf)` splits that table into 54 groups.
- **`faces_raw`:** `download_raw_faces(urls)` maps over `faces_links_grp`.
  - It is a separate function from `download_raw_cnefe()`, so a faces change never invalidates the CNEFE download. It copies the same httr2 `.part` file logic.
  - `max_active = 2`, to limit load on geoftp.
  - Writes `data_raw/faces_logradouro/{year}/{UF}/{zip}`, `format = "file"`.
  - With one branch per year × UF, a failed download reruns that UF only (at most about 250 MB, for MG).
- **`faces_uf`:** maps over `faces_raw`. For each zip it:
  1. reads with `ddbs_read_vector` via `/vsizip/`, using the explicit `ENCODING`;
  2. transforms to 4674;
  3. renames the columns;
  4. writes codes as fixed-width character, with `sprintf("%.0f")` if the DBF stores them as numbers;
  5. asserts the schema is identical across zips before stacking them;
  6. asserts every string is valid UTF-8 (`stringi::stri_enc_isutf8`) and that none contains "Ã".

  It writes a staging GeoParquet, `data/staging/faces/{year}/{UF}.parquet` (`format = "file"`, gitignored under `/data/*`). This keeps memory bounded and lets a re-released UF rebuild alone.
- **`faces_out`:** maps over the years. duckspatial/DuckDB combines the year's staging files out of core into `data/parquet/faces/{year}/faces_{year}.parquet` (`format = "file"`). That folder holds only this file.
- **Verify:**
  - 10,906 + 27 zips are on disk;
  - 54 staging files and 2 output files exist;
  - each output reads with `ddbs_open_dataset`, has CRS 4674, and reports its invalid-geometry count;
  - all strings are valid UTF-8, with no "Ã";
  - AC join check: at least 95% of CNEFE 2022 AC `(code_sector without the P, num_quadra, num_face)` are found in faces 2022. A miss is reported, not fixed;
  - `tar_outdated()` is empty.

### 3. CNEFE UTF-8 audit (read-only)
Across the 81 CNEFE parquet files, count string values that are not valid UTF-8 and values containing "Ã". Report the counts; change code only with your consent.

### 4. renv
sf, geoarrow, duckspatial (1.4.0) and stringi are already in the renv library. Run `renv::snapshot()`, then restore the R 4.6.1 and Matrix 1.7-5 blocks from the previous lock, following MEMORY.md's existing procedure. Check the diff for any other downgrade.

### 5. Docs
- **AGENTS.md:**
  - folder tree, target chain and a new faces step;
  - known issues found in step 0;
  - a note that whoever copies outputs to `//storage6/bases/DADOS/PUBLICO/CNEFE/parquet` (ipeadatalake's copy) must use the new `cnefe/` source paths.
- **MEMORY.md:** `[LEARN]` entries.
- **Paths in other files:** `.agents/agents/verifier.md:30`, `.agents/rules/orchestrator-research.md:21`, `.agents/rules/r-code-conventions.md:41`, and README.

### 6. Cleanup (only with your explicit yes, asked at that point)
Delete the old CNEFE trees by exact path with R `unlink()`, listing the folder before and after. This is not `rm -rf`, because of the 2026-12-03 `data/csv` incident on this share.

## Files
- **Modified:**
  - `R/download_raw_cnefe.R`, `R/clean_save.R` (one string each);
  - `_targets.R` (faces targets, `source("R/faces.R")`);
  - `renv.lock`, AGENTS.md, MEMORY.md, README.md, and the 3 `.agents/` files.
- **New:** `R/faces.R`.
- **Reused:** `extract_url()` (`R/utils.R`), the `.part` download pattern (`R/download_raw_cnefe.R`), and `UFs_vec`.

## Order and commits
Each piece is committed only when you ask:
1. step 0 → report;
2. step 1 → verify → commit;
3. step 2 → verify → commit;
4. steps 3–5 → commit;
5. step 6 → only on your yes.

CNEFE and faces never run together for the first time, so a faces failure can't muddle the CNEFE check.

# Project Memory

Corrections and learned facts that persist across sessions, specific to `import_cnefe`.
When a mistake is corrected, or a non-obvious approach is confirmed, append a `[LEARN:category]` entry below.

---

<!-- Append new entries below. Most recent at bottom. -->

## Pipeline review: 2026-11-04

Found while writing `AGENTS.md` "Pipeline main steps". Flagged; resolved items are marked **RESOLVED** / **CODE FIXED**.

[LEARN:pipeline] **RESOLVED 2026-11-04** (now `map(get_files_links)`). `download_and_save` used `pattern = cross(year, get_files_links)`, but the command ignores `year` → 4 branches and each year's link set is downloaded twice (`_targets/meta`: built branches pair up by `depend` hash).

[LEARN:pipeline] All 2010 outputs land under `.../2010/coordenadas/`: the file type is decided by `grepl("Arquivos_CNEFE", link)`, and 2010 URLs never match. 2010 files are full address records, not coordinates-only.

[LEARN:pipeline] The 2022 URLs come from the union of the zip names in both FTP folders, pasted onto both prefixes. This works only while both folders use identical `NN_UF.zip` names.

[LEARN:pipeline] 2022 column renames are positional (`names(dt) <- c(...)`). An IBGE column reorder would silently mislabel columns.

[LEARN:pipeline] **CODE FIXED 2026-11-04** (fread `colClasses` / read_fwf `col_types` set to character, verified on AC); **`data/` stays stale until a full `tar_make()`**. 2022 parquet code columns were integers (`cep`, `code_state`, `code_muni`, `code_district` int32; `code_sub_district` int64), because `fread` auto-types them. CEPs with a leading 0 (most of SP) are corrupted. 2010 codes are strings, except `code_state` (double). Checked 2026-11-04 on UF 11. Downstream joins must zero-pad (`cep` to 8 digits).

[LEARN:pipeline] `download_and_save` does not return file paths (not `format = "file"`), so `targets` can't detect deleted or stale `data/` files. Check disk directly when verifying.

[LEARN:pipeline] `R/script_coordenada_enderecos.R` is legacy and unsourced (it ends with `rm(list = ls())`). Ignore it in pipeline work.

[LEARN:pipeline] The comment "erro no link 2022 para TO" is likely stale: `17_TO` outputs exist in both 2022 folders (checked 2026-11-04).

[LEARN:pipeline] **IBGE moved** the 2022 address files from `Arquivos_CNEFE/UF/` to `Arquivos_CNEFE/CSV/UF/` (found 2026-11-04; `Coordenadas_enderecos/UF/` is unchanged). Before the httr2 guard, a 404 page silently overwrote the raw zip (`write_disk(overwrite = TRUE)`). Downloads now go through `httr2::req_perform()` to a `.part` file and error on HTTP ≥ 400. When IBGE moves files again, the symptom is a branch error, not corrupted data.

[LEARN:pipeline] **RESOLVED 2026-11-04.** 2010 lon was about 100% NA: the raw DMS uses `O` (Oeste) and `parzer::parse_lon` needs `W`. Now `sub("O\s*$", "W", lon)` runs first. In 2010, lat/lon NA = blank raw fields (AC: 204,612 / 283,321); 2010 coordinates exist only for a subset of addresses. Expect about 2 parzer `no digits detected` warnings per blank row, which are benign.

[LEARN:testing] A smoke test on AC alone can't detect CEP leading-zero loss (AC CEPs start with 699). Use a synthetic `fread(text = "CEP;X\n01001000;1", ...)` check, or SP.

## Environment: 2026-11-04

[LEARN:environment] Git on `L:/` (= `//storage6/usuarios/...`) fails with "dubious ownership". Use `git -c safe.directory=* <cmd>` per command, and don't change the global git config without asking.

[LEARN:environment] `httr2` 1.3.0 was added to renv on 2026-11-04 (curl → 8.1.0, rlang → 1.3.0, lockfile R → 4.3.2). Use R 4.3 (`C:/Program Files/R/R-4.3.2/bin/Rscript.exe`), matching `renv.lock` (4.3.2) and `renv/library/R-4.3`. Other installed versions (4.1, 4.5, 4.6) would bootstrap a different renv library. renv start-up over the network share is slow (> 2 min), so run R in the background.

## Workflow config: 2026-11-04

[LEARN:workflow] `.agents/` was copied from `../aoplanduse` (already pruned) and re-adapted to CNEFE. Claude Code loads only `CLAUDE.md` (→ `@AGENTS.md`) and the global `~/.claude/`; `.agents/` is not auto-loaded. `.agents/settings.json` is inert: don't activate it, or the global hooks fire twice.

[LEARN:workflow] `.agents/references/{model-versions,scheduled-routines}.md` cite `.agents/scripts/{check-model-versions,nightly-repro-check}.sh`, which don't exist (aoplanduse lacks them too). Likewise, 6 links in generic Stata/simulation passages (`audit-reproducibility`, `capture-environment`, `replication-package`, `orchestration-schemas.md`) point to pruned rules (`stata-code-conventions`, `simulation-conventions`, `summary-parity`, `post-flight-verification`, `stata-replication`); those files still exist in global `~/.claude/`. All are accepted as dangling references.

[LEARN:workflow] AGENTS.md "Pipeline main steps" carries function-level detail. Bugs are flagged ⚠️ in place, not silently fixed (convention inherited from aoplanduse).

[LEARN:pipeline] Full rebuild done 2026-11-05 (10.97 h, tar_make exit 0). 2010 TO has 81.5M rows: the shared `tempdir()` plus `grepl("17")` picks up other UFs' .txt files (AGENTS ⚠️9, open). 2022 RO arquivos: 502k → 965k rows, upstream re-release (⚠️10).

[LEARN:pipeline] TO 2010 inflation, root cause: the UF filter `grepl("17", files)` runs on full temp paths, and the username `r1701707` contains "17". The 2010 .txt files accumulate in the single callr session's `tempdir()` (deleted only at session exit). So TO, processed last, reads all 27 UFs. Match on `basename()`, not full paths.

[LEARN:pipeline] 2026-11-05 redesign: download_raw_cnefe (one target, 81 zips via httr2 parallel) -> uf_zips -> cleaned_cnefe (clean_save, 27 UF branches, crew, format="file"). 2010 is read with DuckDB (all character except lat/lon), not readr, whose type guessing dropped values. TO 2010 fixed: 593,312 rows.

[LEARN:environment] Rscript in this repo uses the renv library. Packages installed in the personal win-library are invisible to the pipeline: install with renv::install(). renv.lock lists newer versions than the library (e.g. arrow 26.0.0 locked vs 15.0.1 installed), so do not run renv::snapshot() blindly (it downgrades the lock); renv::restore() would upgrade the library.

[LEARN:environment] targets 1.12 vs a store last run with 1.7: tar_make() calls menu() (fails non-interactively) and could not parse old Latin-1 error strings in _targets/meta/meta. Both were fixed by removing _targets/meta/{process,meta,progress} (a full rebuild). Killing tar_make skips on.exit, so cnefe_ temp dirs can be left in Rtmp*.

[LEARN:pipeline] duckdb ≥ 2.0: `ST_Distance_Sphere` errors unless `geometry_always_xy` is set. Before 2.0 it assumed [lat, lon]: `ST_Point(lon, lat)` gives a 1,112 m north–south offset in AC as 417 m. Always `SET geometry_always_xy = true`. Relevant to padronizacao_cnefe's tract code (duckdb 1.5.5 there in 2026-11).

[LEARN:pipeline] parzer::parse_lat/parse_lon return NaN (not NA) for blank input. arrow writes NaN as a value, not null, so duckdb counts it as present. Convert NaN to NA before writing (AGENTS ⚠️12). Check missingness with is.nan() as well, because is.na() hides the difference.

[LEARN:decision] 2026-12-03: 2010 DMS coordinates with 60 minutes (e.g. "01 60 0.0000 S") are carried to +1 degree (carry_60_minutes() in clean_save.R), not set to NA. parzer >= 0.6 rejects them.

[LEARN:decision] 2026-12-03: never lower renv.lock's R version (keep 4.6.1). renv::snapshot() on this R 4.3.2 server rewrites R to 4.3.2 and Matrix to 1.6-5. After a snapshot, restore the "R" block and Matrix from the previous lock (renv::lockfile_read / lockfile_write). The Matrix/R out-of-sync warning from renv::status() on this server is expected.

[LEARN:decision] 2026-12-03: census-tract correction of CNEFE 2022 addresses lives in ipea/padronizacao_cnefe (identificar_setores()), which reads this repo through ipeadatalake::ler_cnefe(). Do not re-add a tract step here. The 2026-11-09 port was removed before it was committed.

[LEARN:decision] 2026-12-03: outputs are parquet only. clean_save() no longer writes data/csv/ (user decision); do not re-add csv output.

[LEARN:decision] 2026-12-08: data layout is data_raw/cnefe/{year}/{file}/{UF}/, data_raw/faces_logradouro/{year}/{UF}/, data/parquet/cnefe/{year}/{file}/, data/parquet/faces/{year}/faces_{year}.parquet (one GeoParquet per year, written with duckspatial). Faces keep IBGE column names (lowercased) + code_state/code_muni; transform to EPSG:4674; all strings UTF-8.

[LEARN:pipeline] duckspatial 1.4: ddbs_read_vector() is deprecated and reads DuckDB tables, not files. ddbs_open_dataset() reads zipped shapefiles only with read_shp_mode = "GDAL" (+ gdal_open_options = "ENCODING=..."), and takes ONE path (combine files with a read_parquet([...]) view + as_duckspatial_df()). sf on this server has no Parquet driver: read GeoParquet with duckspatial/duckdb.

[LEARN:pipeline] IBGE faces encodings: 2010 .dbf have no .cpg and LDID 0x57 (Windows-1252); 2022 ship .cpg = UTF-8. Pass ENCODING explicitly. Mojibake check = "Ã" followed by U+0080-U+00BF; a bare "Ã" is legitimate Portuguese (e.g. "NÃO").

[LEARN:environment] Bash heredocs in this harness collapse "\\" to "\" inside R scripts (R then fails on "\."). Write R scripts with the Write tool, or use [.] instead of \. in regexes.

- [LEARN:geoparquet] faces GeoParquet written with default geom name `geom`, no compression set → geometry column named `geometry` and always last, `crs = "EPSG:4674"`, `parquet_compression = "SNAPPY"`; if an sf object is ever written, drop `tbl_df`/`tbl` classes first (user convention, as in geobr; 2026-12-09).
- [LEARN:faces] faces `code_state`/`code_muni` from `cd_setor` → from the layer/zip name (first 7 digits); `cd_setor` has NA and placeholder codes in 2010 (user decision 2026-12-09).
- [LEARN:faces] `tot_res`/`tot_geral` are address counts (dwelling addresses / all addresses), not population or households.
- [LEARN:duckdb] duckdb 2.0.1 in-memory table built by repeated INSERTs → intermittent "Corrupted Roaring segment" (different UF each run) → `SET disabled_compression_methods = 'roaring'` on the connection (clean_save_faces; 2026-12-15).
- [LEARN:faces] geoftp drops many downloads on bad days; `tar_make()` stops at the first failed UF and cancels the rest → `download_raw_faces()` skips zips on disk; pre-download per UF in a retry loop outside `tar_make()` (2026-12-15).
- [LEARN:environment] R runs on this server killed by "close R" may belong to other Claude sessions/projects → check the script's targets/command line before killing (2026-12-15: killed another project's hex-grid run by mistake).
- [LEARN:environment] Project R is 4.6.1 (`C:/Program Files/R/R-4.6.1`), not 4.3.2; `renv::restore()` is in sync there (2026-12-15).

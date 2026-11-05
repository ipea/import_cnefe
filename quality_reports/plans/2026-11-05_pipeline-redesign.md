# Plan 3: Redesign the targets pipeline (download ↔ clean split, one branch per UF)

**Status:** COMPLETED · **Date:** 2026-11-05

## Context
Today `download_and_save_cnefe()` downloads, unzips, reads and writes each year in one `lapply`, with one branch per year. The result: one failing UF reruns the whole year, outputs aren't tracked (⚠️6), and the shared `tempdir()` plus a full-path `grepl("17")` makes 2010 TO read all 27 UFs (⚠️9, 81.5M rows, about 10 h). The user started the split in the working tree:
- `download_and_save_cnefe` was renamed to `download_raw_cnefe`;
- a draft inner `cleaned_cnefe(abbrev_uf, files)`;
- new targets in `_targets.R`.

**Decisions (AskUserQuestion):** one `clean_save` branch per UF covering all years; `UFs_vec` from `enderecobr` (install + renv snapshot); a rerun of the download target re-downloads all 81 zips.

## Target chain (`_targets.R`)
```
year ─map→ get_files_links (2 branches, unchanged)
get_files_links (all 81 links, aggregated) → local_raw_data_paths = download_raw_cnefe(get_files_links)   format="file", NO pattern
UFs_vec = enderecobr::codigos_estados$abrev_estado                                                      NO pattern
uf_zips = local_raw_data_paths[basename(dirname(.)) == UFs_vec]   pattern = map(UFs_vec), format="file"
cleaned_cnefe = clean_save(UFs_vec, uf_zips)                  pattern = map(UFs_vec, uf_zips), format="file"   27 branches
```
Fixes to the draft:
- drop `pattern = map(get_files_links)` from `UFs_vec` (it would make 54 duplicated UFs);
- remove the stray `),` before `, tar_target(` (a syntax error);
- `source()` the new files;
- drop the `library()` calls for packages that are no longer used, if none remain (`RCurl` is still used by `extract_url`, so keep it).

## Functions
**`R/download_raw_cnefe.R`** (new file; replaces `R/download_and_save_cnefe.R`): `download_raw_cnefe(all_links)`.
- Each destination is `data_raw/{year}/{file}/{UF}/{basename}`. `year` comes from `detect_year_from_string()`. `file` is `arquivos` if the link contains `Arquivos_CNEFE`, else `coordenadas`. `UF` uses the current regex. Reuse the existing logic.
- Build one `httr2::request(link) |> req_options(ssl_verifypeer = 0)` per link.
- Download with `httr2::req_perform_parallel(reqs, paths = <dest>.part, on_error = "continue", max_active = 6, progress = TRUE)`.
- Copy each successful `.part` over its zip and delete all `.part` files.
- If any request failed, `stop()` with the failed URLs. The successful zips are already saved, and a failure never overwrites a good zip (same guard as now).
- Return the 81 zip paths.

**`R/clean_save.R`** (new file): `clean_save(abbrev_uf, zip_paths)`.
- Select the zips whose **directory** is `/{abbrev_uf}/` (`basename(dirname(p)) == abbrev_uf`). No more `grepl` on full paths, which fixes ⚠️9.
- Expect 3 per UF: stop if it isn't exactly 1 per year × type.
- For each zip: `exdir <- tempfile("cnefe_")`, `on.exit(unlink(exdir, recursive = TRUE))`, `system("unzip ...")`. Check the exit status.
- Take `year`/`file` from the path segments.
- **2010 read: DuckDB instead of readr** (user request). Arrow has no fixed-width reader, so DuckDB does it.
  - In an in-memory `duckdb` connection, run `read_csv(<txt>, columns = {'line': 'VARCHAR'}, header = false, delim = '\x1F', quote = '', escape = '', auto_detect = false, encoding = 'latin-1')`. Then select the 34 fields as `trim(substr(line, start, end - start + 1))`, built from the existing `positions_start/end` + `column_names`, with `''` mapped to NULL.
  - Collect into a data.table and keep the `parzer` lat/lon step (west `O`→`W`) as it is.
  - Check that the row count equals the raw line count.
  - **Types (ASSUMED):** every column VARCHAR except lat/lon (double). Today readr *guesses* the other columns, and several are wrong: `val_comp_elem3/4` double, `nom_comp_elem5…` bool, `situacao_setor` double. That is the source of the "parsing issues" warnings, and some values may be lost. So the 2010 schema changes for those columns. I'll measure how many values readr loses, and report it.
  - Install `duckdb` in renv and `renv::snapshot()` it.
- Read 2022 with the **existing** code, moved over verbatim:
  - 2022 `fread` with `colClasses`, then the positional renames (⚠️5 stays open; not in scope).
- Inside the unzip dir, pick the 2022 coordenadas vs arquivos CSV with the existing `grepl(uf, basename())` logic.
- Write csv + parquet to `data/{csv,parquet}/{year}/{file}/{zipname}`, exactly as now.
- Return the up to 6 written paths.
- Replace `library(readr)` in the body with `readr::`.

## Adversarial review: changes folded in
- **Download:**
  - add `req_retry(max_tries = 3)` to each request;
  - detect failures with `vapply(resps, inherits, NA, "httr2_response")` (an interrupt can leave `NULL` entries, which `resps_failures()` misses);
  - `file.rename(part, zip)` instead of copy + delete.
- **DuckDB SQL:**
  - build the `\x1F` delimiter in R (a `'\x1F'` SQL literal is four characters);
  - fields are `NULLIF(trim(substr(...)), '')`;
  - latin-1 is one byte per character, and each line is 558 characters + LF, so the positions hold.
- **Unzip:** each zip holds exactly one file. Assert `length(list.files(exdir)) == 1L` and drop the `grepl(uf, …)` CSV selection.
- **New selector target** `uf_zips` = the zips for `UFs_vec` (`pattern = map(UFs_vec)`, `format = "file"`). `cleaned_cnefe` maps over `UFs_vec` + `uf_zips`. Without it, a re-release of one UF reruns all 27 branches.
- **Environment:**
  - installed `targets` is 1.7.0, but the lock says 1.12.0;
  - install `duckdb` only after confirming P3M has a binary for R 4.3 on Windows. There is no Rtools43, so a source build would fail. If there's no binary, I stop and ask.
- **Risk:** SP 2010 unzips to a 9.66 GB `.txt` in the C: temp folder. Collecting about 17M rows into R plus parzer may peak at 15–25 GB of RAM; I'll watch the peak. readr already loads it fully today.
- **AC smoke test:** diff **every** column, DuckDB vs readr. Values readr turned into NA count as readr losses; any other difference is a failure.

## Other
- Delete `R/download_and_save_cnefe.R`; its content moves to the two new files.
- `renv::install("ipeaGIT/enderecobr")`, or from CRAN if it's there. Check that `codigos_estados$abrev_estado` returns 27 values, then `renv::snapshot()`.
- Docs:
  - AGENTS.md: Pipeline steps + target chain; ⚠️6 and ⚠️9 → RESOLVED; drop the "one branch per year" text.
  - MEMORY.md; `r-code-conventions` §4; session log.

## Verification
1. **Smoke test on AC, outside targets:** run `clean_save("AC", tar_read paths)` on the existing raw zips. nrow must equal the current AC files (283,321 / 410,524 / 410,524).
   - **2010 DuckDB vs readr:** for every column, count values that are non-NA in DuckDB but NA in readr (the loss readr's guessing causes). lat/lon NA must be identical, and so must every value in the code columns and `cep`.
2. **Full `tar_make()`** (background; re-downloads 81 zips):
   - 1 download branch, 27 `cleaned_cnefe` branches, 0 errors in `tar_meta`;
   - `verify_all.R after`: 81 parquet + 81 csv, codes string, 0 bad CEPs;
   - nrow identical to the current files **except TO 2010 = 593,312**.
3. Run `tar_make()` a second time: everything skipped. Then `tar_outdated()` after deleting one parquet: only that UF's branch is outdated.
4. **Guard:** one bad URL makes the target error; existing zips stay unchanged and no `.part` files are left.

## Not doing
No change to the 2022 read/rename logic (⚠️5) or the coordinate handling. The 2022 `fread` reads stay, since the request covered only the 2010 `.txt` files. No commit.


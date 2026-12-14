# Plan: one national CNEFE file per year × file type

**Status:** COMPLETED (2026-12-14). Old per-UF files in data/parquet/cnefe were deleted by the user before the run.

## Goal

Replace the 27 per-UF parquet outputs with one national file each for:

| year | file | rows expected |
|---|---|---|
| 2010 | coordenadas | 81,552,176 |
| 2022 | arquivos | 111,102,875 |
| 2022 | coordenadas | 111,102,875 |

Each file is sorted by `code_state`, `code_muni`. This mirrors the faces pipeline (per-UF staging → national file).

## Approach

1. **`clean_save_one_zip()`** (`R/clean_save.R`)
   - Write the per-UF files to `data/staging/cnefe/{year}/{file}/{zipname}.parquet`, no longer under `data/parquet/`.
   - **Type fix (required to stack the files):** `fread` of 2022 `arquivos` currently guesses `val_comp_elem5` as INT32 in AC, RR, TO and PB, and as text in the other 23 UFs. Add `val_comp_elem1`–`val_comp_elem5` to the character `colClasses`, which also keeps any leading zeros. Other columns already share the same types across all 27 files (checked 2026-12-14).
2. **New functions** (`R/clean_save.R`)
   - `split_cnefe_by_group(groups, staging_paths)`: one `data.frame(path, md5)` per `"{year}/{file}"` group. Same idea as `split_faces_by_year()`: a changed UF rebuilds only its own group's national file.
   - `save_cnefe_national(group, staging)`:
     - stops unless there are 27 files and all have an identical parquet schema;
     - DuckDB `COPY (SELECT * FROM read_parquet([...]) ORDER BY code_state, code_muni, <file row number>) TO ... (FORMAT parquet, COMPRESSION snappy)`. The file row number tie-break keeps each municipality's source row order, so the output is deterministic;
     - `temp_directory` under `data/staging/`, `threads = 4`, `memory_limit = '48GB'` (server: 256 GB RAM);
     - stops unless the output row count equals the sum of the staging row counts.
   - Output: `data/parquet/cnefe/{year}/{file}/cnefe_{file}_{year}.parquet`.
3. **`_targets.R`**: add the targets `cnefe_group` (the 3 groups), `cnefe_staging_by_group` (`iteration = "list"`) and `cnefe_out` (`map(cnefe_group, cnefe_staging_by_group)`, `format = "file"`).
4. **Run** `tar_make()`. `clean_save` changed, so all 27 UF branches are re-cleaned (about 35 min last time; the download is skipped).
5. **Remove the old per-UF files** from `data/parquet/cnefe/{year}/{file}/` (81 files, about 6 GB) only after the national files pass verification. Otherwise a `*.parquet` glob on those folders would count every row twice. The same data stays in staging. **Needs your OK (permanent deletion).**
6. **Docs:** update AGENTS.md (folder structure, Step 3, current outputs, ⚠️ list) and the session log.

## Verification

- 3 national files exist, plus 81 staging files.
- Row counts match the table above; `count(DISTINCT code_state) = 27`.
- Sorted: 0 rows where `(code_state, code_muni)` is lower than the previous row's.
- `val_comp_elem1`–`5` are VARCHAR in all 27 2022 `arquivos` staging files.
- 2010 and 2022 `coordenadas` match the old per-UF files (row count; sums of lat/lon).

## Flags (not fixed here)

- **Downstream:** the copy to ipeadatalake and `ipeadatalake::ler_cnefe()` / `padronizacao_cnefe` read the per-UF paths. They will need to read the new file names.
- Blank `val_comp_elem*` values are `""` in UFs read as character but would have been NA in the ones read as integer. After the fix every UF stores `""`. Blank-vs-NA is left as is.

# Plan: Store CNEFE codes + CEP as character; fix duplicate downloads

**Status:** COMPLETED · **Date:** 2026-11-04

## Context
`fread` auto-types the 2022 codes, so in the parquet `cep`, `code_state`, `code_muni` and `code_district` are int32 and `code_sub_district` is int64. CEPs that start with 0 lose their leading zero: measured in `35_SP.parquet`, **10,043,709 / 22,953,725 rows (43.8%)**, min `cep` = 1001000. SP 2010: 0 affected. In 2010, `read_fwf` guesses `code_state` as double; the other 2010 codes and `cep` are already string. AGENTS.md ⚠️5 / MEMORY.md.

User decisions (AskUserQuestion):
- Make **all codes + CEP character in both years**.
- **Include the `cross()` → `map()` fix**, since the type change forces a full re-download anyway.

Sibling repos searched (padronizacao_cnefe, geocodebr, enderecobr, geocodebr_benchmark, censobr_prep_data, aoppop): no R code reads these outputs, so no downstream breakage found.

## Changes (2 files, ~4 lines)
1. **`R/download_and_save_cnefe.R`, 2022 `arquivos`:** `data.table::fread(files, colClasses = list(character = c("COD_UF","COD_MUNICIPIO","COD_DISTRITO","COD_SUBDISTRITO","COD_SETOR","CEP")))`. These are the source header names, confirmed from `12_AC.zip`. If IBGE renames a header, fread warns and `tar_meta` records the warning.
2. **Same file, 2022 `coordenadas`:** `colClasses = list(character = c("COD_UF","COD_MUN"))`. The header was confirmed as `COD_UF;COD_MUN;COD_ESPECIE;LATITUDE;LONGITUDE;NV_GEO_COORD`.
3. **Same file, 2010:** add `col_types = readr::cols(code_state = "c", code_muni = "c", code_district = "c", code_subdistrict = "c", code_sector = "c", cep = "c")` to `read_fwf` (`.default` is already `col_guess()`). This changes `code_state` only; the other columns are already string and are pinned explicitly.
4. **`_targets.R`:** `download_and_save` gets `pattern = map(get_files_links)` instead of `cross(year, get_files_links)`. That makes 2 branches (one per year), not 4.

`code_address` (`COD_UNICO_ENDERECO`) stays integer: it is a row ID, not a hierarchical code, and has no leading zeros (reviewer note).

### Scope change (user decision, during execution)
The first smoke test showed that IBGE moved the 2022 address files from `Arquivos_CNEFE/UF/` to `Arquivos_CNEFE/CSV/UF/` (same names; `12_AC.zip` byte-identical). The 404 page had overwritten the good raw AC zip, which was restored from the new URL with an identical size. The user chose: **URL fix + 404 guard, using httr2**.

5. **`R/list_files_in_url.R`:** the 2022 prefix becomes `Arquivos_CNEFE/CSV/UF/`.
6. **`R/download_and_save_cnefe.R`:** `httr::GET(write_disk(overwrite = TRUE))` is replaced by `httr2::request() |> req_options(ssl_verifypeer = 0) |> req_progress() |> req_perform(path = <raw>.part)`, followed by a copy to the raw path. `req_perform` errors on HTTP ≥ 400, so a failed download never touches the good zip.
7. **`renv.lock`:** + httr2 1.3.0. `curl` goes 5.2.1 → 8.1.0 and `rlang` 1.1.3 → 1.3.0 (httr2 deps). `lattice` goes 0.21-8 → 0.21-9 because the library was already out of sync. R is recorded as 4.3.2.

Not touched:
- the positional renames (⚠️5, part 1);
- the 2010 `code_subdistrict` vs 2022 `code_sub_district` naming;
- `num_quadra`/`num_face` types;
- the other ⚠️ items.

## Execution
- **a. Baseline (UF 12/AC, all 3 types):** nrow, schema, and a lat/lon checksum from the current parquet files.
- **b0. Leading-zero unit check:** `fread(text = "CEP;X\n01001000;1", sep = ";", colClasses = list(character = "CEP"))$CEP == "01001000"`. AC CEPs start with 699, so AC alone can't show the bug.
- **b. Smoke test:** from the repo root, load `_targets.R`'s libraries and `source()` the 3 `R/` files. Then call `download_and_save_cnefe()` on AC's 3 links from `tar_read(get_files_links)`. This runs outside `targets` and overwrites only the AC files. Compare against the baseline:
  - nrow identical;
  - `class()` of every code column and `cep` is `"character"`, with `nchar(cep) == 8` for all non-NA;
  - no fread warnings (a warning means a pinned header is missing);
  - lat/lon identical (`abs(diff) < 1e-6`);
  - non-code columns unchanged.
- **c. Full rebuild:** `targets::tar_make()` in the background with R 4.3.2. It re-downloads all 81 files from the IBGE FTP, which takes hours. **I'll confirm with you before starting it.**
- **d. Docs:** update AGENTS.md (resolve ⚠️1 and ⚠️5 types, fix the Step 2 text) and MEMORY.md (mark both RESOLVED, with the date).

## Verification (after c)
- `tar_meta(fields = c(error, warning))`: none on `download_and_save`; 2 branches.
- 27 parquet + 27 csv per year × type.
- Schema of every parquet: the code columns and `cep` are `string`.
- SP (`35_SP`, `35`): the count of `cep` with `nchar < 8` is 0; nrow is equal to the pre-fix values (baseline recorded in step a for SP too).
- Report actual output. Anything not run is reported as skipped.

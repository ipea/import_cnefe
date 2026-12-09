---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# R Code Standards

**Standard:** Senior Principal Data Engineer quality. This is ingestion code that downloads and re-encodes official IBGE CNEFE files (2010, 2022), not one-off analysis.

> **Scope:** Applies to `R/` (functions `source()`d by `_targets.R`) and `_targets.R`. The numerical discipline in §6 applies everywhere.

---

## 1. Reproducibility

- Packages are attached at the top of `_targets.R`. Inside `R/*.R` functions, call `pkg::fun()` (e.g. `httr2::request`, `duckdb::duckdb`). Never call `library()` inside a function body.
- Use paths relative to the repo root (`./data_raw/`, `./data/`). Never hardcode `L:/...`, `Z:/...` or `//storage6/...`.
- Call `dir.create(..., recursive = TRUE)` before writing to a new output directory.
- Dependencies are pinned in `renv.lock`. When adding a package, `renv::snapshot()` it.

## 2. Function Design

- Names are `snake_case` with a verb-noun pattern (`list_zipfiles_in_url`, `download_and_save_cnefe`, `detect_year_from_string`).
- Use roxygen-style headers (`@param`, `@return`); `R/utils.R` shows the house style.
- `pattern = map(...)`/`cross(...)` branches must be independent: no shared mutable state across `year`/link branches. Note that `tempdir()` is per R session and shared by every branch run in that session.
- Prefer named, explicit arguments. Put magic constants (fixed-width positions, column-name vectors) in one named object, not inline twice.

## 3. Domain Correctness (CNEFE ingestion)

- **Column names by name, not by position.** 2022 files are renamed with `names(dt) <- c(...)`. A reordered or added column at IBGE silently mislabels every column. Check the source header before renaming (e.g. `data.table::setnames(old =, new =)`).
- **2010 fixed-width layout.** `positions_start`/`positions_end` must match IBGE's layout document exactly: 34 fields, ending at col 558. Any change needs the layout doc cited in a comment.
- **Coordinates.** 2010 lat/lon are DMS strings parsed with `parzer::parse_lat/lon` (west is written `O`, so it is converted to `W` first); 2022 lat/lon are numeric. After a change, report the NA share and check the bounding box (Brazil ≈ lat −34 to 6, lon −74 to −28).
- **IBGE codes keep their type and width.** `code_state` (2), `code_muni` (7), `code_sector` (15), `cep` (8) must not lose leading zeros or be coerced to double. Read them as character when in doubt.
- **Encoding.** 2010 `.txt` files are ISO-8859-1 (`readr::locale(encoding = "ISO-8859-1")`); 2022 CSVs are read by `fread` (check `encoding=` if accents break). The output is UTF-8.
- **One file per UF × year × type.** Expect 27 UFs per year and per 2022 file type (`arquivos`, `coordenadas`). A missing or duplicated UF is a failure, not noise.
- **Downloads.** Go through `httr2::req_perform()` to a `.part` file (it errors on HTTP ≥ 400; never write a response straight over a raw zip). `req_options(ssl_verifypeer = 0)` is a deliberate workaround for the IBGE FTP certificate; don't spread it elsewhere. IBGE moves FTP folders (2026-11-04: `Arquivos_CNEFE/UF/` → `Arquivos_CNEFE/CSV/UF/`). Unzipping uses the system `unzip` binary (`system("unzip ...")`), because `utils::unzip` failed for UFs 29, 31, 33, 35, 41, 43 (commit `0170f69`). Keep that, and check the exit status.

## 4. `targets` Output Pattern

Data are written to `data/parquet/cnefe/{year}/{file}/` and `data/parquet/faces/{year}/` (no csv since 2026-12-03). `cleaned_cnefe`, `faces_uf` and `faces_out` return their paths with `format = "file"`, so `targets` detects missing or stale files. Keep that pattern for any new output step.

## 5. Common Pitfalls

| Pitfall | Impact | Prevention |
|---------|--------|------------|
| Positional `names(dt) <- c(...)` | Silently mislabeled columns | Check the source header, rename by name |
| Numeric coercion of IBGE codes / CEP | Lost leading zeros, broken joins downstream | Read as character |
| `cross()` over a variable the command doesn't use | Duplicate branches, every file processed twice | `map()` over the link target only |
| Reusing `tempdir()` across UFs without cleanup | Wrong files picked up by `list.files()` pattern | Per-UF subdir + `unlink()` after use |
| Hardcoded absolute paths | Breaks on other machines | Relative paths |

## 6. Numerical Discipline

- **No float equality.** Never use `==` on doubles (lat/lon). Use `all.equal()` or a tolerance.
- **Explicit `na.rm = TRUE/FALSE`.** Never rely on the default.
- **No `T` / `F`.** Write `TRUE` / `FALSE`. The existing code uses `T` in a few `dir.create()`/`unlink()` calls; fix those when touching the lines.
- **Integer literals for counts** (`27L`).

## 7. Style

- 2-space indentation (`import_cnefe.Rproj`); lines ≤ 100 characters.

## 8. Code Quality Checklist

```
[ ] pkg::fun() inside R/ functions; no library() in function bodies
[ ] All paths relative
[ ] Functions documented (@param, @return)
[ ] Columns renamed by name; IBGE codes kept as character
[ ] Lat/lon NA share + bounding box reported after coordinate changes
[ ] 27 UFs per year × file type in outputs
[ ] Numerical discipline: no float ==, explicit na.rm, TRUE/FALSE
```

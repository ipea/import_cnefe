# Plan: target step that fixes CNEFE 2022 census-tract assignment

**Status:** SUPERSEDED 2026-12-03 — Step 4 removed uncommitted; tract correction lives in padronizacao_cnefe (user decision)

## Context

In CNEFE 2022, some addresses carry the wrong census tract (setor censitário). This is documented in padronizacao_cnefe, in ipea/padronizacao_cnefe#16 and #23, and in its `MEMORY.md`.

- **2010 codes in a 2022 file.** Some `code_sector` values are 2010 codes. In AC, every code also carries a trailing `P` (16 chars, 410,524 of 410,524 rows).
- **Points outside their tract.** 9.2% of points fall outside the tract their code declares. Most are within 10 m, but 6,797 are more than 1 km away. Nationally, the 6,104 step-1 points beyond 1 km all fall inside some other 2022 tract, so the declared *code* is wrong, not the coordinate.

`padronizacao_cnefe/R/identificacao_setor.R` fixes this with `identificar_setores()`. It runs 5 attempts:

1. The code is already a valid 2022 code.
2. A 2010 code maps 1:1 to a 2022 tract (crosswalk).
3. A 2010 code maps 1:N; take the nearest of those N.
4. Spatial join (`within`).
5. Nearest tract in the municipality.

It then calls `ajustar_pontos_fora_do_setor()`. The goal is a new per-UF target in `import_cnefe` that ports this logic. That puts the fix upstream, next to the data.

## Decisions

**User (2026-11-09), not to be re-proposed:**
- **≤ 1 km outside** the assigned tract: snap the point to the tract border. The snapped coordinates go in new columns `lon_fixed`/`lat_fixed`.
- **> 1 km outside:** keep the coordinate. The sector becomes **the tract that contains the point (spatial join)**. This differs from the sister repo, which sets the sector to NA here.
- `lon_fixed`/`lat_fixed` are **filled for every point**. Where the point did not move, they repeat `lon`/`lat`.

**ASSUMED (unanswered question; recommended options; change at approval):**
- **A1 · Output.** A separate per-UF table keyed on `code_address`: `data/{csv,parquet}/2022/setor_corrigido/NN_UF.*`. The IBGE `arquivos` files stay untouched.
- **A2 · Inputs.** The 2022 tracts are downloaded with `geobr::read_census_tract(code_tract = "all", year = 2022, simplified = FALSE)`, as in the sister repo. The crosswalk is the release parquet `ipeaGIT/padronizacao_cnefe` `v0.5.0/cross_walk_setores_censitarios_2010_2022.parquet`; its URL is checked at implementation. Both are `format = "file"` targets under `data_raw/`.
- **A3 · Fallback.** For a >1 km point that falls inside no polygon, fall back to the nearest tract in the municipality (step-5 logic). Nationally this is expected to be 0 cases.

## New targets (`_targets.R`)

```r
tar_target(census_tracts_2022, download_census_tracts_2022(), format = "file"),
tar_target(tract_crosswalk,    download_tract_crosswalk(),    format = "file"),
tar_target(setor_corrigido,
           fix_census_tract(UFs_vec, cleaned_cnefe, census_tracts_2022, tract_crosswalk),
           pattern = map(UFs_vec, cleaned_cnefe), format = "file")
```

`cleaned_cnefe` is already mapped over `UFs_vec`, so the branches line up. A re-released UF zip invalidates only that UF's fix.

## New files

- **`R/download_census_tracts.R`:** `download_census_tracts_2022()`, ported from the sister repo. Applies `ddbs_make_valid` and writes `data_raw/census_tracts_2022.parquet` (~1.2 GB) with `code_tract, code_state, code_muni, geometry`. Keeps its `while (is.null(...))` retry, capped at 3 tries rather than infinite.
- **`R/download_tract_crosswalk.R`:** downloads the crosswalk with the existing httr2 `.part` → rename pattern from `download_raw_cnefe()`. Returns its path.
- **`R/fix_census_tract.R`:** `fix_census_tract(abbrev_uf, uf_paths, tracts_path, crosswalk_path)`.
  - **Input:** picks the UF's `2022/arquivos/*.parquet` from `uf_paths` by path segment and reads `code_address, code_state, code_muni, code_sector, lon, lat` with duckdb. `unique()` it, as in the sister repo.
    - Assert 1 row per `code_address`. In AC, coordinates are already unique per address (0 conflicts).
    - Normalize the code to `code_sector_original` (raw) and a 15-char code with the trailing `P` removed.
  - **Steps 1–5:** same order and assertions as `identificar_setores()`, with these deviations:
    - codes stay **character** (never `as.numeric`, per `r-code-conventions` §3); the crosswalk is converted to 15-char character;
    - reads local parquet instead of `ipeadatalake`;
    - duckdb `SET threads = 2`, because crew already runs 8 workers.
  - **Final adjustment:** a port of `ajustar_pontos_fora_do_setor()` (dissolve multipart tracts, `ST_CoveredBy`, `ST_ClosestPoint` on the boundary, `ST_Distance_Sphere`). The >1 km branch changes, per the user's decision:
    - **inside:** sector kept; `lon_fixed`/`lat_fixed` = `lon`/`lat`; `dist_metros` 0.
    - **≤ 1 km outside:** sector kept; snapped coordinates; `ajustado = TRUE`.
    - **> 1 km outside:** sector = the tract containing the point (`ST_CoveredBy` join against the dissolved tracts of the same UF; ties → smallest `code_tract`); A3 fallback; coordinates kept; `reatribuido = TRUE`.
    - **sector missing from the tract layer:** coordinates kept, sector kept, counted and reported (as in the sister repo).
  - **Output columns:**
    - `code_address, code_state, code_muni`;
    - `code_sector_original` (raw IBGE);
    - `code_sector` (15-char, corrected; never NA unless the A3 fallback fails, in which case it errors);
    - `step` (1–5), `dist_metros`, `ajustado`, `reatribuido`;
    - `lon, lat` (IBGE) and `lon_fixed, lat_fixed`.

    It writes csv and parquet and returns both paths.
  - **Messages:** `cli` reports, per UF, the counts by step and the numbers adjusted, reassigned and without a tract.

## Other edits

- **renv:** `renv::install(c("geobr", "duckspatial", "sf"))`, plus anything else missing (`glue` and `cli` are already locked). Record only those packages in `renv.lock`, and diff before keeping it: an earlier blind `snapshot()` downgraded entries.
- **`_targets.R`:** add `geobr`, `duckspatial`, `sf` to `packages`.
- **`AGENTS.md`:** target chain, a new **Step 4** at function level, the folder tree, and ⚠️ notes:
  - the >1 km rule deliberately differs from padronizacao_cnefe;
  - the meaning of the `P` suffix is unknown;
  - the tract layer depends on geobr.

  `MEMORY.md`: `[LEARN:decision]` with the user's rules above. Session log.

## Flagged, not fixed

- The sister's `code_muni <- substring(code_sector, 1, 7)` in steps 3 and 5 is fine for 2010 and 2022 codes alike.
- The sister repo strips the `P` and stores numeric codes. We keep character, so the output is not byte-comparable to its `relacao_endereco_setor`; the comparison below casts.

## Verification

1. **Parse and DAG.** `tar_validate()`, then `tar_outdated()`: only the 3 new targets should be outdated, and nothing upstream.
2. **AC only.** Build the two input targets, then call `fix_census_tract("AC", …)` in a scratch script, writing to scratch. Check:
   - rows = distinct `code_address` (373,843);
   - 0 NA in `code_sector`, `lon_fixed`, `lat_fixed`;
   - `lon_fixed == lon` wherever `!ajustado` (tolerance);
   - every reassigned point lies inside its new tract;
   - snapped distances ≤ 1000 m.
3. **Cross-check against the sister repo** `padronizacao_cnefe/data/relacao_endereco_setor/2022/12_AC.parquet` (same algorithm, possibly an older CNEFE release). Compare, after casting:
   - step counts;
   - `code_sector` agreement for steps 1–4;
   - `lon`/`lat` agreement for `ajustado`.

   Explain every difference.
4. **Full run.** `tar_make()` in the background, which builds only the new targets. Check:
   - 27 csv and 27 parquet in `2022/setor_corrigido`;
   - national step totals against #16 (97,948,430 / 524,655 / 4,228,504 / 3,695,205 / 105; total 106,396,899);
   - roughly 6.8k reassigned, against #23.

   Report the actual numbers. Rerun `tar_outdated()`: it should show 0.


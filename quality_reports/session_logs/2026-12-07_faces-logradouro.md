# Session log 2026-12-07: faces de logradouro pipeline

**Plan:** quality_reports/plans/2026-12-07_faces-logradouro.md (APPROVED 2026-12-07)

## Goal
Add an IBGE "faces de logradouro" (2010, 2022) targets pipeline under CNEFE's rules, and move CNEFE paths under `cnefe/`.

## Key decisions (user)
- Raw: data_raw/faces_logradouro/{year}/{UF}/{zip}; CNEFE raw: data_raw/cnefe/{year}/{file}/{UF}/{zip}.
- Output: one file per year, data/parquet/faces/{year}/faces_{year}.parquet, written with duckspatial; CNEFE: data/parquet/cnefe/{year}/{file}/.
- Read the .shp files; transform to EPSG:4674; all strings UTF-8 (as geobr), codes stay character.

## Context
- 2022: 27 UF shp zips (1,046 MB) on geoftp; 2010: 10,906 district zips in 27 UF folders.
- ipeadatalake reads its own copy (//storage6/bases/DADOS/PUBLICO/CNEFE/parquet), not this repo's data/.
- CNEFE path change forces a re-download of all 81 zips (download_raw_cnefe never skips).

## Log
- Plan saved; mighty-cooking-rossum.md restored from git.
- Step 1 edits: data_raw/cnefe/ and data/parquet/cnefe/ (2 string changes + doc comments); tar_make running in background.
- Step 0 findings (samples: 2022 AC; 2010 AC 12000130500, BH 31062000562, SP 35503080100):
  - 2010 zip = 3 layers (_face, _setor, _subdistrito) + png/xml; 2022 UF zip = one {muni}_faces_de_logradouros_2022.shp per municipality in a {UF}/ folder (AC 22).
  - Encoding: 2010 no .cpg, DBF LDID 0x57 (Windows-1252); 2022 .cpg = UTF-8. No non-ASCII strings in 55,309 sample rows (names unaccented); 0 invalid UTF-8.
  - CRS: all EPSG:4674. Geometry: 2010 LINESTRING + MULTILINESTRING mixed; 2022 LINESTRING.
  - 2010 cols: ID CD_GEO CD_SETOR CD_QUADRA CD_FACE NM_TIPO_LO NM_TITULO_ NM_NOME_LO TOT_RES TOT_GERAL; 2022: CD_SETOR(16, trailing P) CD_QUADRA CD_FACE NM_TIP_LOG NM_TIT_LOG NM_LOG TOT_RES TOT_GERAL(double). Codes are already character, fixed width.
  - duckspatial: ddbs_read_vector deprecated (reads tables). ddbs_open_dataset(path, read_shp_mode = "GDAL", gdal_open_options = "ENCODING=...") reads /vsizip/ (default ST_ReadSHP cannot); adds OGC_FID. ddbs_write_dataset writes GeoParquet with geo metadata; CRS round-trips.
  - extract_url() parses geoftp: 2022 27 zips; 2010 AC 23, MG 1,767, SP 1,036 (match).
- Step 1 verified 2026-12-08: tar_make 36 min, 0 errors, outdated empty; 81 new zips md5-identical to old (no re-release); rows 81,552,176 / 111,102,875 / 111,102,875 (= 2026-12-03); same 2 parzer warnings. Old trees data_raw/{2010,2022}, data/parquet/{2010,2022} kept until user consents.
- User decisions 2026-12-07: faces keep IBGE column names (lowercased); add code_state/code_muni from cd_setor.
- R/faces.R written: list_faces_zip_urls, download_raw_faces (max_active 2), clean_save_faces (GDAL /vsizip/, explicit ENCODING, declared schema per year, .prj CRS -> ST_Transform if not 4674, mojibake check), save_faces_year (view over 27 staging files, ddbs_write_dataset). Tested on samples: schema, geo metadata, CRS 4674, 0 invalid, combine rows add up, transform keeps lon/lat.
- duckspatial notes: ddbs_open_dataset needs read_shp_mode = "GDAL" for /vsizip/; takes one path only (combine via read_parquet view). sf here has no Parquet driver (read GeoParquet via duckspatial). unz() returned empty .prj text -> utils::unzip to temp dir.
- Mojibake check corrected: literal "Ã" is legit in Portuguese caps; pattern is "Ã" + U+0080-U+00BF.
- 2010 faces: rows with all attributes NA exist upstream (BH sample 1,801 of 7,142, 153 of 797 km); kept as-is, code_state/code_muni NA there.
- Step 3 audit: CNEFE parquet all valid UTF-8; 0 mojibake rows; non-ASCII only 169 rows in 2010 (correct accents: "NÃO ESPECIFICAD", "Espécie trocada pelo sistema."). No change.
- Run 1 of faces stopped: 2010 ES/32001022800.zip has no _face layer (only setor/subdistrito + face .xml). Fix: skip such zips with a warning (stop if none in a UF, or >1 face layer). Rerunning.
- Faces run 2 (2026-12-08): 0 errors, outdated empty. 10,906 + 27 zips; 27 + 27 staging; faces_2010 10,573,985 rows (861 MB), faces_2022 13,854,932 rows (1,040 MB); CRS 4674. 96 2010 zips without face layer (14 UFs, warnings). 2010: 2,469,942 rows with NA codes, 3,752 placeholder sector codes, 76 invalid + 1 null geometry. AC join 74.8% of distinct CNEFE faces (bar 95%): 8,864 sectors absent from faces, 2,657 quadra/face missing; 67.3% by address. Reported, not fixed (AGENTS ⚠️13-15).
- renv snapshot: +13 packages (sf, duckspatial, geoarrow, nanoarrow, s2, units, wk, uuid, classInt, e1071, proxy, KernSmooth, class); R 4.6.1 / Matrix 1.7-5 restored; no downgrades.
- Docs: AGENTS.md (tree, paths, faces section, ⚠️13-15), MEMORY.md (4 entries), README, 3 .agents files.
- Open: code_state/code_muni source (cd_setor vs file name) for the user; old CNEFE trees await deletion consent; nothing committed.

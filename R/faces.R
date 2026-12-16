# Faces de logradouro (IBGE street-block faces), Censuses 2010 and 2022.
# Raw zips: data_raw/faces_logradouro/{year}/{UF}/{zip}
# Output:   data/parquet/faces/{year}/faces_{year}.parquet (one file per year)
# Staging:  data/staging/faces/{year}/{UF}.parquet (one file per UF, combined per year)

faces_base_url <- "https://geoftp.ibge.gov.br/recortes_para_fins_estatisticos/malha_de_setores_censitarios/"

#' List the faces de logradouro zip URLs of one census year
#'
#' 2022: one zip per UF in `.../shp/`. 2010: one zip per district in 27 UF folders.
#'
#' @param year 2010 or 2022.
#' @return data.frame with columns `year`, `uf`, `url` (one row per zip).
list_faces_zip_urls <- function(year){

  if (year == 2022) {
    ftp <- paste0(faces_base_url, "censo_2022/base_de_faces_de_logradouros_versao_2022_censo_demografico/shp/")
    zips <- grep("^[A-Z]{2}_faces_de_logradouros_2022_shp[.]zip$", extract_url(ftp), value = TRUE)
    out <- data.frame(year = year, uf = substr(zips, 1, 2), url = paste0(ftp, zips))
  }

  if (year == 2010) {
    ftp <- paste0(faces_base_url, "censo_2010/base_de_faces_de_logradouros_versao_2010/")
    out <- lapply(enderecobr::codigos_estados$abrev_estado, function(uf){
      zips <- grep("^[0-9]+[.]zip$", extract_url(paste0(ftp, uf, "/")), value = TRUE)
      data.frame(year = rep(year, length(zips)), uf = rep(uf, length(zips)),
                 url = paste0(ftp, uf, "/", zips))
    })
    out <- do.call(rbind, out)
  }

  if (length(unique(out$uf)) != 27L) {
    stop("Expected faces zips for 27 UFs in ", year, ", found ", length(unique(out$uf)))
  }
  return(out)
}


#' Download the faces de logradouro zips of one year x UF
#'
#' Same safeguards as `download_raw_cnefe()`: downloads go to `.part` files, so a
#' failed download never overwrites a good zip. Kept separate from
#' `download_raw_cnefe()` so changes here never invalidate the CNEFE download.
#'
#' @param links data.frame with `year`, `uf`, `url` (one `tar_group_by()` group).
#' @return Character vector of local zip paths.
download_raw_faces <- function(links){

  dest <- paste0("./data_raw/faces_logradouro/", links$year, "/", links$uf, "/", basename(links$url))
  for (d in unique(dirname(dest))) dir.create(d, recursive = TRUE, showWarnings = FALSE)

  # Skip zips already on disk, so a rerun after a failed download only fetches what
  # is missing (user decision 2026-12-15). A zip IBGE re-releases under the same name
  # is therefore not refreshed: delete it to force a new download.
  todo <- !file.exists(dest) | file.size(dest) == 0
  if (!any(todo)) return(dest)
  url_todo <- links$url[todo]
  dest_todo <- dest[todo]

  tmp_paths <- paste0(dest_todo, ".part")
  on.exit(unlink(tmp_paths), add = TRUE)
  reqs <- lapply(url_todo, function(link) {
    httr2::request(link) |>
      httr2::req_options(ssl_verifypeer = 0) |>
      httr2::req_retry(max_tries = 3)
  })
  # max_active = 2: up to 8 crew workers run at once; keep the load on geoftp low
  resps <- httr2::req_perform_parallel(reqs, paths = tmp_paths, on_error = "continue",
                                       max_active = 2, progress = FALSE)

  ok <- vapply(resps, inherits, logical(1), "httr2_response")
  moved <- file.rename(tmp_paths[ok], dest_todo[ok])
  if (!all(moved)) stop("Could not move .part file(s) to: ", paste(dest_todo[ok][!moved], collapse = ", "))
  if (any(!ok)) {
    stop("Failed to download ", sum(!ok), " file(s):\n", paste(url_todo[!ok], collapse = "\n"))
  }
  return(dest)
}


# Columns of the face layers and their output types (checked 2026-12-07).
# Every layer must have exactly these columns; codes are character. TOT_* are
# address counts: GDAL reads them as INTEGER (2010) / DOUBLE (2022); both are
# written as INTEGER (a non-whole value stops the run, see clean_save_faces()).
faces_schema <- list(
  "2010" = c(ID = "DOUBLE", CD_GEO = "VARCHAR", CD_SETOR = "VARCHAR", CD_QUADRA = "VARCHAR",
             CD_FACE = "VARCHAR", NM_TIPO_LO = "VARCHAR", NM_TITULO_ = "VARCHAR",
             NM_NOME_LO = "VARCHAR", TOT_RES = "INTEGER", TOT_GERAL = "INTEGER"),
  "2022" = c(CD_SETOR = "VARCHAR", CD_QUADRA = "VARCHAR", CD_FACE = "VARCHAR",
             NM_TIP_LOG = "VARCHAR", NM_TIT_LOG = "VARCHAR", NM_LOG = "VARCHAR",
             TOT_RES = "INTEGER", TOT_GERAL = "INTEGER")
)

# Mojibake: a UTF-8 two-byte sequence C3 xx read as Windows-1252 shows up as "Ã"
# followed by the cp1252 character of byte xx (0x80-0xBF). Bytes 0xA0-0xBF map to
# U+00A0-U+00BF; bytes 0x80-0x9F map to these characters (e.g. "É" -> "Ã‰").
faces_mojibake_regex <- paste0(
  "\u00c3[\u00a0-\u00bf\u0080-\u009f",
  "\u20ac\u201a\u0192\u201e\u2026\u2020\u2021\u02c6\u2030\u0160\u2039\u0152\u017d",
  "\u2018\u2019\u201c\u201d\u2022\u2013\u2014\u02dc\u2122\u0161\u203a\u0153\u017e\u0178]"
)

# Source encoding: 2010 .dbf have no .cpg and LDID 0x57 (Windows-1252); 2022 ship a .cpg = UTF-8.
faces_encoding <- c("2010" = "WINDOWS-1252", "2022" = "UTF-8")


#' Read, clean and save the faces de logradouro of one year x UF
#'
#' Reads every face layer of the UF's zips with GDAL (`/vsizip/`, explicit
#' source encoding), keeps IBGE's column names (lowercased), adds `code_state`
#' and `code_muni` from the layer name (2010 `{code_muni}{district}_face.shp`,
#' 2022 `{code_muni}_faces_...shp`), transforms to EPSG:4674 if needed, and
#' writes a staging GeoParquet with duckspatial.
#'
#' @param zip_paths Raw zip paths of one year x UF (`data_raw/faces_logradouro/{year}/{UF}/`).
#' @return Path of the staging parquet `data/staging/faces/{year}/{UF}.parquet`.
clean_save_faces <- function(zip_paths){

  year <- unique(basename(dirname(dirname(zip_paths))))
  uf <- unique(basename(dirname(zip_paths)))
  if (length(year) != 1L || length(uf) != 1L) stop("Expected zips of one year and one UF")
  message("\nProcessing faces: ", year, " ", uf, " (", length(zip_paths), " zips)\n")
  schema <- faces_schema[[year]]
  encoding <- faces_encoding[[year]]

  # face layers: a 2010 zip holds {code}_face/_setor/_subdistrito; a 2022 zip one shp per municipality
  layers <- lapply(zip_paths, function(z){
    shp <- grep("[.]shp$", utils::unzip(z, list = TRUE)$Name, value = TRUE)
    if (year == "2010") shp <- grep("_face[.]shp$", shp, value = TRUE)
    # some 2010 district zips ship no face layer (only _setor/_subdistrito); skip and warn
    if (length(shp) == 0L) return(NULL)
    if (year == "2010" && length(shp) != 1L) {
      stop("Unexpected face layers in ", z, ": ", paste(shp, collapse = ", "))
    }
    # source CRS from the .prj (extracted to a temp dir; unz() returns empty text for these zips)
    exdir <- tempfile("faces_prj_")
    on.exit(unlink(exdir, recursive = TRUE), add = TRUE)
    want_prj <- sub("[.]shp$", ".prj", shp)
    missing_prj <- setdiff(want_prj, utils::unzip(z, list = TRUE)$Name)
    if (length(missing_prj) > 0L) stop("No .prj (CRS) in ", z, " for: ", paste(missing_prj, collapse = ", "))
    prj <- utils::unzip(z, files = want_prj, exdir = exdir, junkpaths = TRUE)
    epsg <- vapply(prj, function(p){
      wkt <- paste(readLines(p, warn = FALSE), collapse = "")
      e <- sf::st_crs(wkt)$epsg
      if (is.na(e)) stop("Unknown CRS in ", z, "/", basename(p))
      e
    }, numeric(1), USE.NAMES = FALSE)
    data.frame(path = paste0("/vsizip/", normalizePath(z, winslash = "/"), "/", shp), epsg = epsg,
               code_muni = substr(basename(shp), 1, 7))
  })
  no_face <- basename(zip_paths)[vapply(layers, is.null, logical(1))]
  if (length(no_face) == length(zip_paths)) stop("No face layer in any zip of ", year, " ", uf)
  if (length(no_face) > 0L) {
    warning(length(no_face), " zip(s) without a face layer in ", year, " ", uf, ": ",
            paste(no_face, collapse = ", "), call. = FALSE)
  }
  layers <- do.call(rbind, layers)

  # municipality code from the layer name: 7 digits, starting with the UF's code
  ufs <- enderecobr::codigos_estados
  code_state <- as.character(ufs$codigo_estado[ufs$abrev_estado == uf])
  bad_muni <- !grepl("^[0-9]{7}$", layers$code_muni) | substr(layers$code_muni, 1, 2) != code_state
  if (any(bad_muni)) {
    stop("Unexpected municipality code in layer name(s): ", paste(layers$path[bad_muni], collapse = ", "))
  }

  con <- duckspatial::ddbs_create_conn(threads = 2)
  on.exit(duckspatial::ddbs_stop_conn(con), add = TRUE)
  # duckdb 2.0.1 intermittently corrupts this in-memory table ("Corrupted Roaring segment",
  # 1 in 3 runs on 2022 AL; 0 in 9 with roaring off). Found and fixed 2026-12-15.
  DBI::dbExecute(con, "SET disabled_compression_methods = 'roaring'")

  # INTEGER columns: stop on a non-whole value instead of letting CAST round it
  src_col <- ifelse(schema == "INTEGER",
    sprintf("CASE WHEN %1$s IS NULL OR %1$s = floor(%1$s) THEN %1$s ELSE error('Non-integer %1$s') END",
            names(schema)),
    names(schema))
  cols <- paste0("CAST(", src_col, " AS ", schema, ") AS ", tolower(names(schema)), collapse = ", ")
  for (i in seq_len(nrow(layers))) {
    src <- sprintf("ST_Read('%s', open_options = ['ENCODING=%s'])", layers$path[i], encoding)

    # every layer must have exactly the expected columns (besides geometry)
    found <- DBI::dbGetQuery(con, paste("DESCRIBE SELECT * FROM", src))
    found <- setdiff(found$column_name, c("geom", "OGC_FID"))
    if (!setequal(found, names(schema))) {
      stop("Unexpected columns in ", layers$path[i], ": ", paste(sort(found), collapse = ", "))
    }

    geom <- if (layers$epsg[i] == 4674) "geom" else
      sprintf("ST_Transform(geom, 'EPSG:%d', 'EPSG:4674', always_xy := true)", layers$epsg[i])
    # geometry column is named "geometry" and is always the last column
    query <- sprintf("SELECT '%s' AS code_state, '%s' AS code_muni, %s, %s AS geometry FROM %s",
                     code_state, layers$code_muni[i], cols, geom, src)
    DBI::dbExecute(con, paste(if (i == 1L) "CREATE TABLE faces AS" else "INSERT INTO faces", query))
  }

  # mojibake check (see faces_mojibake_regex)
  txt <- tolower(names(schema)[schema == "VARCHAR" & grepl("^NM_", names(schema))])
  bad <- DBI::dbGetQuery(con, sprintf("SELECT count(*) AS n FROM faces WHERE %s",
    paste0("regexp_matches(", txt, ", '", faces_mojibake_regex, "')", collapse = " OR ")))$n
  if (bad > 0) stop(bad, " faces with mis-encoded names in ", year, " ", uf)

  out <- paste0("./data/staging/faces/", year, "/", uf, ".parquet")
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  write_faces_parquet(con, "faces", out)
  return(out)
}


#' Write a duckdb table/view of faces as GeoParquet
#'
#' Project convention for GeoParquet outputs: geometry column named "geometry"
#' and placed last, CRS EPSG:4674, SNAPPY compression. The data never becomes an
#' sf/tibble in R (duckdb writes it directly), so there are no extra R classes.
#'
#' @param con duckspatial connection holding `tbl_name`.
#' @param tbl_name Table or view with a `geometry` column.
#' @param path Output `.parquet` path.
write_faces_parquet <- function(con, tbl_name, path){
  cols <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", tbl_name))$column_name
  if (utils::tail(cols, 1) != "geometry") stop("The last column of ", tbl_name, " must be 'geometry'")
  x <- duckspatial::as_duckspatial_df(dplyr::tbl(con, tbl_name), conn = con, crs = "EPSG:4674", geom_col = "geometry")
  duckspatial::ddbs_write_dataset(x, path, conn = con, crs = "EPSG:4674", overwrite = TRUE,
                                  parquet_compression = "SNAPPY", quiet = TRUE)
}


#' Split the staging files by year, with their md5
#'
#' One list element per year (in the order of `years`). The md5 makes each
#' element change only when that year's staging files change, so the yearly
#' `faces_out` branch of the other year is not rebuilt.
#'
#' @param years Census years, e.g. `c(2010, 2022)`.
#' @param staging_paths Paths returned by `clean_save_faces()` (all years).
#' @return List of data.frames with columns `path`, `md5`.
split_faces_by_year <- function(years, staging_paths){
  lapply(years, function(y){
    f <- sort(staging_paths[basename(dirname(staging_paths)) == as.character(y)])
    data.frame(path = f, md5 = unname(tools::md5sum(f)))
  })
}


#' Combine the staging files of one year into the national faces file
#'
#' @param year 2010 or 2022.
#' @param staging data.frame (`path`, `md5`) of that year, from `split_faces_by_year()`.
#' @return Path of `data/parquet/faces/{year}/faces_{year}.parquet`.
save_faces_year <- function(year, staging){

  f <- staging$path
  if (length(f) != 27L) stop("Expected 27 staging files for ", year, ", found ", length(f))
  if (!all(basename(dirname(f)) == as.character(year))) stop("Staging files of another year passed for ", year)

  con <- duckspatial::ddbs_create_conn()
  on.exit(duckspatial::ddbs_stop_conn(con), add = TRUE)
  # ddbs_open_dataset() takes a single path, so read the exact 27 files through a view
  files <- paste0("'", normalizePath(f, winslash = "/"), "'", collapse = ", ")
  DBI::dbExecute(con, sprintf("CREATE VIEW faces AS SELECT * FROM read_parquet([%s])", files))

  out <- paste0("./data/parquet/faces/", year, "/faces_", year, ".parquet")
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  write_faces_parquet(con, "faces", out)
  return(out)
}

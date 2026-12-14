#' Clean and save the CNEFE files of one state
#'
#' Unzips each raw file of a UF (2010, 2022 arquivos, 2022 coordenadas), reads
#' it, standardizes column names and writes it to the staging folder
#' `data/staging/cnefe/{year}/{file}/`.
#'
#' @param abbrev_uf Two-letter state abbreviation, e.g. `"AC"`.
#' @param zip_paths Character vector of raw zip paths (`data_raw/cnefe/{year}/{file}/{UF}/*.zip`).
#' @return Character vector with the paths of the written staging parquet files.
clean_save <- function(abbrev_uf, zip_paths){

  # select the zips of this UF by their folder name (never grepl on full paths)
  zip_paths <- zip_paths[basename(dirname(zip_paths)) == abbrev_uf]
  if (length(zip_paths) != 3L) {
    stop("Expected 3 raw zips for ", abbrev_uf, ", found ", length(zip_paths))
  }

  out <- lapply(zip_paths, clean_save_one_zip, abbrev_uf = abbrev_uf)
  return(unlist(out))
}


clean_save_one_zip <- function(raw_zip_path, abbrev_uf){

  # path is data_raw/cnefe/{year}/{file}/{UF}/{zip}
  file <- basename(dirname(dirname(raw_zip_path)))
  year <- basename(dirname(dirname(dirname(raw_zip_path))))
  message(paste0("\nProcessing UF: ", year, " ", abbrev_uf, " (", file, ")", "\n"))

  ## Unzip into a dir used only by this zip
  exdir <- tempfile("cnefe_")
  dir.create(exdir)
  # delete the unzipped .txt/.csv on exit (also on error) and check it is gone
  on.exit({
    unlink(exdir, recursive = TRUE, force = TRUE)
    if (dir.exists(exdir)) warning("Could not delete temp dir ", exdir)
  }, add = TRUE)
  status <- system(paste("unzip -q", shQuote(raw_zip_path), "-d", shQuote(exdir)))
  if (status != 0L) stop("unzip failed (status ", status, ") for ", raw_zip_path)
  files <- list.files(exdir, full.names = TRUE)
  if (length(files) != 1L) {
    stop("Expected 1 file in ", raw_zip_path, ", found ", length(files))
  }

  if (year == "2010") {
    temp_dt <- read_cnefe_2010(files)
  }

  if (year == "2022") {

    if (file == "arquivos") {

      # Read file (IBGE codes, CEP and complement values as character to preserve
      # leading zeros; fread guessed VAL_COMP_ELEM5 as integer in 4 UFs, which
      # broke stacking the UFs into the national file). Blank fields are read as
      # NA (null in parquet), as in 2010, not as "" (fread's default for text)
      temp_dt <- data.table::fread(files, na.strings = c("NA", ""), colClasses = list(character = c(
        'COD_UF', 'COD_MUNICIPIO', 'COD_DISTRITO', 'COD_SUBDISTRITO', 'COD_SETOR', 'CEP',
        paste0('VAL_COMP_ELEM', 1:5))))

      names(temp_dt) <- c('code_address','code_state','code_muni','code_district','code_sub_district',
                          'code_sector','num_quadra','num_face','cep','desc_localidade','nom_tipo_seglogr',
                          'nom_titulo_seglogr','nom_seglogr','num_adress','dsc_modificador',
                          'nom_comp_elem1','val_comp_elem1','nom_comp_elem2','val_comp_elem2',
                          'nom_comp_elem3','val_comp_elem3','nom_comp_elem4','val_comp_elem4',
                          'nom_comp_elem5','val_comp_elem5','lat', 'lon','nv_geo_coord',
                          'cod_especie','dsc_estabelecimento','cod_indicador_estab_endereco',
                          'cod_indicador_const_endereco','cod_indicador_finalidade_const','cod_tipo_especi')

    } else {
      # Read file (IBGE codes as character)
      temp_dt <- data.table::fread(files, colClasses = list(character = c('COD_UF', 'COD_MUN')))

      # melhor usar dplyr rename para checar nomes de origem !!!!!
      names(temp_dt) <- c('code_state','code_muni', 'code_especie','lat', 'lon','nv_geo_coord')
      cols <- c('code_state','code_muni', 'code_especie','nv_geo_coord', 'lat', 'lon')
      temp_dt <- temp_dt[, ..cols]
    }
  }

  # save per-UF staging .parquet (csv output dropped 2026-12-03); the national
  # file is built from these by save_cnefe_national()
  out_name <- sub("\\.zip$", "", basename(raw_zip_path))
  parquet_path <- paste0("./data/staging/cnefe/", year, "/", file, "/", out_name, ".parquet")
  dir.create(dirname(parquet_path), recursive = TRUE, showWarnings = FALSE)
  arrow::write_parquet(temp_dt, parquet_path)

  rm(temp_dt); gc()
  return(parquet_path)
}


#' Split the CNEFE staging files by year x file type, with their md5
#'
#' One list element per group (in the order of `groups`). The md5 makes each
#' element change only when that group's staging files change, so the national
#' files of the other groups are not rebuilt.
#'
#' @param groups Character vector of `"{year}/{file}"`, e.g. `"2022/arquivos"`.
#' @param staging_paths Paths returned by `clean_save()` (all UFs).
#' @return List of data.frames with columns `path`, `md5`.
split_cnefe_by_group <- function(groups, staging_paths){
  grp <- paste0(basename(dirname(dirname(staging_paths))), "/", basename(dirname(staging_paths)))
  lapply(groups, function(g){
    f <- sort(staging_paths[grp == g])
    data.frame(path = f, md5 = unname(tools::md5sum(f)))
  })
}


#' Combine the 27 staging files of one year x file type into the national file
#'
#' Rows are sorted by `code_state`, `code_muni`; within a municipality they keep
#' the row order of the IBGE file, so the output is deterministic.
#'
#' @param group `"{year}/{file}"`, e.g. `"2022/arquivos"`.
#' @param staging data.frame (`path`, `md5`) of that group, from `split_cnefe_by_group()`.
#' @return Path of `data/parquet/cnefe/{year}/{file}/cnefe_{file}_{year}.parquet`.
save_cnefe_national <- function(group, staging){

  f <- staging$path
  year <- dirname(group)
  file <- basename(group)
  if (length(f) != 27L) stop("Expected 27 staging files for ", group, ", found ", length(f))
  grp <- paste0(basename(dirname(dirname(f))), "/", basename(dirname(f)))
  if (!all(grp == group)) stop("Staging files of another group passed for ", group)

  tmp <- tempfile("duckdb_cnefe_", tmpdir = normalizePath("./data/staging", winslash = "/"))
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit({
    DBI::dbDisconnect(con, shutdown = TRUE)
    unlink(tmp, recursive = TRUE, force = TRUE)
  }, add = TRUE)
  DBI::dbExecute(con, "SET threads = 4")
  DBI::dbExecute(con, "SET memory_limit = '48GB'")
  DBI::dbExecute(con, sprintf("SET temp_directory = %s", sql_quote(tmp)))

  fp <- sql_quote(normalizePath(f, winslash = "/"))

  # all 27 files must have the same columns and types (no silent casts)
  schemas <- vapply(fp, function(x){
    s <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM read_parquet(%s)", x))
    paste(s$column_name, s$column_type, sep = ":", collapse = "|")
  }, character(1))
  if (length(unique(schemas)) != 1L) {
    stop("Staging files of ", group, " differ in schema: ",
         paste(basename(f)[schemas != schemas[1]], collapse = ", "), " vs ", basename(f)[1])
  }

  n_in <- sum(DBI::dbGetQuery(con, sprintf(
    "SELECT num_rows FROM parquet_file_metadata([%s])",
    paste(fp, collapse = ", ")))$num_rows)

  out <- paste0("./data/parquet/cnefe/", year, "/", file, "/cnefe_", file, "_", year, ".parquet")
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  # write to a .part file and move it over the output only after the row-count
  # check, so a failed or partial build never replaces the last good file
  part_abs <- paste0(normalizePath(out, winslash = "/", mustWork = FALSE), ".part")
  on.exit(unlink(part_abs), add = TRUE)

  DBI::dbExecute(con, sprintf(
    "COPY (
       SELECT * EXCLUDE (filename, file_row_number)
       FROM read_parquet([%s], filename = true, file_row_number = true)
       ORDER BY code_state, code_muni, filename, file_row_number
     ) TO %s (FORMAT parquet, COMPRESSION snappy)",
    paste(fp, collapse = ", "), sql_quote(part_abs)))

  n_out <- DBI::dbGetQuery(con, sprintf("SELECT count(*) AS n FROM read_parquet(%s)", sql_quote(part_abs)))$n
  if (n_out != n_in) stop(group, ": national file has ", n_out, " rows, staging files ", n_in)

  if (!file.rename(part_abs, out)) stop("Could not move ", part_abs, " to ", out)
  return(out)
}


#' Quote a string as a SQL literal (single quotes, embedded `'` doubled)
#'
#' @param x Character vector, e.g. file paths.
#' @return `x` wrapped in single quotes, safe to paste into DuckDB SQL.
sql_quote <- function(x){
  paste0("'", gsub("'", "''", x, fixed = TRUE), "'")
}


#' Carry 60 minutes into the degrees of a "DD MM SS.SSSS H" coordinate
#'
#' A few 2010 coordinates have 60 minutes (e.g. `"01 60 0.0000 S"`), which parzer
#' (>= 0.6) rejects. They are rewritten as one more degree and 0 minutes
#' (`"02 00 0.0000 S"`). Other values are returned unchanged.
#'
#' @param x Character vector of raw DMS coordinates.
#' @return `x` with 60-minute values carried.
carry_60_minutes <- function(x){
  idx <- grepl("^\\d+\\s+60\\s+", x)
  deg <- as.integer(sub("^(\\d+).*$", "\\1", x[idx]))
  x[idx] <- paste0(sprintf("%02d", deg + 1L), " 00 ", sub("^\\d+\\s+60\\s+", "", x[idx]))
  x
}

#' Read a 2010 CNEFE fixed-width .txt file with DuckDB
#'
#' @param txt_path Path to the unzipped 2010 `.txt` file (ISO-8859-1).
#' @return A data.table; every column is character except `lat`/`lon` (numeric).
read_cnefe_2010 <- function(txt_path){

  # Definindo as posições iniciais e finais com base na imagem fornecida
  positions_start <- c(
    1, 3, 8, 10, 12, 16, 17, 37, 67, 127, 135, 142, 162, 172, 192,
    202, 222, 232, 252, 262, 282, 292, 312, 322, 337, 352, 412,
    472, 474, 514, 515, 545, 548, 551
  )

  positions_end <- c(
    2, 7, 9, 11, 15, 16, 36, 66, 126, 134, 141, 161, 171, 191, 201,
    221, 231, 251, 261, 281, 291, 311, 321, 336, 351, 411, 471,
    473, 513, 514, 544, 547, 550, 558
  )

  # Nomeando as colunas
  column_names <- c(
    'code_state', 'code_muni', 'code_district', 'code_subdistrict',
    'code_sector', 'situacao_setor', 'nom_tipo_seglogr', 'nom_titulo_seglogr',
    'nome_logradouro', 'num_adress', 'modificador_numero',
    'nom_comp_elem1','val_comp_elem1','nom_comp_elem2','val_comp_elem2',
    'nom_comp_elem3','val_comp_elem3','nom_comp_elem4','val_comp_elem4',
    'nom_comp_elem5','val_comp_elem5','nom_comp_elem6','val_comp_elem6',
    'lat', 'lon', 'localidade', 'nulo', 'especie_endereco',
    'identificacao_estabelecimento', 'indicador_endereco',
    'identificacao_domicilio_coletivo', 'num_quadra', 'num_face', 'cep'
  )

  # read each line as one column (a delimiter that never occurs), then cut fields;
  # latin-1 is 1 byte per character, so character positions = layout byte positions
  fields <- sprintf("NULLIF(trim(substr(line, %d, %d)), '') AS %s",
                    positions_start, positions_end - positions_start + 1L, column_names)
  query <- sprintf(
    "SELECT %s FROM read_csv(%s, columns = {'line': 'VARCHAR'}, header = false,
       delim = '%s', quote = '', escape = '', auto_detect = false, encoding = 'latin-1')",
    paste(fields, collapse = ", "), sql_quote(normalizePath(txt_path, winslash = "/")), "\x1f")

  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbExecute(con, "SET threads = 2")
  temp_dt <- data.table::setDT(DBI::dbGetQuery(con, query))

  # the 2010 layout has the 5-digit code within the state; use the 7-digit IBGE code
  temp_dt[, code_muni := paste0(code_state, code_muni)]
  # regex, not nchar: a missing code_state would give e.g. "NA12345" (7 chars)
  if (!all(grepl("^[0-9]{7}$", temp_dt$code_muni))) stop("2010 code_muni not 7 digits in ", basename(txt_path))

  # convert lat lon to numeric
  temp_dt[, lat := parzer::parse_lat(carry_60_minutes(lat)) ]
  # IBGE writes west as "O" (Oeste); parzer only accepts "W"
  temp_dt[, lon := parzer::parse_lon(sub("O\\s*$", "W", carry_60_minutes(lon))) ]
  # parzer returns NaN for blank/unparseable input; store missing as NA (null in parquet)
  temp_dt[is.nan(lat), lat := NA_real_]
  temp_dt[is.nan(lon), lon := NA_real_]

  return(temp_dt)
}

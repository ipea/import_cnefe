#' Clean and save the CNEFE files of one state
#'
#' Unzips each raw file of a UF (2010, 2022 arquivos, 2022 coordenadas), reads
#' it, standardizes column names and writes it to `data/parquet/cnefe/{year}/{file}/`.
#'
#' @param abbrev_uf Two-letter state abbreviation, e.g. `"AC"`.
#' @param zip_paths Character vector of raw zip paths (`data_raw/cnefe/{year}/{file}/{UF}/*.zip`).
#' @return Character vector with the paths of the written parquet files.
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

      # Read file (IBGE codes and CEP as character to preserve leading zeros)
      temp_dt <- data.table::fread(files, colClasses = list(character = c(
        'COD_UF', 'COD_MUNICIPIO', 'COD_DISTRITO', 'COD_SUBDISTRITO', 'COD_SETOR', 'CEP')))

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

  # save as .parquet (csv output dropped 2026-12-03)
  out_name <- sub("\\.zip$", "", basename(raw_zip_path))
  parquet_path <- paste0("./data/parquet/cnefe/", year, "/", file, "/", out_name, ".parquet")
  dir.create(dirname(parquet_path), recursive = TRUE, showWarnings = FALSE)
  arrow::write_parquet(temp_dt, parquet_path)

  rm(temp_dt); gc()
  return(parquet_path)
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
    "SELECT %s FROM read_csv('%s', columns = {'line': 'VARCHAR'}, header = false,
       delim = '%s', quote = '', escape = '', auto_detect = false, encoding = 'latin-1')",
    paste(fields, collapse = ", "), normalizePath(txt_path, winslash = "/"), "\x1f")

  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DBI::dbExecute(con, "SET threads = 2")
  temp_dt <- data.table::setDT(DBI::dbGetQuery(con, query))

  # convert lat lon to numeric
  temp_dt[, lat := parzer::parse_lat(carry_60_minutes(lat)) ]
  # IBGE writes west as "O" (Oeste); parzer only accepts "W"
  temp_dt[, lon := parzer::parse_lon(sub("O\\s*$", "W", carry_60_minutes(lon))) ]
  # parzer returns NaN for blank/unparseable input; store missing as NA (null in parquet)
  temp_dt[is.nan(lat), lat := NA_real_]
  temp_dt[is.nan(lon), lon := NA_real_]

  return(temp_dt)
}

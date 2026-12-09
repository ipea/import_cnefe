#' Download all raw CNEFE zip files in parallel
#'
#' @param all_links Character vector of zip URLs (2010 and 2022).
#' @return Character vector of local zip paths under `data_raw/cnefe/{year}/{file}/{UF}/`.
download_raw_cnefe <- function(all_links){

  # local destination of each link: data_raw/cnefe/{year}/{file}/{UF}/{zip}
  file <- ifelse(grepl("Arquivos_CNEFE", all_links), "arquivos", "coordenadas")
  year <- vapply(all_links, detect_year_from_string, character(1), USE.NAMES = FALSE)
  uf <- sub(".*_([A-Z]{2})\\.zip$|.*/([^/]+)/[^/]+\\.zip$", "\\1\\2", all_links)
  raw_zip_paths <- paste0("./data_raw/cnefe/", year, "/", file, "/", uf, "/", basename(all_links))
  for (d in unique(dirname(raw_zip_paths))) dir.create(d, recursive = TRUE, showWarnings = FALSE)

  # download to temp .part files: a failed download never overwrites a good raw zip
  tmp_paths <- paste0(raw_zip_paths, ".part")
  on.exit(unlink(tmp_paths), add = TRUE)
  reqs <- lapply(all_links, function(link) {
    httr2::request(link) |>
      httr2::req_options(ssl_verifypeer = 0) |>
      httr2::req_retry(max_tries = 3)
  })
  resps <- httr2::req_perform_parallel(reqs, paths = tmp_paths, on_error = "continue",
                                       max_active = 6, progress = TRUE)

  ok <- vapply(resps, inherits, logical(1), "httr2_response")
  moved <- file.rename(tmp_paths[ok], raw_zip_paths[ok])
  if (!all(moved)) stop("Could not move .part file(s) to: ", paste(raw_zip_paths[ok][!moved], collapse = ", "))
  if (any(!ok)) {
    stop("Failed to download ", sum(!ok), " file(s):\n", paste(all_links[!ok], collapse = "\n"))
  }

  return(raw_zip_paths)
}

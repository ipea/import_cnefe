# Load packages required to define the pipeline:
suppressPackageStartupMessages({
  library(targets)
  library(tarchetypes)
  library(rvest)
  library(arrow)
  library(data.table)
  library(RCurl)
  library(crew)
  library(dplyr)
})

ncores <- floor(.50 * parallelly::freeCores()[1])
options(TARGETS_SHOW_PROGRESS = TRUE, TARGETS_N_CORES = ncores)

control_max_paralelo <- crew::crew_controller_local(
  "max_paralelo",
  workers = getOption("TARGETS_N_CORES")
)


tar_option_set(
  format = "rds",
  memory = "transient",
  garbage_collection = TRUE,
  trust_timestamps = TRUE, 
  controller = crew::crew_controller_group(
    control_max_paralelo),
  resources = tar_resources(
    crew = tar_resources_crew(controller = "max_paralelo")
  ),
  storage = "worker",
  retrieval = "worker",
  workspace_on_error = TRUE
  # , error = "null"
)

# Run the R scripts in the R/ folder with your custom functions:
source("R/list_files_in_url.R")
source("R/download_raw_cnefe.R")
source("R/clean_save.R")
source("R/utils.R")
source("R/faces.R")


# Sequencia de tarefas
list(
  # Anos em que a base está disponível
  tar_target(
    year,
    c(2010, 2022)
  )

  # Gerar URLs dos arquivos
  , tar_target(
    name = get_files_links,
    command = list_zipfiles_in_url(year),
    pattern = map(year)  # Isso garante que cada ano seja tratado individualmente
  )


  # Baixar todos os arquivos (em paralelo) para pasta data_raw
  , tar_target(
    name = local_raw_data_paths,
    command = download_raw_cnefe(get_files_links),
    format = "file"
  )

  # lista de estados
  , tar_target(
    name = UFs_vec,
    command = enderecobr::codigos_estados$abrev_estado
  )

  # arquivos .zip de cada UF
  , tar_target(
    name = uf_zips,
    command = local_raw_data_paths[basename(dirname(local_raw_data_paths)) == UFs_vec],
    pattern = map(UFs_vec),  # um branch UF
    format = "file"
  )

  # limpar e salvar staging .parquet em data/staging/cnefe/{year}/{file}/
  , tar_target(
    name = cleaned_cnefe,
    command = clean_save(UFs_vec, uf_zips),
    pattern = map(UFs_vec, uf_zips),  # um branch UF
    format = "file"
  )

  # grupos ano x tipo de arquivo com arquivo nacional
  , tar_target(
    cnefe_group,
    c("2010/coordenadas", "2022/arquivos", "2022/coordenadas")
  )

  # staging por grupo (path + md5): um elemento por grupo, para que cnefe_out de
  # um grupo so rode de novo quando os staging files daquele grupo mudarem
  , tar_target(
    name = cnefe_staging_by_group,
    command = split_cnefe_by_group(cnefe_group, cleaned_cnefe),
    iteration = "list"
  )

  # juntar UFs: data/parquet/cnefe/{year}/{file}/cnefe_{file}_{year}.parquet,
  # ordenado por code_state, code_muni
  , tar_target(
    name = cnefe_out,
    command = save_cnefe_national(cnefe_group, cnefe_staging_by_group),
    pattern = map(cnefe_group, cnefe_staging_by_group),
    format = "file"
  )


  # --- Faces de logradouro (independente do CNEFE) ---

  , tar_target(
    faces_year,
    c(2010, 2022)
  )

  # URLs dos .zip: data.frame year, uf, url
  , tar_target(
    name = faces_links,
    command = list_faces_zip_urls(faces_year),
    pattern = map(faces_year)
  )

  # um grupo por ano x UF (54)
  , tar_group_by(faces_links_grp, faces_links, year, uf)

  # baixar para data_raw/faces_logradouro/{year}/{UF}/
  , tar_target(
    name = faces_raw,
    command = download_raw_faces(faces_links_grp),
    pattern = map(faces_links_grp),  # um branch ano x UF
    format = "file"
  )

  # ler .shp, limpar e salvar staging data/staging/faces/{year}/{UF}.parquet
  , tar_target(
    name = faces_uf,
    command = clean_save_faces(faces_raw),
    pattern = map(faces_raw),  # um branch ano x UF
    format = "file"
  )

  # staging por ano (path + md5): um elemento por ano, para que faces_out de um
  # ano so rode de novo quando os staging files daquele ano mudarem
  , tar_target(
    name = faces_uf_by_year,
    command = split_faces_by_year(faces_year, faces_uf),
    iteration = "list"
  )

  # juntar UFs: data/parquet/faces/{year}/faces_{year}.parquet
  , tar_target(
    name = faces_out,
    command = save_faces_year(faces_year, faces_uf_by_year),
    pattern = map(faces_year, faces_uf_by_year),
    format = "file"
  )

)

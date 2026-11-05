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

  # limpar e salvar em .csv e .parquet na pasta data
  , tar_target(
    name = cleaned_cnefe,
    command = clean_save(UFs_vec, uf_zips),
    pattern = map(UFs_vec, uf_zips),  # um branch UF
    format = "file"
  )

)

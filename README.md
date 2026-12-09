# import_cnefe

Rotina em R para baixar dados do CNEFE (2010 e 2022) e das faces de logradouro do IBGE (2010 e 2022) e importar para arquivos `.parquet` (CNEFE em `data/parquet/cnefe/`, faces em GeoParquet em `data/parquet/faces/`).

O projeto usa os pacotes `{renv}` e `{targets}` para facilitar reproducibilidade de que o projeto pode ser rodado em diferentes ambientes.


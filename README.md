# eplustar

<!-- badges: start -->
[![R-CMD-check](https://github.com/hongyuanjia/eplustar/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/hongyuanjia/eplustar/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

`eplustar` provides Targetopia-style [`targets`](https://docs.ropensci.org/targets/) factories and Research Compendium scaffolding for reproducible [EnergyPlus](https://energyplus.net/) building energy simulation workflows built on [`eplusr`](https://hongyuanjia.github.io/eplusr/).

## Core Design Principles

- **Zero-R6 target contract**: `eplusr` R6 objects (`Idf`, `Epw`, `EplusJob`, `EplusGroupJob`, `ParametricJob`) are created and released inside target bodies and never serialized across target boundaries. Targets exchange tracked file vectors (`format = "file"`) and value-semantic `data.table` objects.
- **Lightweight Parquet + `data.table` storage**: `tar_eplus_format_parquet()` writes standard Parquet files via `nanoparquet` and reads them directly back as `data.table` objects with deep-copy safety.
- **External dependency tracking**: `tar_eplus_idf()` tracks `.idf`/`.imf` models alongside existing external dependencies (`Schedule:File`, `Table:Lookup`, FMU, `PythonPlugin`, EPMacro `##include`) so editing any external input invalidates downstream targets automatically.
- **Strict EnergyPlus environment binding**: `tar_eplus_use()` delegates to `eplusr::sync_eplus()` to enforce `.eplus-version` whitelists and propagate `EPLUSR_*` settings to `callr` and `crew` workers.

## Installation

```r
# install.packages("pak")
pak::pak("hongyuanjia/eplustar")
```

## Example

```r
# _targets.R
library(targets)
library(eplustar)

tar_eplus_use()

list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw")
)
```

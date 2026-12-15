# Scaffold a Reproducible EnergyPlus Research Compendium

Initializes a standardized `eplustar` Research Compendium layout
containing `.eplus-version`, `_targets.R`, `.gitignore`, `README.md`,
`R/measures.R`, `data-raw/`, `data/figures/`, `data/tables/`, and
environment configuration (`uvr.toml` when `env_manager = "uvr"`, or
`renv` setup instructions when `env_manager = "renv"`).

## Usage

``` r
use_eplustar(
  path = ".",
  eplus = NULL,
  r_version = NULL,
  env_manager = c("uvr", "renv"),
  overwrite = FALSE
)
```

## Arguments

- path:

  Character scalar path to the target project directory. Created
  recursively if it does not yet exist. Defaults to `"."`.

- eplus:

  Optional character or
  [base::numeric_version](https://rdrr.io/r/base/numeric_version.html)
  vector of exact `major.minor.patch` EnergyPlus version(s) written to
  `.eplus-version` (one per line). When `NULL` (default), uses the
  newest installed EnergyPlus version from
  [`eplusr::avail_eplus()`](https://hongyuanjia.github.io/eplusr/reference/use_eplus.html),
  or aborts if no EnergyPlus installation is currently detected.

- r_version:

  Optional character scalar or
  [base::numeric_version](https://rdrr.io/r/base/numeric_version.html)
  giving the R version recorded in `uvr.toml` and `README.md`. Defaults
  to the active R session version.

- env_manager:

  Character scalar selecting the R environment manager template: `"uvr"`
  (default) or `"renv"`.

- overwrite:

  Logical scalar. When `FALSE` (default), existing files are preserved
  and reported in `$skipped`; when `TRUE`, scaffold files are
  overwritten.

## Value

Invisibly returns a list with elements `path`, `created`, `skipped`,
`eplus`, `r_version`, and `env_manager`.

## Details

The generated `.gitignore` intentionally ignores `.eplus/`,
`data/models/`, and `data/sim/` while omitting `_targets/` (managed by
`targets`'s own `_targets/.gitignore`) and `.Renviron` (which can safely
store non-sensitive project environment defaults such as `TZ=UTC` or
`EPLUSR_STRICT=true`).

## Examples

``` r
if (FALSE) { # \dontrun{
use_eplustar("my-bes-study", eplus = "25.1.0")
use_eplustar("my-renv-study", eplus = c("24.2.0", "25.1.0"), env_manager = "renv")
} # }
```

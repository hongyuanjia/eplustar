# Scaffold a Reproducible EnergyPlus Research Compendium

Initializes a standardized `eplustar` Research Compendium layout
containing `.eplus-version`, `_targets.R`, `.gitignore`, `README.md`,
`R/measures.R`, `data-raw/`, `data/figures/`, `data/tables/`, and
environment configuration (`rproj.toml` when `env_manager = "rig"`,
`uvr.toml` when `env_manager = "uvr"`, or `renv` setup instructions when
`env_manager = "renv"`).

## Usage

``` r
use_eplustar(
  path = ".",
  eplus = NULL,
  r_version = NULL,
  env_manager = c("rig", "uvr", "renv"),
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
  giving the R version recorded in `rproj.toml` / `uvr.toml` and
  `README.md`. Defaults to the active R session version.

- env_manager:

  Character scalar selecting the R environment manager template: `"rig"`
  (default), `"uvr"`, or `"renv"`.

- overwrite:

  Logical scalar. When `FALSE` (default), existing files are preserved
  and reported in `$skipped`; when `TRUE`, scaffold files are
  overwritten.

## Value

Invisibly returns a list with elements `path`, `created`, `skipped`,
`eplus`, `r_version`, and `env_manager`.

## Details

The generated `.gitignore` intentionally ignores `.eplus/`,
`data/models/`, and `data/sim/` (plus the standard `# rig rvenv` block
ignoring `/.rvenv/` and `/.Renviron.rig` when `env_manager = "rig"`)
while omitting `_targets/` (managed by `targets`'s own
`_targets/.gitignore`) and `.Renviron` (which is committed under
`rig proj` and can safely store non-sensitive project environment
defaults such as `TZ=UTC` or `EPLUSR_STRICT=true`).

For `env_manager = "rig"`, authors initialize and commit the environment
with `rig proj lock && rig proj sync` (which also creates `.Renviron`
and `.rvenvlib/`), and collaborators reproduce the locked environment
with `rig proj sync --locked`, followed by
`rig run Rscript -e "eplusr::sync_eplus()"` and
`rig run Rscript -e "targets::tar_make()"`. Switching `env_manager` in a
directory that already holds another manager's files aborts to prevent
mixed manifests or exposing `.Renviron.rig`.

## Examples

``` r
if (FALSE) { # \dontrun{
use_eplustar("my-bes-study", eplus = "25.1.0")
use_eplustar("my-uvr-study", eplus = "25.1.0", env_manager = "uvr")
use_eplustar("my-renv-study", eplus = c("24.2.0", "25.1.0"), env_manager = "renv")
} # }
```

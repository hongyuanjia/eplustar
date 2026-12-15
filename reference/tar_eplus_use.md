# Bind EnergyPlus Versions and Defaults for a `targets` Pipeline

Intended to be called near the top of `_targets.R` to synchronize and
enforce the project's EnergyPlus version whitelist via
[`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html).
Resolved directories and strict-mode settings are exported through
`EPLUSR_*` environment variables so `callr` and `crew` workers inherit
the exact same EnergyPlus binaries.

## Usage

``` r
tar_eplus_use(
  ver = NULL,
  path = ".",
  strict = TRUE,
  install = FALSE,
  format_df = NULL
)
```

## Arguments

- ver:

  Optional character, numeric, or
  [numeric_version](https://rdrr.io/r/base/numeric_version.html) vector
  of exact EnergyPlus version(s) to enforce. When `NULL` (default),
  versions are read from `.eplus-version` under `path`.

- path:

  Character scalar path to the project directory or `.eplus-version`
  file, or `NULL`. Passed to
  [`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html).

- strict:

  Logical scalar. When `TRUE` (default), enables strict mode in `eplusr`
  so simulations cannot fall back to undeclared system EnergyPlus
  installations.

- install:

  Logical scalar. When `FALSE` (default), missing EnergyPlus versions
  raise an error instead of triggering downloads during pipeline
  execution.

- format_df:

  Optional character scalar setting
  `options(eplustar.format_df = format_df)` for downstream tabular
  extraction targets (for example, `"rds"`, `"qs"`, or
  [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md)).
  When `NULL` (default), the existing option is left unchanged.

## Value

Invisibly returns the metadata table produced by
[`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html).

## Details

By default, `install = FALSE` so pipeline execution verifies the
environment without downloading binaries implicitly; run
[`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html)
interactively or in setup scripts to populate the local EnergyPlus
cache.

## Examples

``` r
if (FALSE) { # \dontrun{
# Near the top of _targets.R:
tar_eplus_use()
tar_eplus_use(format_df = tar_eplus_format_parquet(compression = "zstd"))
} # }
```

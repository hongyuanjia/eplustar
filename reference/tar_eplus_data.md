# Extract Time-Series Report Data from an EnergyPlus Simulation Target

Targetopia factory that loads a simulation target's `job.json` manifest
via `eplusr::read_job(job[1L], validate = TRUE, verify = "error")`
(transparently supporting
[`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md),
[`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md),
and
[`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)),
extracts time-series results via `$report_data()`, and stores the
returned
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
using the configured tabular format
([`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md)
by default).

## Usage

``` r
tar_eplus_data(
  name,
  job,
  key_value = NULL,
  variable = NULL,
  ...,
  args = list(),
  format = eplustar__default_format_df(),
  pattern = NULL,
  tidy_eval = targets::tar_option_get("tidy_eval"),
  tar_args = list()
)
```

## Arguments

- name:

  Symbol or character scalar giving the target name.

- job:

  Expression evaluating to an upstream simulation target's tracked file
  vector (whose first element is `job.json`).

- key_value:

  Optional expression forwarded to `$report_data(key_value = ...)`.

- variable:

  Optional expression forwarded to `$report_data(name = ...)`
  (EnergyPlus variable/meter name filter).

- ...:

  Additional query arguments forwarded to `$report_data(...)` (for
  example `environment_name`, `day_type`, `all = TRUE`, `which`).
  Evaluated with `targets` tidy evaluation so upstream target symbols
  are tracked.

- args:

  Optional expression evaluating to a named list of additional arguments
  forwarded to `$report_data(...)`. Defaults to
  [`list()`](https://rdrr.io/r/base/list.html).

- format:

  Character scalar storage format passed to
  [`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html).
  Defaults to `options("eplustar.format_df")` or
  [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md).

- pattern:

  Optional dynamic branching pattern expression (e.g., `map(sim_job)`),
  evaluated with `targets` tidy evaluation.

- tidy_eval:

  Logical scalar indicating whether to apply tidy evaluation to query
  arguments and `pattern`. Defaults to
  `targets::tar_option_get("tidy_eval")`.

- tar_args:

  Optional list of additional arguments passed to
  [`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html)
  (such as `deployment`, `memory`, or `error`).

## Value

A `tar_target` object whose value is a
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html).

## Details

Because Targetopia reserves `name` for the target name, pass the
EnergyPlus output variable filter via `variable` (mapped to
`report_data(name = ...)`) or inside `args = list(name = ...)`.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_data(
        zone_temp,
        sim_base,
        variable = "Zone Mean Air Temperature",
        environment_name = "RUN PERIOD 1",
        all = TRUE
    )
)
} # }
```

# Extract Tabular Summary Reports from an EnergyPlus Simulation Target

Targetopia factory that loads and verifies a simulation target's
`job.json` manifest via
`eplusr::read_job(job[1L], validate = TRUE, verify = "error")`, extracts
EnergyPlus tabular reports via `$tabular_data()`, and stores the result
using the configured tabular format
([`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md)
by default).

## Usage

``` r
tar_eplus_tabular(
  name,
  job,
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

- ...:

  Query arguments forwarded to `$tabular_data(...)` (such as
  `report_name`, `report_for`, `table_name`, `column_name`, `row_name`,
  `wide`, `string_value`, `which`).

- args:

  Optional expression evaluating to a named list of additional arguments
  forwarded to `$tabular_data(...)`. Defaults to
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
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
(when `wide = FALSE`) or a named list of `data.table`s (when
`wide = TRUE`).

## Details

Note that `$tabular_data(wide = FALSE)` (the default) returns a single
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
compatible with Parquet storage, whereas `wide = TRUE` returns a named
list of `data.table`s and should be paired with a list-capable format
such as `format = "rds"` or `format = "qs"`.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_tabular(
        end_uses,
        sim_base,
        report_name = "AnnualBuildingUtilityPerformanceSummary",
        table_name = "End Uses"
    )
)
} # }
```

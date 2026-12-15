# Extract Standardized `.err` Diagnostics from an EnergyPlus Simulation Target

Targetopia factory that loads and verifies a simulation target's
`job.json` manifest via
`eplusr::read_job(job[1L], validate = TRUE, verify = "error")`, reads
`.err` diagnostics via `$errors(info = info, ...)`, and normalizes
single, grouped, and parametric outputs into a single standardized
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
with columns `case`, `index`, `envir_index`, `envir`, `level_index`,
`level`, and `message`.

## Usage

``` r
tar_eplus_errors(
  name,
  job,
  info = FALSE,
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

- info:

  Expression evaluating to a logical scalar passed to
  `$errors(info = ...)`. When `FALSE` (default), excludes `"Info"`
  messages and returns warnings/severe/fatal entries only.

- ...:

  Additional arguments forwarded to `$errors(...)` (for example `which`
  on grouped or parametric jobs).

- args:

  Optional expression evaluating to a named list of additional arguments
  forwarded to `$errors(...)`. Defaults to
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

A `tar_target` object whose value is a standardized
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
of diagnostic messages.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_errors(sim_err, sim_base),
    tar_eplus_errors(sim_err_all, sim_base, info = TRUE)
)
} # }
```

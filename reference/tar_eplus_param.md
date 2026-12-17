# Run a Parametric EnergyPlus Sweep Target

Targetopia factory mirroring
[`eplusr::param_job()`](https://hongyuanjia.github.io/eplusr/reference/ParametricJob.html).
Applies either a measure function (`measure` + `args` via
`ParametricJob$apply_measure()`) or a parameter setup function (`param`
calling `ParametricJob$param()`) across one or more weather files,
executes the sweep inside an isolated directory (`dir/<branch_name>/`),
saves a portable `job.json` manifest (with `snapshot = TRUE` by default
because case models are generated dynamically), and returns
`c(manifest_path, output_files...)` under `format = "file"`.

## Usage

``` r
tar_eplus_param(
  name,
  idf,
  epw = NULL,
  measure = NULL,
  args = list(),
  param = NULL,
  case_names = NULL,
  weather_names = NULL,
  dir = "data/sim",
  output = "minimal",
  backend = "cli",
  hash = TRUE,
  snapshot = TRUE,
  strict_severe = FALSE,
  copy_external = TRUE,
  pattern = NULL,
  tidy_eval = targets::tar_option_get("tidy_eval"),
  ...
)
```

## Arguments

- name:

  Symbol or character scalar giving the target name.

- idf:

  Expression evaluating to an upstream tracked model file vector (from
  [`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md),
  [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md),
  [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md),
  or a literal `.idf`/`.imf` path).

- epw:

  Expression evaluating to `NULL` (design-day-only), a single `.epw`
  file, or a vector/list of `.epw` files for multi-weather Cartesian
  sweeps. Defaults to `NULL`.

- measure:

  Optional expression evaluating to a measure function
  `function(idf, ...)` forwarded to `ParametricJob$apply_measure()`.
  Preserved in the command AST so `targets` tracks edits to measure
  definitions. Mutually exclusive with `param`.

- args:

  Expression evaluating to a list of additional arguments forwarded to
  `ParametricJob$apply_measure()`. Defaults to
  [`list()`](https://rdrr.io/r/base/list.html).

- param:

  Optional expression evaluating to a function `function(pj)` that
  configures parameters on the `ParametricJob` via `pj$param(...)`.
  Mutually exclusive with `measure`.

- case_names:

  Optional expression evaluating to model case names (passed as `.names`
  to `$apply_measure()` or to `pj$models(names = ...)`).

- weather_names:

  Optional expression evaluating to weather case names passed to
  `pj$weathers(names = ...)`.

- dir:

  Expression evaluating to the base output directory where isolated
  `dir/<branch_name>/` simulation folders are written. Defaults to
  `"data/sim"`.

- output:

  Expression evaluating to the `eplusr` simulation output profile
  (`"minimal"`, `"bare"`, `"default"`, or a custom character vector of
  output types including `"err"`). Defaults to `"minimal"`.

- backend:

  Expression forwarded to `EplusJob$run(backend = ...)` (such as
  `"cli"`, `"api"`, a callback `function(api, state)`, or an inline /
  target
  [`eplusr::eplus_plugin()`](https://hongyuanjia.github.io/eplusr/reference/eplus_plugin.html)
  call). Preserved in the command AST so `targets` tracks R controller
  edits. Defaults to `"cli"`.

- hash:

  Logical scalar passed to
  [`eplusr::save_job()`](https://hongyuanjia.github.io/eplusr/reference/save_job.html).
  Defaults to `TRUE`.

- snapshot:

  Logical scalar passed to
  [`eplusr::save_job()`](https://hongyuanjia.github.io/eplusr/reference/save_job.html).
  Defaults to `TRUE` so dynamically generated parametric models are
  snapshotted alongside `job.json` and tracked by `targets`.

- strict_severe:

  Logical scalar. When `TRUE`, escalates EnergyPlus Severe errors into
  target failures while keeping `.err` files on disk. Defaults to
  `FALSE`.

- copy_external:

  Logical scalar passed to `EplusJob$run()`. Defaults to `TRUE` so
  external dependencies referenced by the `.idf` are available in the
  isolated simulation directory.

- pattern:

  Optional dynamic branching pattern expression (e.g., `map(...)`),
  evaluated with `targets` tidy evaluation.

- tidy_eval:

  Logical scalar indicating whether to apply tidy evaluation to target
  arguments and `pattern`. Defaults to
  `targets::tar_option_get("tidy_eval")`.

- ...:

  Additional arguments passed to
  [`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html)
  (except reserved arguments `name`, `command`, `pattern`, and `format`,
  which is fixed to `"file"`).

## Value

A `tar_target` object whose value is a character vector of tracked paths
(`format = "file"`) with `job.json` at index `1L` followed by sorted
simulation output and snapshot files.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
    tar_eplus_param(
        sim_sweep,
        seed_idf,
        weather_epw,
        measure = set_lpd,
        args = list(lpd = c(6, 9, 12)),
        output = "bare"
    )
)
} # }
```

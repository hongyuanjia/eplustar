# Run a Grouped Batch of EnergyPlus Simulations

Targetopia factory mirroring
[`eplusr::group_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusGroupJob.html).
Executes multiple independent or cross-version `.idf`/`.imf` models in
one isolated directory (`dir/<branch_name>/`), verifies every model's
EnergyPlus version against active `EPLUSR_EPLUS_VERSIONS` /
`EPLUSR_STRICT` rules, enforces failure and optional `strict_severe`
gates, saves a portable `job.json` manifest, and returns
`c(manifest_path, output_files...)` under `format = "file"`.

## Usage

``` r
tar_eplus_group(
  name,
  idfs,
  epws = NULL,
  dir = "data/sim",
  output = "minimal",
  backend = "cli",
  hash = TRUE,
  snapshot = FALSE,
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

- idfs:

  Expression evaluating to a character vector (or list of vectors) of
  upstream tracked model file vectors. External dependency files are
  automatically stripped so only primary `.idf`/`.imf` files are passed
  to
  [`eplusr::group_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusGroupJob.html).

- epws:

  Expression evaluating to `NULL` (design-day-only), a single `.epw`
  file (broadcast across all models), a character vector of `.epw`
  paths, or a list mixing `.epw` paths and `NULL`. Defaults to `NULL`.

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
  Defaults to `FALSE` because upstream models are already tracked by
  `targets`.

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
simulation output files.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_idf(proto_idfs, c("data-raw/a.idf", "data-raw/b.idf")),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
    tar_eplus_group(sim_group, proto_idfs, weather_epw)
)
} # }
```

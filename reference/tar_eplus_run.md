# Run a Single EnergyPlus Simulation Target

Targetopia factory mirroring
[`eplusr::eplus_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusJob.html).
Executes a single EnergyPlus simulation inside an isolated directory
(`dir/<branch_name>/`), verifies the model's scalar EnergyPlus version
against active `EPLUSR_EPLUS_VERSIONS` / `EPLUSR_STRICT` rules, checks
for non-zero exit status or Fatal (and optionally Severe) errors while
preserving `.err` files on disk, saves a portable `job.json` manifest
via
[`eplusr::save_job()`](https://hongyuanjia.github.io/eplusr/reference/save_job.html),
and returns `c(manifest_path, output_files...)` under `format = "file"`.

## Usage

``` r
tar_eplus_run(
  name,
  idf,
  epw = NULL,
  dir = "data/sim",
  output = "minimal",
  eplus = NULL,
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

- idf:

  Expression evaluating to an upstream tracked model file vector (from
  [`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md),
  [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md),
  [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md),
  or a literal `.idf`/`.imf` path).

- epw:

  Expression evaluating to `NULL` (design-day-only simulation) or a
  tracked `.epw` weather file path. Defaults to `NULL`.

- dir:

  Expression evaluating to the base output directory where isolated
  `dir/<branch_name>/` simulation folders are written. Defaults to
  `"data/sim"`.

- output:

  Expression evaluating to the `eplusr` simulation output profile
  (`"minimal"`, `"bare"`, `"default"`, or a custom character vector of
  output types including `"err"`). Defaults to `"minimal"`.

- eplus:

  Optional expression evaluating to a single EnergyPlus version
  (character, numeric, or
  [base::numeric_version](https://rdrr.io/r/base/numeric_version.html))
  to pin and verify against the model and active allowlist without
  mutating global session state. Defaults to `NULL` (uses the model's
  own scalar version).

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

## Details

Because every output file and `job.json` (fixed at index `1L`) are
tracked by `targets`, deleting or modifying any `.sql`, `.err`, or
`job.json` file on disk automatically triggers self-healing on the next
[`targets::tar_make()`](https://docs.ropensci.org/targets/reference/tar_make.html),
while the saved `job.json` remains independently verifiable outside
`_targets/` via `eplusr::read_job(job[1L], verify = "error")`.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
    tar_eplus_run(sim_base, seed_idf, weather_epw)
)
} # }
```

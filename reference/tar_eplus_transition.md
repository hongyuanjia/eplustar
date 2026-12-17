# Upgrade an EnergyPlus Model to a Target Version

Targetopia factory that reads an upstream tracked `.idf`/`.imf` model,
upgrades it to `ver` using pure-R
[`eplusr::transition()`](https://hongyuanjia.github.io/eplusr/reference/transition.html),
enforces the chosen `eplusr` validation gate before writing to disk,
saves the upgraded model deterministically into an isolated
target/branch directory under `dir`, and returns the resulting tracked
file vector (`format = "file"`).

## Usage

``` r
tar_eplus_transition(
  name,
  idf,
  ver,
  dir = "data/models",
  validate = c("final", "draft", "none"),
  save_format = c("sorted", "asis", "new_top", "new_bot"),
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
  `tar_eplus_transition()`, or a literal `.idf`/`.imf` path). External
  dependency paths are automatically separated from the primary model
  file.

- ver:

  Expression evaluating to the target EnergyPlus version (character
  scalar such as `"25.1"` or `"25.1.0"`, numeric scalar, or
  [base::numeric_version](https://rdrr.io/r/base/numeric_version.html)).
  Passed to
  [`eplusr::transition()`](https://hongyuanjia.github.io/eplusr/reference/transition.html).

- dir:

  Expression evaluating to the base output directory where isolated
  target/branch model subdirectories are written. Defaults to
  `"data/models"`.

- validate:

  Character scalar specifying the `eplusr` validation gate enforced
  before writing output: `"final"` (default), `"draft"`, or `"none"`.

- save_format:

  Character scalar passed to `Idf$save(format = ...)` for deterministic
  serialization. One of `"sorted"` (default), `"asis"`, `"new_top"`, or
  `"new_bot"`.

- copy_external:

  Logical scalar passed to `Idf$save(copy_external = ...)`. When `TRUE`
  (default), existing external dependencies are copied alongside the
  generated `.idf` in its isolated directory and included in the
  returned tracked file vector.

- pattern:

  Optional dynamic branching pattern expression (e.g., `map(...)`),
  evaluated with `targets` tidy evaluation.

- tidy_eval:

  Logical scalar indicating whether to apply tidy evaluation to `idf`,
  `ver`, `dir`, and `pattern`. Defaults to
  `targets::tar_option_get("tidy_eval")`.

- ...:

  Additional arguments passed to
  [`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html)
  (except reserved arguments `name`, `command`, `pattern`, and `format`,
  which is fixed to `"file"`).

## Value

A `tar_target` object (from
[`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html))
whose value is a character vector of tracked output file paths with
`format = "file"` (primary `.idf` path first, followed by sorted
existing external dependencies).

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_idf(legacy_idf, "data-raw/office_v24_1.idf"),
    tar_eplus_transition(upgraded_idf, legacy_idf, ver = "24.2")
)
} # }
```

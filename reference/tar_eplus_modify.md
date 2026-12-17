# Transform an EnergyPlus Model with a Pure R Measure Function

Targetopia factory that reads an upstream tracked `.idf`/`.imf` model,
applies a pure R measure function `fun(idf, ...)` compatible with
`eplusr` measure conventions, enforces the chosen `eplusr` validation
gate before writing to disk, saves the model deterministically into an
isolated target/branch directory under `dir`, and returns the resulting
tracked file vector (`format = "file"`).

## Usage

``` r
tar_eplus_modify(
  name,
  idf,
  fun,
  args = list(),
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
  `tar_eplus_modify()`,
  [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md),
  or a literal `.idf`/`.imf` path). External dependency paths are
  automatically separated from the primary model file.

- fun:

  Expression evaluating to a measure function `function(idf, ...)` that
  takes an
  [`eplusr::Idf`](https://hongyuanjia.github.io/eplusr/reference/Idf.html)
  object as its first argument and returns the modified `Idf` object (or
  `NULL` after mutating `idf` in place).

- args:

  Expression evaluating to a list of additional arguments forwarded to
  `fun` via [`base::do.call()`](https://rdrr.io/r/base/do.call.html).
  Defaults to [`list()`](https://rdrr.io/r/base/list.html). May
  reference upstream targets for dynamic branching.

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
  `fun`, `args`, `dir`, and `pattern`. Defaults to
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

## Details

No
[`eplusr::Idf`](https://hongyuanjia.github.io/eplusr/reference/Idf.html)
R6 object ever crosses a target boundary. The `fun` expression is
preserved directly in the target command AST so `targets` static code
analysis detects edits to measure functions defined in `R/` (for example
via
[`targets::tar_source()`](https://docs.ropensci.org/targets/reference/tar_source.html)).
Multiple `tar_eplus_modify()` targets can be chained without running any
EnergyPlus simulation, and dynamic branching via `pattern = map(...)`
writes each branch to its own isolated subdirectory
(`dir/<branch_name>/<branch_name>.idf`) so parallel workers never
collide.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_modify(
        env_idf,
        seed_idf,
        upgrade_envelope,
        args = list(r_value = 4.0)
    )
)
} # }
```

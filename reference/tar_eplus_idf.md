# Track EnergyPlus Model Files and External Dependencies

Targetopia factory that creates a `targets` target with
`format = "file"` to track one or more EnergyPlus `.idf` or `.imf` files
together with their existing external dependencies (such as
`Schedule:File` CSVs, `Table:Lookup`, FMUs, `PythonPlugin` scripts, and
EPMacro `##include` files).

## Usage

``` r
tar_eplus_idf(
  name,
  path,
  external = TRUE,
  pattern = NULL,
  tidy_eval = targets::tar_option_get("tidy_eval"),
  ...
)
```

## Arguments

- name:

  Symbol or character scalar giving the target name.

- path:

  Expression evaluating to a character vector of one or more `.idf` or
  `.imf` file paths (literal path(s),
  [`list.files()`](https://rdrr.io/r/base/list.files.html), or an
  upstream target symbol).

- external:

  Logical scalar. When `TRUE` (default), appends all existing external
  dependency files referenced by each model to the tracked file vector
  in deterministic order, with primary `.idf`/`.imf` paths first.

- pattern:

  Optional dynamic branching pattern expression (e.g., `map(...)`),
  evaluated with `targets` tidy evaluation.

- tidy_eval:

  Logical scalar indicating whether to apply tidy evaluation to `path`
  and `pattern`. Defaults to `targets::tar_option_get("tidy_eval")`.

- ...:

  Additional arguments passed to
  [`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html)
  (except reserved arguments `name`, `command`, `pattern`, and `format`,
  which is fixed to `"file"`).

## Value

A `tar_target` object (from
[`targets::tar_target_raw()`](https://docs.ropensci.org/targets/reference/tar_target.html))
whose value is a character vector of tracked file paths with
`format = "file"`.

## Details

No
[`eplusr::Idf`](https://hongyuanjia.github.io/eplusr/reference/Idf.html)
R6 object is ever returned or serialized across target boundaries. When
`external = TRUE`, each model is inspected inside the target execution
body via `idf$external_deps()` and released immediately; editing any
tracked external dependency invalidates the target and triggers
downstream rebuilds.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_idf(seed_idf_only, "data-raw/office.idf", external = FALSE)
)
} # }
```

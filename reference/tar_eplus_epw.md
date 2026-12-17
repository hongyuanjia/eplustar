# Track EnergyPlus Weather (`.epw`) Files

Targetopia factory that creates a `targets` target with
`format = "file"` to validate and track one or more EnergyPlus `.epw`
weather files without serializing
[`eplusr::Epw`](https://hongyuanjia.github.io/eplusr/reference/Epw.html)
R6 objects across target boundaries.

## Usage

``` r
tar_eplus_epw(
  name,
  path,
  pattern = NULL,
  tidy_eval = targets::tar_option_get("tidy_eval"),
  ...
)
```

## Arguments

- name:

  Symbol or character scalar giving the target name.

- path:

  Expression evaluating to a character vector of one or more `.epw` file
  paths (literal path(s),
  [`list.files()`](https://rdrr.io/r/base/list.files.html), or an
  upstream target symbol).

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
whose value is a character vector of validated `.epw` file paths with
`format = "file"`.

## Examples

``` r
if (FALSE) { # \dontrun{
# Inside _targets.R:
list(
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw")
)
} # }
```

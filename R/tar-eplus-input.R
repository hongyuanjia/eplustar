#' Track EnergyPlus Model Files and External Dependencies
#'
#' Targetopia factory that creates a `targets` target with `format = "file"` to
#' track one or more EnergyPlus `.idf` or `.imf` files together with their
#' existing external dependencies (such as `Schedule:File` CSVs, `Table:Lookup`,
#' FMUs, `PythonPlugin` scripts, and EPMacro `##include` files).
#'
#' No `eplusr::Idf` R6 object is ever returned or serialized across target
#' boundaries. When `external = TRUE`, each model is inspected inside the target
#' execution body via `idf$external_deps()` and released immediately; editing
#' any tracked external dependency invalidates the target and triggers
#' downstream rebuilds.
#'
#' @param name Symbol or character scalar giving the target name.
#' @param path Expression evaluating to a character vector of one or more
#'   `.idf` or `.imf` file paths (literal path(s), `list.files()`, or an
#'   upstream target symbol).
#' @param external Logical scalar. When `TRUE` (default), appends all existing
#'   external dependency files referenced by each model to the tracked file
#'   vector in deterministic order, with primary `.idf`/`.imf` paths first.
#' @param pattern Optional dynamic branching pattern expression (e.g.,
#'   `map(...)`), evaluated with `targets` tidy evaluation.
#' @param tidy_eval Logical scalar indicating whether to apply tidy evaluation
#'   to `path` and `pattern`. Defaults to `targets::tar_option_get("tidy_eval")`.
#' @param ... Additional arguments passed to [targets::tar_target_raw()] (except
#'   reserved arguments `name`, `command`, `pattern`, and `format`, which is
#'   fixed to `"file"`).
#'
#' @return A `tar_target` object (from [targets::tar_target_raw()]) whose value
#'   is a character vector of tracked file paths with `format = "file"`.
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_idf(seed_idf, "data-raw/office.idf"),
#'     tar_eplus_idf(seed_idf_only, "data-raw/office.idf", external = FALSE)
#' )
#' }
#'
#' @export
tar_eplus_idf <- function(
    name,
    path,
    external = TRUE,
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    ...
) {
    if (missing(path)) {
        eplustar__abort(
            "{.arg path} is required.",
            class = "eplustar_invalid_arg"
        )
    }
    checkmate::assert_flag(external)

    tar_eplus_target__build(
        name_sub = substitute(name),
        runner_name = "tar_eplus_files__collect_idf",
        exprs = list(path = substitute(path)),
        literals = list(external = external),
        pattern_sub = substitute(pattern),
        fixed_format = "file",
        tidy_eval = tidy_eval,
        extra_args = tar_eplus_target__capture_dots(...)
    )
}

#' Track EnergyPlus Weather (`.epw`) Files
#'
#' Targetopia factory that creates a `targets` target with `format = "file"` to
#' validate and track one or more EnergyPlus `.epw` weather files without
#' serializing `eplusr::Epw` R6 objects across target boundaries.
#'
#' @param name Symbol or character scalar giving the target name.
#' @param path Expression evaluating to a character vector of one or more
#'   `.epw` file paths (literal path(s), `list.files()`, or an upstream target
#'   symbol).
#' @param pattern Optional dynamic branching pattern expression (e.g.,
#'   `map(...)`), evaluated with `targets` tidy evaluation.
#' @param tidy_eval Logical scalar indicating whether to apply tidy evaluation
#'   to `path` and `pattern`. Defaults to `targets::tar_option_get("tidy_eval")`.
#' @param ... Additional arguments passed to [targets::tar_target_raw()] (except
#'   reserved arguments `name`, `command`, `pattern`, and `format`, which is
#'   fixed to `"file"`).
#'
#' @return A `tar_target` object (from [targets::tar_target_raw()]) whose value
#'   is a character vector of validated `.epw` file paths with `format = "file"`.
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_epw(weather_epw, "data-raw/beijing.epw")
#' )
#' }
#'
#' @export
tar_eplus_epw <- function(
    name,
    path,
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    ...
) {
    if (missing(path)) {
        eplustar__abort(
            "{.arg path} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_target__build(
        name_sub = substitute(name),
        runner_name = "tar_eplus_files__validate_epw",
        exprs = list(path = substitute(path)),
        pattern_sub = substitute(pattern),
        fixed_format = "file",
        tidy_eval = tidy_eval,
        extra_args = tar_eplus_target__capture_dots(...)
    )
}

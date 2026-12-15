# Validate and normalize tidy-evaluated pattern argument for target factories
tar_eplus_input__eval_pattern <- function(pattern_sub, envir, tidy_eval) {
    if (is.null(pattern_sub)) {
        return(NULL)
    }

    as.expression(targets::tar_tidy_eval(
        pattern_sub,
        envir = envir,
        tidy_eval = tidy_eval
    ))
}

# Reject format overrides in file-tracked input target factories
tar_eplus_input__assert_no_format_override <- function(
    dots,
    call = rlang::caller_env()
) {
    if ("format" %in% names(dots)) {
        eplustar__abort(
            "{.arg format} is fixed to {.val file} and cannot be overridden.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }
}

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
#'   `format`, which is fixed to `"file"`).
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
    name <- targets::tar_deparse_language(substitute(name))
    targets::tar_assert_chr(name, "name must be a character string.")
    targets::tar_assert_scalar(name, "name must have length 1.")
    targets::tar_assert_nzchar(name, "name must be non-empty.")

    checkmate::assert_flag(external)
    checkmate::assert_flag(tidy_eval)
    tar_eplus_input__assert_no_format_override(list(...))

    envir <- targets::tar_option_get("envir")
    path_expr <- targets::tar_tidy_eval(
        substitute(path),
        envir = envir,
        tidy_eval = tidy_eval
    )
    pattern_expr <- tar_eplus_input__eval_pattern(
        substitute(pattern),
        envir = envir,
        tidy_eval = tidy_eval
    )

    # Invoke internal collector via namespace lookup so targets still tracks
    # upstream symbols in path_expr while keeping helpers unexported
    command <- as.expression(rlang::call2(
        rlang::expr(asNamespace("eplustar")$eplustar__collect_idf_files),
        path = path_expr,
        external = external
    ))

    targets::tar_target_raw(
        name = name,
        command = command,
        pattern = pattern_expr,
        format = "file",
        ...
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
#'   `format`, which is fixed to `"file"`).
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
    name <- targets::tar_deparse_language(substitute(name))
    targets::tar_assert_chr(name, "name must be a character string.")
    targets::tar_assert_scalar(name, "name must have length 1.")
    targets::tar_assert_nzchar(name, "name must be non-empty.")

    checkmate::assert_flag(tidy_eval)
    tar_eplus_input__assert_no_format_override(list(...))

    envir <- targets::tar_option_get("envir")
    path_expr <- targets::tar_tidy_eval(
        substitute(path),
        envir = envir,
        tidy_eval = tidy_eval
    )
    pattern_expr <- tar_eplus_input__eval_pattern(
        substitute(pattern),
        envir = envir,
        tidy_eval = tidy_eval
    )

    command <- as.expression(rlang::call2(
        rlang::expr(asNamespace("eplustar")$eplustar__validate_epw_files),
        path = path_expr
    ))

    targets::tar_target_raw(
        name = name,
        command = command,
        pattern = pattern_expr,
        format = "file",
        ...
    )
}

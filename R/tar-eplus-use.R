# Delegate environment synchronization to eplusr::sync_eplus() with version guard
tar_eplus_use__sync_eplus <- function(path, ver, install, strict) {
    eplusr_ns <- asNamespace("eplusr")
    if (!exists("sync_eplus", envir = eplusr_ns, inherits = FALSE)) {
        eplustar__abort(
            c(
                "{.fn eplusr::sync_eplus} is required by {.fn tar_eplus_use} but is not available in the installed version of {.pkg eplusr}.",
                "i" = "Upgrade {.pkg eplusr} to version >= 0.19.0 to use {.fn tar_eplus_use}."
            ),
            class = "eplustar_eplusr_version"
        )
    }

    sync_fn <- get("sync_eplus", envir = eplusr_ns, inherits = FALSE)
    sync_fn(path = path, ver = ver, install = install, strict = strict)
}

#' Bind EnergyPlus Versions and Defaults for a `targets` Pipeline
#'
#' Intended to be called near the top of `_targets.R` to synchronize and enforce
#' the project's EnergyPlus version whitelist via `eplusr::sync_eplus()`.
#' Resolved directories and strict-mode settings are exported through
#' `EPLUSR_*` environment variables so `callr` and `crew` workers inherit the
#' exact same EnergyPlus binaries.
#'
#' By default, `install = FALSE` so pipeline execution verifies the environment
#' without downloading binaries implicitly; run `eplusr::sync_eplus()`
#' interactively or in setup scripts to populate the local EnergyPlus cache.
#'
#' @param ver Optional character, numeric, or [numeric_version] vector of exact
#'   EnergyPlus version(s) to enforce. When `NULL` (default), versions are read
#'   from `.eplus-version` under `path`.
#' @param path Character scalar path to the project directory or `.eplus-version`
#'   file, or `NULL`. Passed to `eplusr::sync_eplus()`.
#' @param strict Logical scalar. When `TRUE` (default), enables strict mode in
#'   `eplusr` so simulations cannot fall back to undeclared system EnergyPlus
#'   installations.
#' @param install Logical scalar. When `FALSE` (default), missing EnergyPlus
#'   versions raise an error instead of triggering downloads during pipeline
#'   execution.
#' @param format_df Optional character scalar setting
#'   `options(eplustar.format_df = format_df)` for downstream tabular extraction
#'   targets (for example, `"rds"`, `"qs"`, or [tar_eplus_format_parquet()]).
#'   When `NULL` (default), the existing option is left unchanged.
#'
#' @return Invisibly returns the metadata table produced by
#'   `eplusr::sync_eplus()`.
#'
#' @examples
#' \dontrun{
#' # Near the top of _targets.R:
#' tar_eplus_use()
#' tar_eplus_use(format_df = tar_eplus_format_parquet(compression = "zstd"))
#' }
#'
#' @export
tar_eplus_use <- function(
    ver = NULL,
    path = ".",
    strict = TRUE,
    install = FALSE,
    format_df = NULL
) {
    if (!is.null(path)) {
        checkmate::assert_string(path, na.ok = FALSE, min.chars = 1L)
    }
    checkmate::assert_flag(strict)
    checkmate::assert_flag(install)
    if (!is.null(format_df)) {
        checkmate::assert_string(format_df, na.ok = FALSE, min.chars = 1L)
    }

    res <- tar_eplus_use__sync_eplus(
        path = path,
        ver = ver,
        install = install,
        strict = strict
    )

    if (!is.null(format_df)) {
        options(eplustar.format_df = format_df)
    }

    invisible(res)
}

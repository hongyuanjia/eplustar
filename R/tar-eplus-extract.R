# Validate a tracked manifest vector and load it through the eplusr engine seam
tar_eplus_extract__read_job <- function(job, call = rlang::caller_env()) {
    manifest <- tar_eplus_files__resolve_manifest(job, call = call)
    tar_eplus_engine__current()$read_job(manifest)
}

# Merge explicit dot-args and optional args list for extraction calls
tar_eplus_extract__merge_query <- function(
    dot_args,
    args,
    call = rlang::caller_env()
) {
    if (!is.list(args)) {
        eplustar__abort(
            "{.arg args} must be a list of arguments forwarded to the extraction method.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    c(dot_args, args)
}

# Return an existing data.table without copying; convert other data.frames
tar_eplus_extract__ensure_dt <- function(x) {
    if (data.table::is.data.table(x)) {
        return(x)
    }
    data.table::as.data.table(x)
}

# Runtime body for tar_eplus_data()
tar_eplus_extract__data <- function(job, key_value, variable, dot_args, args) {
    job_obj <- tar_eplus_extract__read_job(job)
    query <- tar_eplus_extract__merge_query(dot_args, args)

    if (!is.null(key_value) && !("key_value" %in% names(query))) {
        query$key_value <- key_value
    }
    if (!is.null(variable) && !("name" %in% names(query))) {
        query$name <- variable
    }

    res <- do.call(job_obj$report_data, query)
    tar_eplus_extract__ensure_dt(res)
}

# Runtime body for tar_eplus_tabular()
tar_eplus_extract__tabular <- function(job, dot_args, args) {
    job_obj <- tar_eplus_extract__read_job(job)
    query <- tar_eplus_extract__merge_query(dot_args, args)

    res <- do.call(job_obj$tabular_data, query)
    if (is.data.frame(res)) {
        return(tar_eplus_extract__ensure_dt(res))
    }
    if (is.list(res)) {
        return(lapply(res, tar_eplus_extract__ensure_dt))
    }
    res
}

# Runtime body for tar_eplus_errors()
tar_eplus_extract__errors <- function(job, info, dot_args, args) {
    checkmate::assert_flag(info)
    job_obj <- tar_eplus_extract__read_job(job)
    query <- tar_eplus_extract__merge_query(dot_args, args)
    query$info <- info

    raw <- do.call(job_obj$errors, query)
    tar_eplus_diagnostics__as_table(raw, job_obj)
}

#' Extract Time-Series Report Data from an EnergyPlus Simulation Target
#'
#' Targetopia factory that loads a simulation target's `job.json` manifest via
#' `eplusr::read_job(job[1L], validate = TRUE, verify = "error")` (transparently
#' supporting [tar_eplus_run()], [tar_eplus_group()], and [tar_eplus_param()]),
#' extracts time-series results via `$report_data()`, and stores the returned
#' [data.table::data.table] using the configured tabular format
#' ([tar_eplus_format_parquet()] by default).
#'
#' Because Targetopia reserves `name` for the target name, pass the EnergyPlus
#' output variable filter via `variable` (mapped to `report_data(name = ...)`)
#' or inside `args = list(name = ...)`.
#'
#' @param name Symbol or character scalar giving the target name.
#' @param job Expression evaluating to an upstream simulation target's tracked
#'   file vector (whose first element is `job.json`).
#' @param key_value Optional expression forwarded to `$report_data(key_value = ...)`.
#' @param variable Optional expression forwarded to `$report_data(name = ...)`
#'   (EnergyPlus variable/meter name filter).
#' @param ... Additional query arguments forwarded to `$report_data(...)` (for
#'   example `environment_name`, `day_type`, `all = TRUE`, `which`). Evaluated
#'   with `targets` tidy evaluation so upstream target symbols are tracked.
#' @param args Optional expression evaluating to a named list of additional
#'   arguments forwarded to `$report_data(...)`. Defaults to `list()`.
#' @param format Character scalar storage format passed to
#'   [targets::tar_target_raw()]. Defaults to `options("eplustar.format_df")` or
#'   [tar_eplus_format_parquet()].
#' @param pattern Optional dynamic branching pattern expression (e.g.,
#'   `map(sim_job)`), evaluated with `targets` tidy evaluation.
#' @param tidy_eval Logical scalar indicating whether to apply tidy evaluation
#'   to query arguments and `pattern`. Defaults to
#'   `targets::tar_option_get("tidy_eval")`.
#' @param tar_args Optional list of additional arguments passed to
#'   [targets::tar_target_raw()] (such as `deployment`, `memory`, or `error`).
#'
#' @return A `tar_target` object whose value is a [data.table::data.table].
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_data(
#'         zone_temp,
#'         sim_base,
#'         variable = "Zone Mean Air Temperature",
#'         environment_name = "RUN PERIOD 1",
#'         all = TRUE
#'     )
#' )
#' }
#'
#' @export
tar_eplus_data <- function(
    name,
    job,
    key_value = NULL,
    variable = NULL,
    ...,
    args = list(),
    format = tar_eplus_format__default(),
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    tar_args = list()
) {
    if (missing(job)) {
        eplustar__abort(
            "{.arg job} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_target__build(
        name_sub = substitute(name),
        runner_name = "tar_eplus_extract__data",
        exprs = list(
            job = substitute(job),
            key_value = substitute(key_value),
            variable = substitute(variable),
            args = substitute(args)
        ),
        dot_subs = rlang::enexprs(...),
        pattern_sub = substitute(pattern),
        format = format,
        tidy_eval = tidy_eval,
        extra_args = tar_args,
        extra_arg_name = "tar_args"
    )
}

#' Extract Tabular Summary Reports from an EnergyPlus Simulation Target
#'
#' Targetopia factory that loads and verifies a simulation target's `job.json`
#' manifest via `eplusr::read_job(job[1L], validate = TRUE, verify = "error")`,
#' extracts EnergyPlus tabular reports via `$tabular_data()`, and stores the
#' result using the configured tabular format ([tar_eplus_format_parquet()] by
#' default).
#'
#' Note that `$tabular_data(wide = FALSE)` (the default) returns a single
#' [data.table::data.table] compatible with Parquet storage, whereas
#' `wide = TRUE` returns a named list of `data.table`s and should be paired with
#' a list-capable format such as `format = "rds"` or `format = "qs"`.
#'
#' @inheritParams tar_eplus_data
#' @param ... Query arguments forwarded to `$tabular_data(...)` (such as
#'   `report_name`, `report_for`, `table_name`, `column_name`, `row_name`,
#'   `wide`, `string_value`, `which`).
#' @param args Optional expression evaluating to a named list of additional
#'   arguments forwarded to `$tabular_data(...)`. Defaults to `list()`.
#'
#' @return A `tar_target` object whose value is a [data.table::data.table] (when
#'   `wide = FALSE`) or a named list of `data.table`s (when `wide = TRUE`).
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_tabular(
#'         end_uses,
#'         sim_base,
#'         report_name = "AnnualBuildingUtilityPerformanceSummary",
#'         table_name = "End Uses"
#'     )
#' )
#' }
#'
#' @export
tar_eplus_tabular <- function(
    name,
    job,
    ...,
    args = list(),
    format = tar_eplus_format__default(),
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    tar_args = list()
) {
    if (missing(job)) {
        eplustar__abort(
            "{.arg job} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    dot_subs <- rlang::enexprs(...)
    args_sub <- substitute(args)
    wide_in_args <- is.call(args_sub) &&
        identical(args_sub[[1L]], quote(list)) &&
        identical(as.list(args_sub)$wide, TRUE)
    if (identical(dot_subs$wide, TRUE) || wide_in_args) {
        tar_eplus_format__assert_list_capable(format)
    }

    tar_eplus_target__build(
        name_sub = substitute(name),
        runner_name = "tar_eplus_extract__tabular",
        exprs = list(
            job = substitute(job),
            args = args_sub
        ),
        dot_subs = dot_subs,
        pattern_sub = substitute(pattern),
        format = format,
        tidy_eval = tidy_eval,
        extra_args = tar_args,
        extra_arg_name = "tar_args"
    )
}

#' Extract Standardized `.err` Diagnostics from an EnergyPlus Simulation Target
#'
#' Targetopia factory that loads and verifies a simulation target's `job.json`
#' manifest via `eplusr::read_job(job[1L], validate = TRUE, verify = "error")`,
#' reads `.err` diagnostics via `$errors(info = info, ...)`, and normalizes
#' single, grouped, and parametric outputs into a single standardized
#' [data.table::data.table] with columns `case`, `index`, `envir_index`,
#' `envir`, `level_index`, `level`, and `message`.
#'
#' @inheritParams tar_eplus_data
#' @param info Expression evaluating to a logical scalar passed to
#'   `$errors(info = ...)`. When `FALSE` (default), excludes `"Info"` messages
#'   and returns warnings/severe/fatal entries only.
#' @param ... Additional arguments forwarded to `$errors(...)` (for example
#'   `which` on grouped or parametric jobs).
#' @param args Optional expression evaluating to a named list of additional
#'   arguments forwarded to `$errors(...)`. Defaults to `list()`.
#'
#' @return A `tar_target` object whose value is a standardized
#'   [data.table::data.table] of diagnostic messages.
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_errors(sim_err, sim_base),
#'     tar_eplus_errors(sim_err_all, sim_base, info = TRUE)
#' )
#' }
#'
#' @export
tar_eplus_errors <- function(
    name,
    job,
    info = FALSE,
    ...,
    args = list(),
    format = tar_eplus_format__default(),
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    tar_args = list()
) {
    if (missing(job)) {
        eplustar__abort(
            "{.arg job} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_target__build(
        name_sub = substitute(name),
        runner_name = "tar_eplus_extract__errors",
        exprs = list(
            job = substitute(job),
            info = substitute(info),
            args = substitute(args)
        ),
        dot_subs = rlang::enexprs(...),
        pattern_sub = substitute(pattern),
        format = format,
        tidy_eval = tidy_eval,
        extra_args = tar_args,
        extra_arg_name = "tar_args"
    )
}

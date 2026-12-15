# Open and integrity-verify a saved EnergyPlus job manifest
tar_eplus_extract__read_job <- function(job, call = rlang::caller_env()) {
    if (
        !checkmate::test_character(
            job,
            any.missing = FALSE,
            min.len = 1L,
            min.chars = 1L
        )
    ) {
        eplustar__abort(
            "{.arg job} must be a non-empty character vector whose first element is a saved {.file job.json} manifest.",
            class = "eplustar_invalid_job",
            call = call
        )
    }

    manifests <- job[grepl("(^|[/\\\\])job\\.json$", job, ignore.case = TRUE)]
    if (length(unique(manifests)) > 1L) {
        eplustar__abort(
            c(
                "Expected a single simulation manifest in {.arg job}, found {length(unique(manifests))}.",
                "i" = "Add {.code pattern = map(job)} to extract results across dynamic simulation branches."
            ),
            class = "eplustar_invalid_job",
            call = call
        )
    }

    manifest <- job[[1L]]
    eplustar__assert_existing_files(manifest, call = call)
    eplusr::read_job(manifest, validate = TRUE, verify = "error")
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

# Convert an ErrFile (or named list of ErrFiles) into one plain data.table
tar_eplus_extract__normalize_errors <- function(raw, job_obj) {
    empty_dt <- function() {
        data.table::data.table(
            case = character(0L),
            index = integer(0L),
            envir_index = integer(0L),
            envir = character(0L),
            level_index = integer(0L),
            level = character(0L),
            message = character(0L)
        )
    }

    as_plain_case <- function(ef, case_name) {
        if (is.null(ef) || !inherits(ef, "data.frame") || !nrow(ef)) {
            return(empty_dt())
        }
        data.table::data.table(
            case = rep(as.character(case_name), nrow(ef)),
            index = as.integer(ef$index),
            envir_index = as.integer(ef$envir_index),
            envir = as.character(ef$envir),
            level_index = as.integer(ef$level_index),
            level = as.character(ef$level),
            message = as.character(ef$message)
        )
    }

    if (inherits(raw, "data.frame")) {
        case_name <- tools::file_path_sans_ext(basename(job_obj$path("idf")))
        return(as_plain_case(raw, case_name))
    }

    if (!is.list(raw) || !length(raw)) {
        return(empty_dt())
    }

    nms <- names(raw)
    if (is.null(nms)) {
        nms <- paste0("case_", seq_along(raw))
    }

    parts <- vector("list", length(raw))
    for (i in seq_along(raw)) {
        parts[[i]] <- as_plain_case(raw[[i]], nms[[i]])
    }

    out <- data.table::rbindlist(parts, use.names = TRUE)
    if (!nrow(out)) {
        return(empty_dt())
    }
    out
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
    data.table::as.data.table(res)
}

# Runtime body for tar_eplus_tabular()
tar_eplus_extract__tabular <- function(job, dot_args, args) {
    job_obj <- tar_eplus_extract__read_job(job)
    query <- tar_eplus_extract__merge_query(dot_args, args)

    res <- do.call(job_obj$tabular_data, query)
    if (is.data.frame(res)) {
        return(data.table::as.data.table(res))
    }
    if (is.list(res)) {
        return(lapply(res, data.table::as.data.table))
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
    tar_eplus_extract__normalize_errors(raw, job_obj)
}

# Shared Targetopia builder for result extraction target factories
tar_eplus_extract__build_target <- function(
    name,
    runner_expr,
    job_sub,
    extra_exprs,
    dot_subs,
    args_sub,
    format,
    pattern_sub,
    tidy_eval,
    tar_args,
    call = rlang::caller_env()
) {
    if (!checkmate::test_string(format, na.ok = FALSE, min.chars = 1L)) {
        eplustar__abort(
            "{.arg format} must be a single non-empty character storage format.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }
    checkmate::assert_flag(tidy_eval)
    if (!is.list(tar_args)) {
        eplustar__abort(
            "{.arg tar_args} must be a list of extra arguments passed to {.fn targets::tar_target_raw}.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }
    reserved <- intersect(
        names(tar_args),
        c("name", "command", "pattern", "format")
    )
    if (length(reserved)) {
        eplustar__abort(
            "{.arg tar_args} cannot override reserved argument(s): {.val {reserved}}.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    envir <- targets::tar_option_get("envir")
    job_expr <- targets::tar_tidy_eval(
        job_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )
    eval_extras <- eplustar__tidy_eval_list(
        extra_exprs,
        envir = envir,
        tidy_eval = tidy_eval
    )
    eval_dots <- eplustar__tidy_eval_list(
        dot_subs,
        envir = envir,
        tidy_eval = tidy_eval
    )
    dot_list_expr <- rlang::call2("list", !!!eval_dots)
    args_expr <- targets::tar_tidy_eval(
        args_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )
    pattern_expr <- eplustar__eval_pattern(
        pattern_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )

    command <- as.expression(rlang::call2(
        runner_expr,
        job = job_expr,
        !!!eval_extras,
        dot_args = dot_list_expr,
        args = args_expr
    ))

    do.call(
        targets::tar_target_raw,
        c(
            list(
                name = name,
                command = command,
                pattern = pattern_expr,
                format = format
            ),
            tar_args
        )
    )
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
    format = eplustar__default_format_df(),
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    tar_args = list()
) {
    name <- eplustar__validate_target_name(substitute(name))
    if (missing(job)) {
        eplustar__abort(
            "{.arg job} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_extract__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_extract__data
        ),
        job_sub = substitute(job),
        extra_exprs = list(
            key_value = substitute(key_value),
            variable = substitute(variable)
        ),
        dot_subs = rlang::enexprs(...),
        args_sub = substitute(args),
        format = format,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        tar_args = tar_args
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
    format = eplustar__default_format_df(),
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    tar_args = list()
) {
    name <- eplustar__validate_target_name(substitute(name))
    if (missing(job)) {
        eplustar__abort(
            "{.arg job} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    dot_subs <- rlang::enexprs(...)
    if (
        identical(dot_subs$wide, TRUE) &&
            (identical(format, "parquet") ||
                startsWith(format, "format_custom"))
    ) {
        eplustar__abort(
            c(
                "{.code wide = TRUE} in {.fn tar_eplus_tabular} returns a named list of {.cls data.table}s and cannot be stored with Parquet format.",
                "i" = "Pass {.code format = \"rds\"} (or {.code format = \"qs\"}) when using {.code wide = TRUE}."
            ),
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_extract__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_extract__tabular
        ),
        job_sub = substitute(job),
        extra_exprs = list(),
        dot_subs = dot_subs,
        args_sub = substitute(args),
        format = format,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        tar_args = tar_args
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
    format = eplustar__default_format_df(),
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    tar_args = list()
) {
    name <- eplustar__validate_target_name(substitute(name))
    if (missing(job)) {
        eplustar__abort(
            "{.arg job} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_extract__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_extract__errors
        ),
        job_sub = substitute(job),
        extra_exprs = list(info = substitute(info)),
        dot_subs = rlang::enexprs(...),
        args_sub = substitute(args),
        format = format,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        tar_args = tar_args
    )
}

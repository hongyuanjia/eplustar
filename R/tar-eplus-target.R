# Deparse and validate a Targetopia target name expression
tar_eplus_target__validate_name <- function(name_sub) {
    name <- targets::tar_deparse_language(name_sub)
    targets::tar_assert_chr(name, "name must be a character string.")
    targets::tar_assert_scalar(name, "name must have length 1.")
    targets::tar_assert_nzchar(name, "name must be non-empty.")
    name
}

# Validate and normalize tidy-evaluated pattern argument for target factories
tar_eplus_target__eval_pattern <- function(pattern_sub, envir, tidy_eval) {
    if (is.null(pattern_sub)) {
        return(NULL)
    }

    as.expression(targets::tar_tidy_eval(
        pattern_sub,
        envir = envir,
        tidy_eval = tidy_eval
    ))
}

# Tidy-evaluate a list of substituted expressions while preserving NULL entries
tar_eplus_target__tidy_eval_list <- function(exprs, envir, tidy_eval) {
    lapply(exprs, function(x) {
        if (is.null(x)) {
            return(NULL)
        }
        targets::tar_tidy_eval(x, envir = envir, tidy_eval = tidy_eval)
    })
}

# Reject reserved targets::tar_target_raw() argument names before evaluating them
tar_eplus_target__assert_reserved_names <- function(
    nms,
    arg_name = "...",
    fixed_format = NULL,
    call = rlang::caller_env()
) {
    if (!is.null(fixed_format) && ("format" %in% nms)) {
        eplustar__abort(
            "{.arg format} is fixed to {.val {fixed_format}} and cannot be overridden.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    reserved <- intersect(nms, c("name", "command", "pattern", "format"))
    if (length(reserved)) {
        eplustar__abort(
            "{.arg {arg_name}} cannot override reserved argument(s): {.val {reserved}}.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    invisible(nms)
}

# Capture extra ... arguments for file-tracked factories while rejecting
# reserved target-construction names before any argument expression is evaluated
tar_eplus_target__capture_dots <- function(
    ...,
    fixed_format = "file",
    call = rlang::caller_env()
) {
    dot_exprs <- rlang::enexprs(...)
    tar_eplus_target__assert_reserved_names(
        nms = names(dot_exprs),
        arg_name = "...",
        fixed_format = fixed_format,
        call = call
    )
    list(...)
}

# Validate extra arguments forwarded to targets::tar_target_raw()
tar_eplus_target__assert_extra_args <- function(
    extra_args,
    arg_name = "...",
    fixed_format = NULL,
    call = rlang::caller_env()
) {
    if (!is.list(extra_args)) {
        eplustar__abort(
            "{.arg {arg_name}} must be a list of extra arguments passed to {.fn targets::tar_target_raw}.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    tar_eplus_target__assert_reserved_names(
        nms = names(extra_args),
        arg_name = arg_name,
        fixed_format = fixed_format,
        call = call
    )

    invisible(extra_args)
}

# Unified Targetopia target builder shared by all exported tar_eplus_* factories
tar_eplus_target__build <- function(
    name_sub,
    runner_name,
    exprs = list(),
    literals = list(),
    dot_subs = NULL,
    pattern_sub = NULL,
    format = "file",
    fixed_format = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    extra_args = list(),
    extra_arg_name = "...",
    include_target_name = FALSE,
    call = rlang::caller_env()
) {
    name <- tar_eplus_target__validate_name(name_sub)
    checkmate::assert_flag(tidy_eval)

    target_format <- if (!is.null(fixed_format)) {
        fixed_format
    } else {
        tar_eplus_format__assert_valid(format, arg = "format", call = call)
        format
    }

    tar_eplus_target__assert_extra_args(
        extra_args = extra_args,
        arg_name = extra_arg_name,
        fixed_format = fixed_format,
        call = call
    )

    envir <- targets::tar_option_get("envir")
    eval_exprs <- tar_eplus_target__tidy_eval_list(
        exprs,
        envir = envir,
        tidy_eval = tidy_eval
    )
    pattern_expr <- tar_eplus_target__eval_pattern(
        pattern_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )

    cmd_args <- eval_exprs
    if (!is.null(dot_subs)) {
        eval_dots <- tar_eplus_target__tidy_eval_list(
            dot_subs,
            envir = envir,
            tidy_eval = tidy_eval
        )
        cmd_args <- c(
            cmd_args,
            list(dot_args = rlang::call2("list", !!!eval_dots))
        )
    }
    if (length(literals)) {
        cmd_args <- c(cmd_args, literals)
    }
    if (isTRUE(include_target_name)) {
        cmd_args$target_name <- name
    }

    # Invoke internal runner via namespace lookup so targets statically tracks
    # upstream symbols and user functions while workers need not attach eplustar
    runner_expr <- rlang::call2(
        "$",
        rlang::expr(asNamespace("eplustar")),
        rlang::sym(runner_name)
    )
    command <- as.expression(rlang::call2(runner_expr, !!!cmd_args))

    do.call(
        targets::tar_target_raw,
        c(
            list(
                name = name,
                command = command,
                pattern = pattern_expr,
                format = target_format
            ),
            extra_args
        )
    )
}

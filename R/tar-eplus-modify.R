# Extract and validate the single primary .idf/.imf file from a tracked vector
tar_eplus_modify__single_idf_path <- function(
    idf,
    call = rlang::caller_env()
) {
    if (
        !checkmate::test_character(
            idf,
            any.missing = FALSE,
            min.len = 1L,
            min.chars = 1L
        )
    ) {
        eplustar__abort(
            "{.arg idf} must be a non-empty character vector of tracked model file paths.",
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    split_files <- eplustar__split_idf_files(idf)
    primary <- eplustar__normalize_slashes(split_files$idf)
    if (!length(primary)) {
        eplustar__abort(
            "No primary {.val .idf} or {.val .imf} file found in {.arg idf}.",
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    # Check existence before deduplicating so missing paths report cleanly
    eplustar__assert_existing_files(primary, call = call)
    primary <- eplustar__dedup_paths(primary)
    if (length(primary) != 1L) {
        eplustar__abort(
            c(
                "Expected a single primary {.val .idf} or {.val .imf} file, not {length(primary)}.",
                "i" = "Use dynamic branching (e.g., {.code pattern = map(...)}) to transform multiple models."
            ),
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    primary[[1L]]
}

# Validate and normalize the base output directory scalar at runtime
tar_eplus_modify__normalize_dir <- function(dir, call = rlang::caller_env()) {
    if (!checkmate::test_string(dir, na.ok = FALSE, min.chars = 1L)) {
        eplustar__abort(
            "{.arg dir} must be a single non-empty character directory path.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    dir_clean <- sub("/+$", "", eplustar__normalize_slashes(dir))
    if (!nzchar(dir_clean)) {
        dir_clean <- "/"
    }
    dir_clean
}

# Count non-zero validation issue categories in an eplusr IdfValidity object
tar_eplus_modify__validity_counts <- function(validity) {
    nms <- names(validity)
    counts <- integer(length(nms))
    names(counts) <- nms

    for (i in seq_along(nms)) {
        item <- validity[[i]]
        counts[[i]] <- if (is.data.frame(item)) nrow(item) else length(item)
    }

    counts[counts > 0L]
}

# Enforce the configured eplusr validation gate before writing the output IDF
tar_eplus_modify__assert_valid_model <- function(
    idf,
    validate,
    branch_name,
    call = rlang::caller_env()
) {
    if (identical(validate, "none")) {
        return(invisible(NULL))
    }

    if (isTRUE(idf$is_valid(level = validate))) {
        return(invisible(NULL))
    }

    val <- idf$validate(level = validate)
    counts <- tar_eplus_modify__validity_counts(val)
    bullets <- if (length(counts)) {
        rlang::set_names(
            sprintf("{.field %s}: %d issue(s)", names(counts), counts),
            rep("x", length(counts))
        )
    } else {
        character(0L)
    }

    eplustar__abort(
        c(
            "EnergyPlus model failed {.val {validate}} validation for target {.val {branch_name}}:",
            bullets,
            "i" = "Fix the model issues or set {.code validate = \"draft\"} or {.code validate = \"none\"} to relax the gate."
        ),
        class = "eplustar_invalid_model",
        validity = val,
        call = call
    )
}

# Resolve relative external file fields against source_dir on detached Idfs
# (such as the unsaved Idf returned by eplusr::transition()) so Idf$save()
# handles both copy_external = TRUE and FALSE consistently without warnings.
tar_eplus_modify__resolve_detached_externals <- function(idf, source_dir) {
    if (!is.null(idf$path())) {
        return(invisible(NULL))
    }

    dt <- idf$external_deps(full = TRUE)
    if (!nrow(dt)) {
        return(invisible(NULL))
    }

    keep <- !is.na(dt$id) &
        !is.na(dt$value) &
        nzchar(dt$value) &
        !grepl("^(/|[A-Za-z]:[/\\\\])", dt$value)
    if (!any(keep)) {
        return(invisible(NULL))
    }

    sub_dt <- data.table::copy(dt[keep])
    candidates <- file.path(source_dir, sub_dt$value)
    exists_mask <- file.exists(candidates) & !dir.exists(candidates)
    if (!any(exists_mask)) {
        return(invisible(NULL))
    }

    sub_dt <- sub_dt[exists_mask]
    resolved <- normalizePath(
        candidates[exists_mask],
        winslash = "/",
        mustWork = TRUE
    )
    data.table::set(sub_dt, j = "value", value = resolved)
    eplusr::with_silent(eplusr::without_checking(
        idf$update(sub_dt[, c("id", "class", "index", "value"), with = FALSE])
    ))

    invisible(NULL)
}

# Validate, save deterministically into an isolated target/branch directory,
# and return the tracked file vector (primary .idf first, sorted externals after)
tar_eplus_modify__save_and_collect <- function(
    idf,
    source_path,
    dir,
    validate,
    save_format,
    copy_external,
    target_name,
    call = rlang::caller_env()
) {
    branch_name <- targets::tar_name(default = target_name)
    tar_eplus_modify__assert_valid_model(
        idf = idf,
        validate = validate,
        branch_name = branch_name,
        call = call
    )

    out_dir <- file.path(dir, branch_name)
    if (!dir.exists(out_dir)) {
        dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
    }
    if (!dir.exists(out_dir)) {
        eplustar__abort(
            "Failed to create model output directory {.path {out_dir}}.",
            class = "eplustar_io_error",
            call = call
        )
    }

    tar_eplus_modify__resolve_detached_externals(
        idf = idf,
        source_dir = dirname(source_path)
    )

    out_path <- file.path(out_dir, paste0(branch_name, ".idf"))
    idf$save(
        path = out_path,
        format = save_format,
        overwrite = TRUE,
        copy_external = copy_external
    )

    primary <- eplustar__to_relative_wd(out_path)
    ext_paths <- eplustar__extract_idf_deps(idf)
    eplustar__dedup_paths(c(primary, ext_paths))
}

# Runtime execution body for tar_eplus_modify()
tar_eplus_modify__run <- function(
    idf,
    fun,
    args,
    dir,
    validate,
    save_format,
    copy_external,
    target_name
) {
    if (!checkmate::test_function(fun)) {
        eplustar__abort(
            "{.arg fun} must be a function taking an {.cls Idf} object as its first argument.",
            class = "eplustar_invalid_arg"
        )
    }
    if (!is.list(args)) {
        eplustar__abort(
            "{.arg args} must be a list of additional arguments passed to {.arg fun}.",
            class = "eplustar_invalid_arg"
        )
    }

    dir_clean <- tar_eplus_modify__normalize_dir(dir)
    idf_path <- tar_eplus_modify__single_idf_path(idf)

    # Keep the R6 Idf strictly within this call frame so nothing crosses targets
    idf_obj <- eplusr::read_idf(idf_path)
    res <- eplusr::with_option(
        list(validate_level = validate),
        do.call(fun, c(list(idf_obj), args))
    )

    if (eplusr::is_idf(res)) {
        idf_out <- res
    } else if (is.null(res)) {
        idf_out <- idf_obj
    } else {
        eplustar__abort(
            c(
                "Measure function {.arg fun} must return an {.cls Idf} object (or {.code NULL} for in-place modification), not {.cls {class(res)[[1L]]}}.",
                "i" = "Return {.code idf} explicitly at the end of {.arg fun}."
            ),
            class = "eplustar_invalid_measure"
        )
    }

    tar_eplus_modify__save_and_collect(
        idf = idf_out,
        source_path = idf_path,
        dir = dir_clean,
        validate = validate,
        save_format = save_format,
        copy_external = copy_external,
        target_name = target_name
    )
}

# Validate target EnergyPlus version scalar passed to tar_eplus_transition()
tar_eplus_modify__assert_ver <- function(ver, call = rlang::caller_env()) {
    valid <- length(ver) == 1L &&
        !is.na(ver) &&
        ((is.character(ver) && nzchar(ver)) ||
            (is.numeric(ver) && is.finite(ver)) ||
            inherits(ver, "numeric_version"))

    if (!valid) {
        eplustar__abort(
            "{.arg ver} must be a single non-missing EnergyPlus version (character, numeric, or {.cls numeric_version}).",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    ver
}

# Runtime execution body for tar_eplus_transition()
tar_eplus_modify__transition <- function(
    idf,
    ver,
    dir,
    validate,
    save_format,
    copy_external,
    target_name
) {
    ver <- tar_eplus_modify__assert_ver(ver)
    dir_clean <- tar_eplus_modify__normalize_dir(dir)
    idf_path <- tar_eplus_modify__single_idf_path(idf)

    idf_obj <- eplusr::read_idf(idf_path)
    idf_out <- eplusr::transition(
        idf = idf_obj,
        ver = ver,
        keep_all = FALSE,
        save = FALSE
    )

    tar_eplus_modify__save_and_collect(
        idf = idf_out,
        source_path = idf_path,
        dir = dir_clean,
        validate = validate,
        save_format = save_format,
        copy_external = copy_external,
        target_name = target_name
    )
}

# Shared Targetopia builder for file-tracked model transformation factories
tar_eplus_modify__build_target <- function(
    name,
    runner_expr,
    idf_sub,
    extra_exprs,
    dir_sub,
    validate,
    save_format,
    copy_external,
    pattern_sub,
    tidy_eval,
    dots,
    call = rlang::caller_env()
) {
    checkmate::assert_flag(copy_external)
    checkmate::assert_flag(tidy_eval)
    eplustar__assert_no_format_override(dots, call = call)

    envir <- targets::tar_option_get("envir")
    idf_expr <- targets::tar_tidy_eval(
        idf_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )
    eval_extras <- lapply(
        extra_exprs,
        targets::tar_tidy_eval,
        envir = envir,
        tidy_eval = tidy_eval
    )
    dir_expr <- targets::tar_tidy_eval(
        dir_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )
    pattern_expr <- eplustar__eval_pattern(
        pattern_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )

    # Preserve user expressions in the command AST for targets static analysis
    command <- as.expression(rlang::call2(
        runner_expr,
        idf = idf_expr,
        !!!eval_extras,
        dir = dir_expr,
        validate = validate,
        save_format = save_format,
        copy_external = copy_external,
        target_name = name
    ))

    do.call(
        targets::tar_target_raw,
        c(
            list(
                name = name,
                command = command,
                pattern = pattern_expr,
                format = "file"
            ),
            dots
        )
    )
}

#' Transform an EnergyPlus Model with a Pure R Measure Function
#'
#' Targetopia factory that reads an upstream tracked `.idf`/`.imf` model,
#' applies a pure R measure function `fun(idf, ...)` compatible with `eplusr`
#' measure conventions, enforces the chosen `eplusr` validation gate before
#' writing to disk, saves the model deterministically into an isolated
#' target/branch directory under `dir`, and returns the resulting tracked file
#' vector (`format = "file"`).
#'
#' No `eplusr::Idf` R6 object ever crosses a target boundary. The `fun`
#' expression is preserved directly in the target command AST so `targets`
#' static code analysis detects edits to measure functions defined in `R/` (for
#' example via `targets::tar_source()`). Multiple `tar_eplus_modify()` targets
#' can be chained without running any EnergyPlus simulation, and dynamic
#' branching via `pattern = map(...)` writes each branch to its own isolated
#' subdirectory (`dir/<branch_name>/<branch_name>.idf`) so parallel workers
#' never collide.
#'
#' @param name Symbol or character scalar giving the target name.
#' @param idf Expression evaluating to an upstream tracked model file vector
#'   (from [tar_eplus_idf()], [tar_eplus_modify()], [tar_eplus_transition()], or
#'   a literal `.idf`/`.imf` path). External dependency paths are automatically
#'   separated from the primary model file.
#' @param fun Expression evaluating to a measure function `function(idf, ...)`
#'   that takes an `eplusr::Idf` object as its first argument and returns the
#'   modified `Idf` object (or `NULL` after mutating `idf` in place).
#' @param args Expression evaluating to a list of additional arguments forwarded
#'   to `fun` via [base::do.call()]. Defaults to `list()`. May reference
#'   upstream targets for dynamic branching.
#' @param dir Expression evaluating to the base output directory where isolated
#'   target/branch model subdirectories are written. Defaults to
#'   `"data/models"`.
#' @param validate Character scalar specifying the `eplusr` validation gate
#'   enforced before writing output: `"final"` (default), `"draft"`, or
#'   `"none"`.
#' @param save_format Character scalar passed to `Idf$save(format = ...)` for
#'   deterministic serialization. One of `"sorted"` (default), `"asis"`,
#'   `"new_top"`, or `"new_bot"`.
#' @param copy_external Logical scalar passed to
#'   `Idf$save(copy_external = ...)`. When `TRUE` (default), existing external
#'   dependencies are copied alongside the generated `.idf` in its isolated
#'   directory and included in the returned tracked file vector.
#' @param pattern Optional dynamic branching pattern expression (e.g.,
#'   `map(...)`), evaluated with `targets` tidy evaluation.
#' @param tidy_eval Logical scalar indicating whether to apply tidy evaluation
#'   to `idf`, `fun`, `args`, `dir`, and `pattern`. Defaults to
#'   `targets::tar_option_get("tidy_eval")`.
#' @param ... Additional arguments passed to [targets::tar_target_raw()] (except
#'   `format`, which is fixed to `"file"`).
#'
#' @return A `tar_target` object (from [targets::tar_target_raw()]) whose value
#'   is a character vector of tracked output file paths with `format = "file"`
#'   (primary `.idf` path first, followed by sorted existing external
#'   dependencies).
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_idf(seed_idf, "data-raw/office.idf"),
#'     tar_eplus_modify(
#'         env_idf,
#'         seed_idf,
#'         upgrade_envelope,
#'         args = list(r_value = 4.0)
#'     )
#' )
#' }
#'
#' @export
tar_eplus_modify <- function(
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
) {
    name <- eplustar__validate_target_name(substitute(name))

    if (missing(idf)) {
        eplustar__abort(
            "{.arg idf} is required.",
            class = "eplustar_invalid_arg"
        )
    }
    if (missing(fun)) {
        eplustar__abort(
            "{.arg fun} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_modify__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_modify__run
        ),
        idf_sub = substitute(idf),
        extra_exprs = list(fun = substitute(fun), args = substitute(args)),
        dir_sub = substitute(dir),
        validate = match.arg(validate),
        save_format = match.arg(save_format),
        copy_external = copy_external,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        dots = list(...)
    )
}

#' Upgrade an EnergyPlus Model to a Target Version
#'
#' Targetopia factory that reads an upstream tracked `.idf`/`.imf` model,
#' upgrades it to `ver` using pure-R [eplusr::transition()], enforces the chosen
#' `eplusr` validation gate before writing to disk, saves the upgraded model
#' deterministically into an isolated target/branch directory under `dir`, and
#' returns the resulting tracked file vector (`format = "file"`).
#'
#' @inheritParams tar_eplus_modify
#' @param ver Expression evaluating to the target EnergyPlus version (character
#'   scalar such as `"25.1"` or `"25.1.0"`, numeric scalar, or
#'   [base::numeric_version]). Passed to [eplusr::transition()].
#' @param tidy_eval Logical scalar indicating whether to apply tidy evaluation
#'   to `idf`, `ver`, `dir`, and `pattern`. Defaults to
#'   `targets::tar_option_get("tidy_eval")`.
#'
#' @return A `tar_target` object (from [targets::tar_target_raw()]) whose value
#'   is a character vector of tracked output file paths with `format = "file"`
#'   (primary `.idf` path first, followed by sorted existing external
#'   dependencies).
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_idf(legacy_idf, "data-raw/office_v24_1.idf"),
#'     tar_eplus_transition(upgraded_idf, legacy_idf, ver = "24.2")
#' )
#' }
#'
#' @export
tar_eplus_transition <- function(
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
) {
    name <- eplustar__validate_target_name(substitute(name))

    if (missing(idf)) {
        eplustar__abort(
            "{.arg idf} is required.",
            class = "eplustar_invalid_arg"
        )
    }
    if (missing(ver)) {
        eplustar__abort(
            "{.arg ver} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_modify__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_modify__transition
        ),
        idf_sub = substitute(idf),
        extra_exprs = list(ver = substitute(ver)),
        dir_sub = substitute(dir),
        validate = match.arg(validate),
        save_format = match.arg(save_format),
        copy_external = copy_external,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        dots = list(...)
    )
}

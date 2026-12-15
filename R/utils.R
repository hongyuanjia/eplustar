# Raise a structured eplustar error via cli::cli_abort()
eplustar__abort <- function(
    message,
    class = NULL,
    ...,
    call = rlang::caller_env(),
    .envir = rlang::caller_env()
) {
    cli::cli_abort(
        message = message,
        class = c(class, "eplustar_error"),
        ...,
        call = call,
        .envir = .envir
    )
}

# Normalize path separators to forward slashes for cross-platform portability
eplustar__normalize_slashes <- function(path) {
    gsub("\\\\", "/", path)
}

# Convert paths inside the current working directory to portable relative paths
eplustar__to_relative_wd <- function(path) {
    if (!length(path)) {
        return(character(0L))
    }

    wd <- normalizePath(getwd(), winslash = "/", mustWork = TRUE)
    prefix <- paste0(sub("/+$", "", wd), "/")
    norm <- normalizePath(path, winslash = "/", mustWork = FALSE)

    is_under_wd <- startsWith(norm, prefix)
    out <- norm
    out[is_under_wd] <- substring(norm[is_under_wd], nchar(prefix) + 1L)
    out
}

# Deduplicate existing paths by canonical path while preserving first appearance
eplustar__dedup_paths <- function(paths) {
    if (!length(paths)) {
        return(character(0L))
    }

    canon <- normalizePath(paths, winslash = "/", mustWork = TRUE)
    paths[!duplicated(canon)]
}

# Validate that every path exists on disk and points to a regular file
eplustar__assert_existing_files <- function(path, call = rlang::caller_env()) {
    if (
        !checkmate::test_character(
            path,
            any.missing = FALSE,
            min.len = 1L,
            min.chars = 1L
        )
    ) {
        eplustar__abort(
            "{.arg path} must be a non-empty character vector of file paths without missing or empty values.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    missing <- !file.exists(path)
    if (any(missing)) {
        n_missing <- sum(missing)
        eplustar__abort(
            c(
                "{cli::qty(n_missing)}Input file{?s} not found:",
                rlang::set_names(
                    sprintf("{.path %s}", path[missing]),
                    rep("x", n_missing)
                )
            ),
            class = "eplustar_missing_file",
            call = call
        )
    }

    is_dir <- dir.exists(path)
    if (any(is_dir)) {
        n_dir <- sum(is_dir)
        eplustar__abort(
            c(
                "{cli::qty(n_dir)}Expected file path{?s}, not director{?y/ies}:",
                rlang::set_names(
                    sprintf("{.path %s}", path[is_dir]),
                    rep("x", n_dir)
                )
            ),
            class = "eplustar_invalid_file",
            call = call
        )
    }

    invisible(path)
}

# Deparse and validate a Targetopia target name expression
eplustar__validate_target_name <- function(name_sub) {
    name <- targets::tar_deparse_language(name_sub)
    targets::tar_assert_chr(name, "name must be a character string.")
    targets::tar_assert_scalar(name, "name must have length 1.")
    targets::tar_assert_nzchar(name, "name must be non-empty.")
    name
}

# Validate and normalize tidy-evaluated pattern argument for target factories
eplustar__eval_pattern <- function(pattern_sub, envir, tidy_eval) {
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
eplustar__tidy_eval_list <- function(exprs, envir, tidy_eval) {
    lapply(exprs, function(x) {
        if (is.null(x)) {
            return(NULL)
        }
        targets::tar_tidy_eval(x, envir = envir, tidy_eval = tidy_eval)
    })
}

# Reject format overrides in file-tracked target factories
eplustar__assert_no_format_override <- function(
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

# Collect existing external dependency paths from an open Idf as sorted relative paths
eplustar__extract_idf_deps <- function(idf) {
    deps <- idf$external_deps(full = FALSE)
    if (!length(deps)) {
        return(character(0L))
    }

    deps <- deps[!is.na(deps) & nzchar(deps) & file.exists(deps)]
    if (!length(deps)) {
        return(character(0L))
    }

    sort(unique(eplustar__to_relative_wd(deps)))
}

# Separate primary EnergyPlus model files (.idf/.imf) from external dependencies
eplustar__split_idf_files <- function(files) {
    checkmate::assert_character(files, any.missing = FALSE, min.chars = 1L)

    is_idf <- grepl("\\.(idf|imf)$", files, ignore.case = TRUE)
    list(
        idf = files[is_idf],
        external = files[!is_idf]
    )
}

# Extract and validate the single primary .idf/.imf file from a tracked vector
eplustar__single_idf_path <- function(idf, call = rlang::caller_env()) {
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
                "i" = "Use dynamic branching (e.g., {.code pattern = map(...)}) or {.fn tar_eplus_group} for multiple models."
            ),
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    primary[[1L]]
}

# Validate and normalize a scalar directory path at runtime
eplustar__normalize_dir <- function(
    dir,
    arg = "dir",
    call = rlang::caller_env()
) {
    if (!checkmate::test_string(dir, na.ok = FALSE, min.chars = 1L)) {
        eplustar__abort(
            "{.arg {arg}} must be a single non-empty character directory path.",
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

# Validate IDF/IMF path(s) and optionally collect existing external dependencies
eplustar__collect_idf_files <- function(path, external = TRUE) {
    checkmate::assert_flag(external)
    eplustar__assert_existing_files(path)

    split_in <- eplustar__split_idf_files(path)
    if (length(split_in$external)) {
        n_bad <- length(split_in$external)
        eplustar__abort(
            c(
                "{cli::qty(n_bad)}Expected EnergyPlus model file{?s} with {.val .idf} or {.val .imf} extension:",
                rlang::set_names(
                    sprintf("{.path %s}", split_in$external),
                    rep("x", n_bad)
                )
            ),
            class = "eplustar_invalid_idf"
        )
    }

    idf_paths <- eplustar__dedup_paths(eplustar__normalize_slashes(path))
    if (!external) {
        return(idf_paths)
    }

    # Read each model briefly inside this function scope so no R6 Idf escapes
    ext_list <- vector("list", length(idf_paths))
    for (i in seq_along(idf_paths)) {
        idf <- eplusr::read_idf(idf_paths[[i]])
        ext_list[[i]] <- eplustar__extract_idf_deps(idf)
        rm(idf)
    }

    ext_paths <- unlist(ext_list, use.names = FALSE)
    eplustar__dedup_paths(c(idf_paths, ext_paths))
}

# Validate EPW weather path(s) and return portable paths
eplustar__validate_epw_files <- function(
    path,
    dedup = TRUE,
    call = rlang::caller_env()
) {
    eplustar__assert_existing_files(path, call = call)

    is_epw <- grepl("\\.epw$", path, ignore.case = TRUE)
    if (any(!is_epw)) {
        bad <- path[!is_epw]
        n_bad <- length(bad)
        eplustar__abort(
            c(
                "{cli::qty(n_bad)}Expected EnergyPlus weather file{?s} with {.val .epw} extension:",
                rlang::set_names(
                    sprintf("{.path %s}", bad),
                    rep("x", n_bad)
                )
            ),
            class = "eplustar_invalid_epw",
            call = call
        )
    }

    paths <- eplustar__normalize_slashes(path)
    if (isTRUE(dedup)) {
        return(eplustar__dedup_paths(paths))
    }
    paths
}

# Resolve the default targets storage format for tabular extraction targets
eplustar__default_format_df <- function() {
    opt <- getOption("eplustar.format_df", default = NULL)
    if (is.null(opt)) {
        return(tar_eplus_format_parquet())
    }

    if (!checkmate::test_string(opt, na.ok = FALSE, min.chars = 1L)) {
        eplustar__abort(
            "Option {.code eplustar.format_df} must be a single non-empty character string or {.code NULL}.",
            class = "eplustar_invalid_option"
        )
    }

    opt
}

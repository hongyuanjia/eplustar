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

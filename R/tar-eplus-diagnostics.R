# Return a guaranteed zero-row plain data.table matching the diagnostics schema
tar_eplus_diagnostics__empty_table <- function() {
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

# Normalize polymorphic job$errors() output (single ErrFile or list of ErrFiles)
# into a consistently named list of case entries while preserving attributes
tar_eplus_diagnostics__unwrap <- function(raw, job) {
    if (is.null(raw)) {
        return(list())
    }

    if (inherits(raw, "data.frame")) {
        case_name <- tools::file_path_sans_ext(basename(job$path("idf")))
        out <- list(raw)
        names(out) <- case_name
        return(out)
    }

    if (!is.list(raw) || !length(raw)) {
        return(list())
    }

    nms <- names(raw)
    if (is.null(nms)) {
        nms <- paste0("case_", seq_along(raw))
    } else {
        missing_nm <- is.na(nms) | !nzchar(nms)
        if (any(missing_nm)) {
            nms[missing_nm] <- paste0("case_", which(missing_nm))
        }
    }

    names(raw) <- nms
    raw
}

# Summarize per-case fatal status, severe counts, and relative .err file paths
# for simulation failure and strict_severe gating; surface read failures so
# callers can fail closed rather than silently passing unverifiable runs
tar_eplus_diagnostics__summarize <- function(job) {
    raw <- suppressWarnings(tryCatch(
        job$errors(info = FALSE),
        error = function(e) e
    ))
    if (inherits(raw, "error")) {
        return(list(
            case_names = character(0L),
            fatal_cases = character(0L),
            severe_counts = integer(0L),
            err_paths = character(0L),
            read_error = raw
        ))
    }

    err_list <- tar_eplus_diagnostics__unwrap(raw, job)
    n_err <- length(err_list)
    case_names <- names(err_list) %||% character(0L)

    err_paths <- character(n_err)
    is_fatal <- logical(n_err)
    severe_counts <- integer(n_err)

    for (i in seq_len(n_err)) {
        ef <- err_list[[i]]
        ep <- attr(ef, "path")
        if (is.character(ep) && length(ep) == 1L && nzchar(ep)) {
            err_paths[[i]] <- ep
        }
        if (inherits(ef, "data.frame") && nrow(ef) > 0L) {
            lvl <- tolower(as.character(ef$level))
            is_fatal[[i]] <- any(lvl == "fatal", na.rm = TRUE) ||
                isFALSE(attr(ef, "successful"))
            severe_counts[[i]] <- sum(lvl == "severe", na.rm = TRUE)
        } else if (isFALSE(attr(ef, "successful"))) {
            is_fatal[[i]] <- TRUE
        }
    }

    nz_paths <- err_paths[nzchar(err_paths)]
    rel_paths <- if (length(nz_paths)) {
        unique(eplustar__to_relative_wd(nz_paths))
    } else {
        character(0L)
    }

    list(
        case_names = case_names,
        fatal_cases = unique(case_names[is_fatal]),
        severe_counts = severe_counts,
        err_paths = rel_paths,
        read_error = NULL
    )
}

# Convert polymorphic job$errors() output into one standardized 7-column data.table
tar_eplus_diagnostics__as_table <- function(raw, job) {
    err_list <- tar_eplus_diagnostics__unwrap(raw, job)
    if (!length(err_list)) {
        return(tar_eplus_diagnostics__empty_table())
    }

    has_rows <- vapply(
        err_list,
        function(ef) inherits(ef, "data.frame") && nrow(ef) > 0L,
        logical(1L)
    )
    if (!any(has_rows)) {
        return(tar_eplus_diagnostics__empty_table())
    }

    # rbindlist(idcol = "case") binds ErrFile data.tables directly in C, adding
    # `case` while stripping ErrFile class/attributes; drop optional `num`
    # (emitted only when Recurring Errors exist) so branch Parquet schemas match
    out <- data.table::rbindlist(
        err_list[has_rows],
        idcol = "case",
        use.names = TRUE,
        fill = TRUE
    )
    cols <- c(
        "case",
        "index",
        "envir_index",
        "envir",
        "level_index",
        "level",
        "message"
    )
    extra <- setdiff(names(out), cols)
    if (length(extra)) {
        data.table::set(out, j = extra, value = NULL)
    }
    data.table::setcolorder(out, cols)
    out
}

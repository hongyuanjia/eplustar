# Separate primary EnergyPlus model files (.idf/.imf) from external dependencies
tar_eplus_files__split_idf <- function(files) {
    checkmate::assert_character(files, any.missing = FALSE, min.chars = 1L)

    is_idf <- grepl("\\.(idf|imf)$", files, ignore.case = TRUE)
    list(
        idf = files[is_idf],
        external = files[!is_idf]
    )
}

# Collect existing external dependency paths from an open Idf as sorted relative paths
tar_eplus_files__extract_idf_deps <- function(idf) {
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

# Validate IDF/IMF path(s) and optionally collect existing external dependencies
tar_eplus_files__collect_idf <- function(path, external = TRUE) {
    checkmate::assert_flag(external)
    eplustar__assert_existing_files(path)

    split_in <- tar_eplus_files__split_idf(path)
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

    # Read each model briefly inside this call frame so no R6 Idf escapes
    ext_list <- vector("list", length(idf_paths))
    for (i in seq_along(idf_paths)) {
        idf <- eplusr::read_idf(idf_paths[[i]])
        ext_list[[i]] <- tar_eplus_files__extract_idf_deps(idf)
        rm(idf)
    }

    ext_paths <- unlist(ext_list, use.names = FALSE)
    eplustar__dedup_paths(c(idf_paths, ext_paths))
}

# Flatten all tracked file paths (primary models and external dependencies)
# from a character vector or list of vectors for directory-cleanup protection
tar_eplus_files__all_paths <- function(x) {
    flat <- if (is.list(x)) {
        unlist(x, use.names = FALSE)
    } else {
        x
    }
    if (!is.character(flat) || !length(flat)) {
        return(character(0L))
    }
    flat[!is.na(flat) & nzchar(flat)]
}

# Shared primary .idf/.imf extraction and existence validation core
tar_eplus_files__extract_primary_idfs <- function(
    paths,
    arg,
    type_msg,
    call = rlang::caller_env()
) {
    if (
        !checkmate::test_character(
            paths,
            any.missing = FALSE,
            min.len = 1L,
            min.chars = 1L
        )
    ) {
        eplustar__abort(
            type_msg,
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    split_files <- tar_eplus_files__split_idf(paths)
    primary <- eplustar__normalize_slashes(split_files$idf)
    if (!length(primary)) {
        eplustar__abort(
            "No primary {.val .idf} or {.val .imf} file found in {.arg {arg}}.",
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    eplustar__assert_existing_files(primary, call = call)
    primary
}

# Extract and validate the single primary .idf/.imf file from a tracked vector
tar_eplus_files__single_idf <- function(idf, call = rlang::caller_env()) {
    primary <- tar_eplus_files__extract_primary_idfs(
        paths = idf,
        arg = "idf",
        type_msg = "{.arg idf} must be a non-empty character vector of tracked model file paths.",
        call = call
    )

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

# Extract and validate one or more primary .idf/.imf paths (preserving order
# and intentional duplicates for multi-weather group_job() pairings, and
# assigning unique case names when basenames collide under separate = TRUE)
tar_eplus_files__multi_idf <- function(idfs, call = rlang::caller_env()) {
    in_names <- names(idfs)
    flat <- if (is.list(idfs)) {
        unlist(idfs, use.names = FALSE)
    } else {
        idfs
    }

    primary <- tar_eplus_files__extract_primary_idfs(
        paths = flat,
        arg = "idfs",
        type_msg = "{.arg idfs} must be a non-empty character vector (or list of vectors) of tracked model file paths.",
        call = call
    )

    # Preserve valid unique user-supplied names when they align 1:1 with models
    if (
        length(in_names) == length(primary) &&
            checkmate::test_names(in_names, type = "unique")
    ) {
        names(primary) <- in_names
        return(primary)
    }

    # Disambiguate colliding basenames so eplusr::group_job(separate = TRUE)
    # writes each case into a distinct subdirectory without copy collisions
    stems <- tools::file_path_sans_ext(basename(primary))
    if (anyDuplicated(tolower(stems)) > 0L) {
        names(primary) <- make.unique(stems, sep = "_")
    }

    primary
}

# Validate EPW weather path(s) and return portable paths
tar_eplus_files__validate_epw <- function(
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

# Validate and normalize EPW inputs across NULL, scalar, vector, and list shapes
tar_eplus_files__resolve_epw <- function(
    epw,
    allow_multiple = FALSE,
    call = rlang::caller_env()
) {
    if (is.null(epw)) {
        return(NULL)
    }

    if (is.list(epw)) {
        if (!allow_multiple) {
            eplustar__abort(
                "{.arg epw} must be {.code NULL} or a character vector of {.val .epw} file paths.",
                class = "eplustar_invalid_epw",
                call = call
            )
        }
        if (!length(epw)) {
            return(NULL)
        }

        out <- vector("list", length(epw))
        for (i in seq_along(epw)) {
            el <- epw[[i]]
            if (is.null(el) || (length(el) == 1L && is.na(el))) {
                # vector("list", n) initializes entries to NULL; assigning NULL
                # via out[[i]] <- NULL would delete the slot and shrink the list
                next
            }
            v <- tar_eplus_files__validate_epw(
                el,
                dedup = TRUE,
                call = call
            )
            if (length(v) != 1L) {
                eplustar__abort(
                    "Each non-{.code NULL} element of {.arg epw} must resolve to a single {.val .epw} file.",
                    class = "eplustar_invalid_epw",
                    call = call
                )
            }
            out[[i]] <- v[[1L]]
        }
        return(out)
    }

    paths <- tar_eplus_files__validate_epw(
        epw,
        dedup = !allow_multiple,
        call = call
    )
    if (!allow_multiple) {
        if (length(paths) != 1L) {
            eplustar__abort(
                "Expected a single {.val .epw} file, not {length(paths)}.",
                class = "eplustar_invalid_epw",
                call = call
            )
        }
        return(paths[[1L]])
    }

    paths
}

# Pack simulation manifest_path (pinned at index 1L) with sorted existing output
# files and optional job_files/ snapshots for targets format = "file" tracking
tar_eplus_files__pack_manifest <- function(
    manifest_path,
    out_files,
    out_dir,
    snapshot = FALSE
) {
    manifest_rel <- eplustar__to_relative_wd(manifest_path)

    if (isTRUE(snapshot)) {
        snap_dir <- file.path(out_dir, "job_files")
        if (dir.exists(snap_dir)) {
            snap_files <- list.files(
                snap_dir,
                recursive = TRUE,
                full.names = TRUE
            )
            out_files <- c(out_files, snap_files)
        }
    }

    existing <- character(0L)
    if (length(out_files)) {
        keep <- !is.na(out_files) &
            nzchar(out_files) &
            file.exists(out_files) &
            !dir.exists(out_files)
        if (any(keep)) {
            existing <- sort(unique(eplustar__to_relative_wd(out_files[keep])))
        }
    }

    eplustar__dedup_paths(c(manifest_rel, existing))
}

# Validate a simulation target's tracked file vector and return its single
# job.json manifest path before delegating to the engine's read_job() seam
tar_eplus_files__resolve_manifest <- function(job, call = rlang::caller_env()) {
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

    is_manifest <- grepl("(^|[/\\\\])job\\.json$", job, ignore.case = TRUE)
    manifests <- job[is_manifest]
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

    if (!is_manifest[[1L]]) {
        eplustar__abort(
            "Expected the first element of {.arg job} to be a saved {.file job.json} manifest, got {.path {job[[1L]]}}.",
            class = "eplustar_invalid_job",
            call = call
        )
    }

    manifest <- job[[1L]]
    eplustar__assert_existing_files(manifest, call = call)
    manifest
}

# Extract and validate one or more primary .idf/.imf paths (preserving order
# and intentional duplicates for multi-weather group_job() pairings)
tar_eplus_run__multi_idf_paths <- function(idfs, call = rlang::caller_env()) {
    flat <- if (is.list(idfs)) {
        unlist(idfs, use.names = FALSE)
    } else {
        idfs
    }

    if (
        !checkmate::test_character(
            flat,
            any.missing = FALSE,
            min.len = 1L,
            min.chars = 1L
        )
    ) {
        eplustar__abort(
            "{.arg idfs} must be a non-empty character vector (or list of vectors) of tracked model file paths.",
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    split_files <- eplustar__split_idf_files(flat)
    primary <- eplustar__normalize_slashes(split_files$idf)
    if (!length(primary)) {
        eplustar__abort(
            "No primary {.val .idf} or {.val .imf} file found in {.arg idfs}.",
            class = "eplustar_invalid_idf",
            call = call
        )
    }

    eplustar__assert_existing_files(primary, call = call)
    primary
}

# Validate EPW input for single, group, or parametric simulation targets
tar_eplus_run__resolve_epw <- function(
    epw,
    allow_multiple = FALSE,
    allow_list = FALSE,
    call = rlang::caller_env()
) {
    if (is.null(epw)) {
        return(NULL)
    }

    if (is.list(epw)) {
        if (!allow_list) {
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
                out[[i]] <- NULL
            } else {
                v <- eplustar__validate_epw_files(el, dedup = TRUE, call = call)
                if (length(v) != 1L) {
                    eplustar__abort(
                        "Each non-{.code NULL} element of {.arg epw} must resolve to a single {.val .epw} file.",
                        class = "eplustar_invalid_epw",
                        call = call
                    )
                }
                out[[i]] <- v[[1L]]
            }
        }
        return(out)
    }

    paths <- eplustar__validate_epw_files(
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

# Validate output profile before preparing directories or launching EnergyPlus;
# require "err" in custom profiles so Fatal/Severe diagnostics stay verifiable
tar_eplus_run__assert_output <- function(output, call = rlang::caller_env()) {
    if (
        !checkmate::test_character(
            output,
            any.missing = FALSE,
            min.len = 1L,
            min.chars = 1L
        )
    ) {
        eplustar__abort(
            "{.arg output} must be a non-empty character profile name or vector of output types.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    presets <- c("default", "minimal", "bare")
    low <- tolower(trimws(output))
    if (length(low) == 1L && low %in% presets) {
        return(output)
    }

    if (!("err" %in% low)) {
        eplustar__abort(
            "Custom {.arg output} profiles must include {.val err} so simulation error gates and diagnostics remain verifiable.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    output
}

# Execute expr with EPLUSR_EPLUS_VERSIONS temporarily pinned to a single exact
# scalar version (restoring previous state on exit without mutating global cache)
tar_eplus_run__with_pinned_version <- function(ver_chr, expr) {
    if (is.null(ver_chr)) {
        return(force(expr))
    }

    old <- Sys.getenv("EPLUSR_EPLUS_VERSIONS", unset = NA_character_)
    on.exit(
        {
            if (is.na(old)) {
                Sys.unsetenv("EPLUSR_EPLUS_VERSIONS")
            } else {
                Sys.setenv(EPLUSR_EPLUS_VERSIONS = old)
            }
        },
        add = TRUE
    )
    Sys.setenv(EPLUSR_EPLUS_VERSIONS = ver_chr)
    force(expr)
}

# Verify that every scalar EnergyPlus version required by a job is permitted
# by active EPLUSR_EPLUS_VERSIONS / EPLUSR_STRICT rules and matches explicit eplus
tar_eplus_run__verify_eplus_version <- function(
    job,
    eplus = NULL,
    call = rlang::caller_env()
) {
    ver_chr <- if (is.function(job$version)) {
        unique(as.character(job$version()))
    } else {
        character(0L)
    }

    resolve_cfg <- function(v) {
        cfg <- suppressWarnings(eplusr::eplus_config(v))
        if (!length(cfg) || is.null(cfg$version)) {
            eplustar__abort(
                c(
                    "EnergyPlus {.val {as.character(v)}} is not available in the active environment.",
                    "i" = "Run {.fn eplusr::sync_eplus} or install the required EnergyPlus version."
                ),
                class = "eplustar_eplus_missing",
                call = call
            )
        }
        cfg
    }

    if (!is.null(eplus)) {
        valid_scalar <- length(eplus) == 1L &&
            isTRUE(tryCatch(
                eplusr::is_eplus_ver(eplus),
                error = function(e) FALSE
            ))
        if (!valid_scalar) {
            eplustar__abort(
                "{.arg eplus} must be {.code NULL} or a single valid EnergyPlus version.",
                class = "eplustar_invalid_arg",
                call = call
            )
        }

        cfg <- resolve_cfg(eplus)
        target_mm <- cfg$version[, 1L:2L]
        for (vc in ver_chr) {
            mv <- numeric_version(vc)
            if (mv[, 1L:2L] != target_mm) {
                eplustar__abort(
                    "Model version {.val {vc}} does not match requested EnergyPlus version {.val {as.character(cfg$version)}}.",
                    class = "eplustar_version_mismatch",
                    call = call
                )
            }
        }
        return(as.character(cfg$version))
    }

    # Resolve each unique scalar model version via eplus_config() so allowlist
    # and strict mode apply without binding the full .eplus-version file
    for (vc in ver_chr) {
        resolve_cfg(vc)
    }
    NULL
}

# Create a clean isolated simulation output directory (safely guarding inputs)
tar_eplus_run__prepare_dir <- function(
    out_dir,
    input_paths,
    call = rlang::caller_env()
) {
    if (dir.exists(out_dir)) {
        out_prefix <- paste0(
            sub(
                "/+$",
                "",
                normalizePath(out_dir, winslash = "/", mustWork = TRUE)
            ),
            "/"
        )
        in_norm <- normalizePath(input_paths, winslash = "/", mustWork = FALSE)
        if (!any(startsWith(in_norm, out_prefix))) {
            unlink(out_dir, recursive = TRUE, force = TRUE, expand = FALSE)
        }
    }

    if (!dir.exists(out_dir)) {
        dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
    }
    if (!dir.exists(out_dir)) {
        eplustar__abort(
            "Failed to create simulation output directory {.path {out_dir}}.",
            class = "eplustar_io_error",
            call = call
        )
    }

    invisible(out_dir)
}

# Extract per-case ErrFile list uniformly from EplusJob / Group / ParametricJob
tar_eplus_run__collect_err_list <- function(job) {
    errs <- suppressWarnings(tryCatch(
        job$errors(info = FALSE),
        error = function(e) NULL
    ))
    if (is.null(errs)) {
        return(list())
    }
    if (inherits(errs, "data.frame")) {
        nm <- tools::file_path_sans_ext(basename(job$path("idf")))
        out <- list(errs)
        names(out) <- nm
        return(out)
    }
    errs
}

# Format deduplicated "Inspect <path>" informational bullets for error messages
tar_eplus_run__inspect_bullets <- function(err_paths) {
    if (!length(err_paths)) {
        return(character(0L))
    }
    rlang::set_names(
        sprintf("Inspect {.path %s}", err_paths),
        rep("i", length(err_paths))
    )
}

# Enforce non-zero exit / Fatal failure semantics and optional strict_severe gate
# while keeping .err files intact on disk for post-mortem inspection
tar_eplus_run__check_status <- function(
    job,
    strict_severe,
    branch_name,
    call = rlang::caller_env()
) {
    st <- job$status()
    err_list <- tar_eplus_run__collect_err_list(job)
    n_err <- length(err_list)

    err_paths <- character(n_err)
    is_fatal <- logical(n_err)
    severe_counts <- integer(n_err)

    case_names <- names(err_list)
    if (is.null(case_names)) {
        case_names <- paste0("case_", seq_len(n_err))
    }

    for (i in seq_len(n_err)) {
        ef <- err_list[[i]]
        ep <- attr(ef, "path")
        if (is.character(ep) && length(ep) == 1L && nzchar(ep)) {
            err_paths[[i]] <- eplustar__to_relative_wd(ep)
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

    err_paths <- unique(err_paths[nzchar(err_paths)])
    fatal_cases <- unique(case_names[is_fatal])
    sev_idx <- which(severe_counts > 0L)

    failed_status <- !isTRUE(st$successful) || isTRUE(st$terminated)
    if (!failed_status && is.data.frame(st$job_status) && nrow(st$job_status)) {
        ex <- st$job_status$exit_status
        failed_status <- any(is.na(ex) | ex != 0L)
    }

    if (failed_status || length(fatal_cases)) {
        case_bullet <- if (length(fatal_cases)) {
            c(
                "x" = sprintf(
                    "Failed case(s): %s",
                    paste(fatal_cases, collapse = ", ")
                )
            )
        } else {
            character(0L)
        }
        eplustar__abort(
            c(
                "EnergyPlus simulation failed for target {.val {branch_name}}.",
                case_bullet,
                tar_eplus_run__inspect_bullets(err_paths)
            ),
            class = "eplustar_sim_failed",
            call = call
        )
    }

    if (isTRUE(strict_severe) && length(sev_idx)) {
        sev_bullets <- rlang::set_names(
            sprintf(
                "Case {.val %s}: %d Severe error(s)",
                case_names[sev_idx],
                severe_counts[sev_idx]
            ),
            rep("x", length(sev_idx))
        )
        eplustar__abort(
            c(
                "EnergyPlus simulation reported Severe errors with {.code strict_severe = TRUE} for target {.val {branch_name}}:",
                sev_bullets,
                tar_eplus_run__inspect_bullets(err_paths)
            ),
            class = "eplustar_sim_severe",
            call = call
        )
    }

    invisible(NULL)
}

# Save portable job.json manifest and return c(manifest_path, output_files...)
tar_eplus_run__save_and_collect <- function(
    job,
    out_dir,
    hash,
    snapshot,
    call = rlang::caller_env()
) {
    manifest_path <- file.path(out_dir, "job.json")
    eplusr::save_job(
        x = job,
        path = manifest_path,
        overwrite = TRUE,
        relative = TRUE,
        hash = hash,
        snapshot = snapshot,
        root = getwd()
    )

    manifest_rel <- eplustar__to_relative_wd(manifest_path)

    out_files <- unlist(
        job$list_files(simplify = TRUE, full = TRUE),
        use.names = FALSE
    )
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

# Shared post-run validation and manifest collection for all simulation jobs
tar_eplus_run__finalize <- function(
    job,
    out_dir,
    strict_severe,
    branch_name,
    hash,
    snapshot,
    call = rlang::caller_env()
) {
    tar_eplus_run__check_status(
        job = job,
        strict_severe = strict_severe,
        branch_name = branch_name,
        call = call
    )

    tar_eplus_run__save_and_collect(
        job = job,
        out_dir = out_dir,
        hash = hash,
        snapshot = snapshot,
        call = call
    )
}

# Runtime execution body for tar_eplus_run()
tar_eplus_run__single <- function(
    idf,
    epw,
    dir,
    output,
    eplus,
    backend,
    hash,
    snapshot,
    strict_severe,
    copy_external,
    target_name
) {
    output <- tar_eplus_run__assert_output(output)
    dir_clean <- eplustar__normalize_dir(dir)
    idf_path <- eplustar__single_idf_path(idf)
    epw_path <- tar_eplus_run__resolve_epw(
        epw,
        allow_multiple = FALSE,
        allow_list = FALSE
    )

    job <- eplusr::eplus_job(idf_path, epw_path)
    pinned_ver <- tar_eplus_run__verify_eplus_version(job, eplus = eplus)

    branch_name <- targets::tar_name(default = target_name)
    out_dir <- file.path(dir_clean, branch_name)
    tar_eplus_run__prepare_dir(out_dir, c(idf_path, epw_path))

    tar_eplus_run__with_pinned_version(
        pinned_ver,
        job$run(
            dir = out_dir,
            wait = TRUE,
            echo = FALSE,
            copy_external = copy_external,
            backend = backend,
            output = output
        )
    )

    tar_eplus_run__finalize(
        job = job,
        out_dir = out_dir,
        strict_severe = strict_severe,
        branch_name = branch_name,
        hash = hash,
        snapshot = snapshot
    )
}

# Runtime execution body for tar_eplus_group()
tar_eplus_run__group <- function(
    idfs,
    epws,
    dir,
    output,
    backend,
    hash,
    snapshot,
    strict_severe,
    copy_external,
    target_name
) {
    output <- tar_eplus_run__assert_output(output)
    dir_clean <- eplustar__normalize_dir(dir)
    idf_paths <- tar_eplus_run__multi_idf_paths(idfs)
    epw_paths <- tar_eplus_run__resolve_epw(
        epws,
        allow_multiple = TRUE,
        allow_list = TRUE
    )

    grp <- eplusr::group_job(idf_paths, epw_paths)

    branch_name <- targets::tar_name(default = target_name)
    out_dir <- file.path(dir_clean, branch_name)
    epw_flat <- unlist(epw_paths, use.names = FALSE)
    tar_eplus_run__prepare_dir(out_dir, c(idf_paths, epw_flat))

    grp$run(
        dir = out_dir,
        wait = TRUE,
        echo = FALSE,
        copy_external = copy_external,
        separate = TRUE,
        backend = backend,
        output = output
    )

    tar_eplus_run__finalize(
        job = grp,
        out_dir = out_dir,
        strict_severe = strict_severe,
        branch_name = branch_name,
        hash = hash,
        snapshot = snapshot
    )
}

# Runtime execution body for tar_eplus_param()
tar_eplus_run__param <- function(
    idf,
    epw,
    measure,
    args,
    param,
    case_names,
    weather_names,
    dir,
    output,
    backend,
    hash,
    snapshot,
    strict_severe,
    copy_external,
    target_name
) {
    if (!is.null(measure) && !is.null(param)) {
        eplustar__abort(
            "Specify either {.arg measure} or {.arg param} in {.fn tar_eplus_param}, not both.",
            class = "eplustar_invalid_arg"
        )
    }
    if (!is.null(measure) && !checkmate::test_function(measure)) {
        eplustar__abort(
            "{.arg measure} must be {.code NULL} or a function taking an {.cls Idf} object and parameters.",
            class = "eplustar_invalid_arg"
        )
    }
    if (!is.list(args)) {
        eplustar__abort(
            "{.arg args} must be a list of arguments forwarded to {.code ParametricJob$apply_measure()}.",
            class = "eplustar_invalid_arg"
        )
    }
    if (!is.null(param) && !checkmate::test_function(param)) {
        eplustar__abort(
            "{.arg param} must be {.code NULL} or a function taking a {.cls ParametricJob} object.",
            class = "eplustar_invalid_arg"
        )
    }

    output <- tar_eplus_run__assert_output(output)
    dir_clean <- eplustar__normalize_dir(dir)
    idf_path <- eplustar__single_idf_path(idf)
    epw_paths <- tar_eplus_run__resolve_epw(
        epw,
        allow_multiple = TRUE,
        allow_list = TRUE
    )

    pj <- eplusr::param_job(idf_path, epw_paths)
    tar_eplus_run__verify_eplus_version(pj, eplus = NULL)

    branch_name <- targets::tar_name(default = target_name)
    out_dir <- file.path(dir_clean, branch_name)
    epw_flat <- unlist(epw_paths, use.names = FALSE)
    tar_eplus_run__prepare_dir(out_dir, c(idf_path, epw_flat))

    if (!is.null(weather_names)) {
        pj$weathers(names = weather_names)
    }

    if (!is.null(measure)) {
        call_args <- c(list(measure), args)
        if (!is.null(case_names) && !(".names" %in% names(call_args))) {
            call_args$.names <- case_names
        }
        do.call(pj$apply_measure, call_args)
    } else if (!is.null(param)) {
        param(pj)
        if (!is.null(case_names)) {
            pj$models(names = case_names)
        }
    }

    pj$run(
        dir = out_dir,
        wait = TRUE,
        echo = FALSE,
        copy_external = copy_external,
        separate = TRUE,
        backend = backend,
        output = output
    )

    tar_eplus_run__finalize(
        job = pj,
        out_dir = out_dir,
        strict_severe = strict_severe,
        branch_name = branch_name,
        hash = hash,
        snapshot = snapshot
    )
}

# Shared Targetopia builder for simulation target factories
tar_eplus_run__build_target <- function(
    name,
    runner_expr,
    exprs,
    hash,
    snapshot,
    strict_severe,
    copy_external,
    pattern_sub,
    tidy_eval,
    dots,
    call = rlang::caller_env()
) {
    checkmate::assert_flag(hash)
    checkmate::assert_flag(snapshot)
    checkmate::assert_flag(strict_severe)
    checkmate::assert_flag(copy_external)
    checkmate::assert_flag(tidy_eval)
    eplustar__assert_no_format_override(dots, call = call)

    envir <- targets::tar_option_get("envir")
    eval_exprs <- eplustar__tidy_eval_list(
        exprs,
        envir = envir,
        tidy_eval = tidy_eval
    )
    pattern_expr <- eplustar__eval_pattern(
        pattern_sub,
        envir = envir,
        tidy_eval = tidy_eval
    )

    # Preserve user symbols (idf, epw, eplus, backend, measure, param, args)
    # directly in the command AST so targets tracks code and upstream edits
    command <- as.expression(rlang::call2(
        runner_expr,
        !!!eval_exprs,
        hash = hash,
        snapshot = snapshot,
        strict_severe = strict_severe,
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

#' Run a Single EnergyPlus Simulation Target
#'
#' Targetopia factory mirroring [eplusr::eplus_job()]. Executes a single
#' EnergyPlus simulation inside an isolated directory (`dir/<branch_name>/`),
#' verifies the model's scalar EnergyPlus version against active
#' `EPLUSR_EPLUS_VERSIONS` / `EPLUSR_STRICT` rules, checks for non-zero exit
#' status or Fatal (and optionally Severe) errors while preserving `.err` files
#' on disk, saves a portable `job.json` manifest via [eplusr::save_job()], and
#' returns `c(manifest_path, output_files...)` under `format = "file"`.
#'
#' Because every output file and `job.json` (fixed at index `1L`) are tracked by
#' `targets`, deleting or modifying any `.sql`, `.err`, or `job.json` file on
#' disk automatically triggers self-healing on the next `targets::tar_make()`,
#' while the saved `job.json` remains independently verifiable outside
#' `_targets/` via `eplusr::read_job(job[1L], verify = "error")`.
#'
#' @param name Symbol or character scalar giving the target name.
#' @param idf Expression evaluating to an upstream tracked model file vector
#'   (from [tar_eplus_idf()], [tar_eplus_modify()], [tar_eplus_transition()], or
#'   a literal `.idf`/`.imf` path).
#' @param epw Expression evaluating to `NULL` (design-day-only simulation) or a
#'   tracked `.epw` weather file path. Defaults to `NULL`.
#' @param dir Expression evaluating to the base output directory where isolated
#'   `dir/<branch_name>/` simulation folders are written. Defaults to
#'   `"data/sim"`.
#' @param output Expression evaluating to the `eplusr` simulation output profile
#'   (`"minimal"`, `"bare"`, `"default"`, or a custom character vector of output
#'   types including `"err"`). Defaults to `"minimal"`.
#' @param eplus Optional expression evaluating to a single EnergyPlus version
#'   (character, numeric, or [base::numeric_version]) to pin and verify against
#'   the model and active allowlist without mutating global session state.
#'   Defaults to `NULL` (uses the model's own scalar version).
#' @param backend Expression forwarded to `EplusJob$run(backend = ...)` (such as
#'   `"cli"`, `"api"`, a callback `function(api, state)`, or an inline / target
#'   `eplusr::eplus_plugin()` call). Preserved in the command AST so `targets`
#'   tracks R controller edits. Defaults to `"cli"`.
#' @param hash Logical scalar passed to [eplusr::save_job()]. Defaults to
#'   `TRUE`.
#' @param snapshot Logical scalar passed to [eplusr::save_job()]. Defaults to
#'   `FALSE` because upstream models are already tracked by `targets`.
#' @param strict_severe Logical scalar. When `TRUE`, escalates EnergyPlus Severe
#'   errors into target failures while keeping `.err` files on disk. Defaults to
#'   `FALSE`.
#' @param copy_external Logical scalar passed to `EplusJob$run()`. Defaults to
#'   `TRUE` so external dependencies referenced by the `.idf` are available in
#'   the isolated simulation directory.
#' @param pattern Optional dynamic branching pattern expression (e.g.,
#'   `map(...)`), evaluated with `targets` tidy evaluation.
#' @param tidy_eval Logical scalar indicating whether to apply tidy evaluation
#'   to target arguments and `pattern`. Defaults to
#'   `targets::tar_option_get("tidy_eval")`.
#' @param ... Additional arguments passed to [targets::tar_target_raw()] (except
#'   `format`, which is fixed to `"file"`).
#'
#' @return A `tar_target` object whose value is a character vector of tracked
#'   paths (`format = "file"`) with `job.json` at index `1L` followed by sorted
#'   simulation output files.
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_idf(seed_idf, "data-raw/office.idf"),
#'     tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
#'     tar_eplus_run(sim_base, seed_idf, weather_epw)
#' )
#' }
#'
#' @export
tar_eplus_run <- function(
    name,
    idf,
    epw = NULL,
    dir = "data/sim",
    output = "minimal",
    eplus = NULL,
    backend = "cli",
    hash = TRUE,
    snapshot = FALSE,
    strict_severe = FALSE,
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

    tar_eplus_run__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_run__single
        ),
        exprs = list(
            idf = substitute(idf),
            epw = substitute(epw),
            dir = substitute(dir),
            output = substitute(output),
            eplus = substitute(eplus),
            backend = substitute(backend)
        ),
        hash = hash,
        snapshot = snapshot,
        strict_severe = strict_severe,
        copy_external = copy_external,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        dots = list(...)
    )
}

#' Run a Grouped Batch of EnergyPlus Simulations
#'
#' Targetopia factory mirroring [eplusr::group_job()]. Executes multiple
#' independent or cross-version `.idf`/`.imf` models in one isolated directory
#' (`dir/<branch_name>/`), enforces failure and optional `strict_severe` gates,
#' saves a portable `job.json` manifest, and returns
#' `c(manifest_path, output_files...)` under `format = "file"`.
#'
#' @inheritParams tar_eplus_run
#' @param idfs Expression evaluating to a character vector (or list of vectors)
#'   of upstream tracked model file vectors. External dependency files are
#'   automatically stripped so only primary `.idf`/`.imf` files are passed to
#'   [eplusr::group_job()].
#' @param epws Expression evaluating to `NULL` (design-day-only), a single `.epw`
#'   file (broadcast across all models), a character vector of `.epw` paths, or
#'   a list mixing `.epw` paths and `NULL`. Defaults to `NULL`.
#'
#' @return A `tar_target` object whose value is a character vector of tracked
#'   paths (`format = "file"`) with `job.json` at index `1L` followed by sorted
#'   simulation output files.
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_idf(proto_idfs, c("data-raw/a.idf", "data-raw/b.idf")),
#'     tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
#'     tar_eplus_group(sim_group, proto_idfs, weather_epw)
#' )
#' }
#'
#' @export
tar_eplus_group <- function(
    name,
    idfs,
    epws = NULL,
    dir = "data/sim",
    output = "minimal",
    backend = "cli",
    hash = TRUE,
    snapshot = FALSE,
    strict_severe = FALSE,
    copy_external = TRUE,
    pattern = NULL,
    tidy_eval = targets::tar_option_get("tidy_eval"),
    ...
) {
    name <- eplustar__validate_target_name(substitute(name))
    if (missing(idfs)) {
        eplustar__abort(
            "{.arg idfs} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_run__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_run__group
        ),
        exprs = list(
            idfs = substitute(idfs),
            epws = substitute(epws),
            dir = substitute(dir),
            output = substitute(output),
            backend = substitute(backend)
        ),
        hash = hash,
        snapshot = snapshot,
        strict_severe = strict_severe,
        copy_external = copy_external,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        dots = list(...)
    )
}

#' Run a Parametric EnergyPlus Sweep Target
#'
#' Targetopia factory mirroring [eplusr::param_job()]. Applies either a measure
#' function (`measure` + `args` via `ParametricJob$apply_measure()`) or a
#' parameter setup function (`param` calling `ParametricJob$param()`) across one
#' or more weather files, executes the sweep inside an isolated directory
#' (`dir/<branch_name>/`), saves a portable `job.json` manifest (with
#' `snapshot = TRUE` by default because case models are generated dynamically),
#' and returns `c(manifest_path, output_files...)` under `format = "file"`.
#'
#' @inheritParams tar_eplus_run
#' @param epw Expression evaluating to `NULL` (design-day-only), a single `.epw`
#'   file, or a vector/list of `.epw` files for multi-weather Cartesian sweeps.
#'   Defaults to `NULL`.
#' @param measure Optional expression evaluating to a measure function
#'   `function(idf, ...)` forwarded to `ParametricJob$apply_measure()`. Preserved
#'   in the command AST so `targets` tracks edits to measure definitions.
#'   Mutually exclusive with `param`.
#' @param args Expression evaluating to a list of additional arguments forwarded
#'   to `ParametricJob$apply_measure()`. Defaults to `list()`.
#' @param param Optional expression evaluating to a function `function(pj)` that
#'   configures parameters on the `ParametricJob` via `pj$param(...)`. Mutually
#'   exclusive with `measure`.
#' @param case_names Optional expression evaluating to model case names (passed
#'   as `.names` to `$apply_measure()` or to `pj$models(names = ...)`).
#' @param weather_names Optional expression evaluating to weather case names
#'   passed to `pj$weathers(names = ...)`.
#' @param snapshot Logical scalar passed to [eplusr::save_job()]. Defaults to
#'   `TRUE` so dynamically generated parametric models are snapshotted alongside
#'   `job.json` and tracked by `targets`.
#'
#' @return A `tar_target` object whose value is a character vector of tracked
#'   paths (`format = "file"`) with `job.json` at index `1L` followed by sorted
#'   simulation output and snapshot files.
#'
#' @examples
#' \dontrun{
#' # Inside _targets.R:
#' list(
#'     tar_eplus_idf(seed_idf, "data-raw/office.idf"),
#'     tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
#'     tar_eplus_param(
#'         sim_sweep,
#'         seed_idf,
#'         weather_epw,
#'         measure = set_lpd,
#'         args = list(lpd = c(6, 9, 12)),
#'         output = "bare"
#'     )
#' )
#' }
#'
#' @export
tar_eplus_param <- function(
    name,
    idf,
    epw = NULL,
    measure = NULL,
    args = list(),
    param = NULL,
    case_names = NULL,
    weather_names = NULL,
    dir = "data/sim",
    output = "minimal",
    backend = "cli",
    hash = TRUE,
    snapshot = TRUE,
    strict_severe = FALSE,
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

    tar_eplus_run__build_target(
        name = name,
        runner_expr = rlang::expr(
            asNamespace("eplustar")$tar_eplus_run__param
        ),
        exprs = list(
            idf = substitute(idf),
            epw = substitute(epw),
            measure = substitute(measure),
            args = substitute(args),
            param = substitute(param),
            case_names = substitute(case_names),
            weather_names = substitute(weather_names),
            dir = substitute(dir),
            output = substitute(output),
            backend = substitute(backend)
        ),
        hash = hash,
        snapshot = snapshot,
        strict_severe = strict_severe,
        copy_external = copy_external,
        pattern_sub = substitute(pattern),
        tidy_eval = tidy_eval,
        dots = list(...)
    )
}

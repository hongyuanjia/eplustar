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

# Validate parametric configuration arguments before touching files or directories
tar_eplus_run__assert_param_args <- function(
    measure,
    args,
    param,
    call = rlang::caller_env()
) {
    if (!is.null(measure) && !is.null(param)) {
        eplustar__abort(
            "Specify either {.arg measure} or {.arg param} in {.fn tar_eplus_param}, not both.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }
    if (!is.null(measure) && !checkmate::test_function(measure)) {
        eplustar__abort(
            "{.arg measure} must be {.code NULL} or a function taking an {.cls Idf} object and parameters.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }
    if (!is.list(args)) {
        eplustar__abort(
            "{.arg args} must be a list of arguments forwarded to {.code ParametricJob$apply_measure()}.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }
    if (!is.null(param) && !checkmate::test_function(param)) {
        eplustar__abort(
            "{.arg param} must be {.code NULL} or a function taking a {.cls ParametricJob} object.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    invisible(NULL)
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
    idf_paths,
    eplus = NULL,
    engine = tar_eplus_engine__current(),
    call = rlang::caller_env()
) {
    ver_chr <- engine$job_versions(job, idf_paths)

    resolve_cfg <- function(v) {
        cfg <- engine$eplus_config(v)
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
        target_mm <- cfg$version[1L, 1L:2L]
        for (vc in ver_chr) {
            mv <- numeric_version(vc)
            if (mv[1L, 1L:2L] != target_mm) {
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
    diag <- tar_eplus_diagnostics__summarize(job)

    failed_status <- !isTRUE(st$successful) || isTRUE(st$terminated)
    if (!failed_status && is.data.frame(st$job_status) && nrow(st$job_status)) {
        ex <- st$job_status$exit_status
        failed_status <- any(is.na(ex) | ex != 0L)
    }

    if (failed_status || length(diag$fatal_cases)) {
        case_bullet <- if (length(diag$fatal_cases)) {
            c(
                "x" = sprintf(
                    "Failed case(s): %s",
                    paste(diag$fatal_cases, collapse = ", ")
                )
            )
        } else {
            character(0L)
        }
        eplustar__abort(
            c(
                "EnergyPlus simulation failed for target {.val {branch_name}}.",
                case_bullet,
                tar_eplus_run__inspect_bullets(diag$err_paths)
            ),
            class = "eplustar_sim_failed",
            call = call
        )
    }

    # Fail closed if the simulation reported success yet .err diagnostics could
    # not be read, preventing silent bypass of Fatal/Severe verification gates
    if (!is.null(diag$read_error)) {
        eplustar__abort(
            c(
                "Failed to read EnergyPlus diagnostics for target {.val {branch_name}}.",
                "x" = conditionMessage(diag$read_error)
            ),
            class = "eplustar_sim_failed",
            call = call
        )
    }

    sev_idx <- which(diag$severe_counts > 0L)
    if (isTRUE(strict_severe) && length(sev_idx)) {
        sev_bullets <- rlang::set_names(
            sprintf(
                "Case {.val %s}: %d Severe error(s)",
                diag$case_names[sev_idx],
                diag$severe_counts[sev_idx]
            ),
            rep("x", length(sev_idx))
        )
        eplustar__abort(
            c(
                "EnergyPlus simulation reported Severe errors with {.code strict_severe = TRUE} for target {.val {branch_name}}:",
                sev_bullets,
                tar_eplus_run__inspect_bullets(diag$err_paths)
            ),
            class = "eplustar_sim_severe",
            call = call
        )
    }

    invisible(NULL)
}

# Configure parametric job weather names, measure, or param callback before run
tar_eplus_run__configure_param <- function(
    job,
    measure,
    args,
    param,
    case_names,
    weather_names
) {
    if (!is.null(weather_names)) {
        job$weathers(names = weather_names)
    }

    if (!is.null(measure)) {
        call_args <- c(list(measure), args)
        if (!is.null(case_names) && !(".names" %in% names(call_args))) {
            call_args$.names <- case_names
        }
        do.call(job$apply_measure, call_args)
    } else if (!is.null(param)) {
        param(job)
        if (!is.null(case_names)) {
            job$models(names = case_names)
        }
    }

    invisible(job)
}

# Resolve per-mode input, job-creation, and directory-isolation policy
tar_eplus_run__mode_spec <- function(mode) {
    switch(
        mode,
        single = list(
            multi_idf = FALSE,
            multi_epw = FALSE,
            separate = FALSE,
            constructor = "eplus_job"
        ),
        group = list(
            multi_idf = TRUE,
            multi_epw = TRUE,
            separate = TRUE,
            constructor = "group_job"
        ),
        param = list(
            multi_idf = FALSE,
            multi_epw = TRUE,
            separate = TRUE,
            constructor = "param_job"
        )
    )
}

# Unified simulation lifecycle orchestrator shared by tar_eplus_run(),
# tar_eplus_group(), and tar_eplus_param() behind the eplusr engine seam
tar_eplus_run__execute <- function(
    mode = c("single", "group", "param"),
    idf,
    epw = NULL,
    dir = "data/sim",
    output = "minimal",
    eplus = NULL,
    backend = "cli",
    measure = NULL,
    args = list(),
    param = NULL,
    case_names = NULL,
    weather_names = NULL,
    hash = TRUE,
    snapshot = FALSE,
    strict_severe = FALSE,
    copy_external = TRUE,
    target_name
) {
    mode <- match.arg(mode)
    spec <- tar_eplus_run__mode_spec(mode)

    # 1. Validate runtime options and resolve tracked IDF/EPW inputs before touching disk
    if (identical(mode, "param")) {
        tar_eplus_run__assert_param_args(
            measure = measure,
            args = args,
            param = param
        )
    }

    output <- tar_eplus_run__assert_output(output)
    dir_clean <- eplustar__normalize_dir(dir)

    idf_paths <- if (spec$multi_idf) {
        tar_eplus_files__multi_idf(idf)
    } else {
        tar_eplus_files__single_idf(idf)
    }
    epw_paths <- tar_eplus_files__resolve_epw(
        epw,
        allow_multiple = spec$multi_epw
    )

    # 2. Instantiate the job via the engine seam and enforce EnergyPlus version rules
    engine <- tar_eplus_engine__current()
    job <- engine[[spec$constructor]](idf_paths, epw_paths)

    pinned_ver <- tar_eplus_run__verify_eplus_version(
        job = job,
        idf_paths = idf_paths,
        eplus = eplus,
        engine = engine
    )

    # 3. Prepare the isolated output directory, protecting all active input files
    #    (primary models, external dependencies such as CSVs, and weather files)
    branch_name <- targets::tar_name(default = target_name)
    out_dir <- file.path(dir_clean, branch_name)
    protected_inputs <- c(
        tar_eplus_files__all_paths(idf),
        tar_eplus_files__all_paths(epw_paths)
    )
    tar_eplus_run__prepare_dir(out_dir, protected_inputs)

    if (identical(mode, "param")) {
        tar_eplus_run__configure_param(
            job = job,
            measure = measure,
            args = args,
            param = param,
            case_names = case_names,
            weather_names = weather_names
        )
    }

    # 4. Run the simulation with transient scalar EPLUSR_EPLUS_VERSIONS pinning
    run_args <- list(
        dir = out_dir,
        wait = TRUE,
        echo = FALSE,
        copy_external = copy_external,
        backend = backend,
        output = output
    )
    if (spec$separate) {
        run_args$separate <- TRUE
    }

    tar_eplus_run__with_pinned_version(
        pinned_ver,
        do.call(job$run, run_args)
    )

    # 5. Gate simulation status/diagnostics (preserving .err on failure) and pack manifest
    tar_eplus_run__check_status(
        job = job,
        strict_severe = strict_severe,
        branch_name = branch_name
    )

    manifest_path <- file.path(out_dir, "job.json")
    engine$save_job(
        job = job,
        path = manifest_path,
        hash = hash,
        snapshot = snapshot,
        root = getwd()
    )

    out_files <- unlist(
        job$list_files(simplify = TRUE, full = TRUE),
        use.names = FALSE
    )
    tar_eplus_files__pack_manifest(
        manifest_path = manifest_path,
        out_files = out_files,
        out_dir = out_dir,
        snapshot = snapshot
    )
}

# Validate common simulation flags and build a file-tracked simulation target
tar_eplus_run__build_target <- function(
    name_sub,
    mode,
    exprs,
    hash,
    snapshot,
    strict_severe,
    copy_external,
    pattern_sub,
    tidy_eval,
    extra_args,
    call = rlang::caller_env()
) {
    checkmate::assert_flag(hash)
    checkmate::assert_flag(snapshot)
    checkmate::assert_flag(strict_severe)
    checkmate::assert_flag(copy_external)

    tar_eplus_target__build(
        name_sub = name_sub,
        runner_name = "tar_eplus_run__execute",
        exprs = exprs,
        literals = list(
            mode = mode,
            hash = hash,
            snapshot = snapshot,
            strict_severe = strict_severe,
            copy_external = copy_external
        ),
        pattern_sub = pattern_sub,
        fixed_format = "file",
        tidy_eval = tidy_eval,
        extra_args = extra_args,
        include_target_name = TRUE,
        call = call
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
#'   reserved arguments `name`, `command`, `pattern`, and `format`, which is
#'   fixed to `"file"`).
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
    if (missing(idf)) {
        eplustar__abort(
            "{.arg idf} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_run__build_target(
        name_sub = substitute(name),
        mode = "single",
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
        extra_args = tar_eplus_target__capture_dots(...)
    )
}

#' Run a Grouped Batch of EnergyPlus Simulations
#'
#' Targetopia factory mirroring [eplusr::group_job()]. Executes multiple
#' independent or cross-version `.idf`/`.imf` models in one isolated directory
#' (`dir/<branch_name>/`), verifies every model's EnergyPlus version against
#' active `EPLUSR_EPLUS_VERSIONS` / `EPLUSR_STRICT` rules, enforces failure and
#' optional `strict_severe` gates, saves a portable `job.json` manifest, and
#' returns `c(manifest_path, output_files...)` under `format = "file"`.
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
    if (missing(idfs)) {
        eplustar__abort(
            "{.arg idfs} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_run__build_target(
        name_sub = substitute(name),
        mode = "group",
        exprs = list(
            idf = substitute(idfs),
            epw = substitute(epws),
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
        extra_args = tar_eplus_target__capture_dots(...)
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
    if (missing(idf)) {
        eplustar__abort(
            "{.arg idf} is required.",
            class = "eplustar_invalid_arg"
        )
    }

    tar_eplus_run__build_target(
        name_sub = substitute(name),
        mode = "param",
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
        extra_args = tar_eplus_target__capture_dots(...)
    )
}

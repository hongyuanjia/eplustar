# Load a lightweight synthetic IDD so offline tests work without EnergyPlus
use_mini_idd <- function(ver = "24.2.0", dir = tempdir()) {
    maj_min <- sub("\\.[0-9]+$", "", ver)
    idd_path <- file.path(dir, sprintf("eplustar-mini-%s.idd", ver))
    if (!file.exists(idd_path)) {
        # Minimal class stubs required by eplusr::transition() v24.1 -> v24.2
        stub_classes <- c(
            "HeatPump:PlantLoop:EIR:Cooling",
            "HeatPump:PlantLoop:EIR:Heating",
            "ZoneHVAC:TerminalUnit:VariableRefrigerantFlow",
            "OutputControl:Files",
            "Output:Variable",
            "Output:Meter",
            "Output:Meter:MeterFileOnly",
            "Output:Meter:Cumulative",
            "Output:Meter:Cumulative:MeterFileOnly",
            "Output:Table:TimeBins",
            "Output:Table:Monthly",
            "Output:Table:Annual",
            "Meter:Custom",
            "Meter:CustomDecrement",
            "ExternalInterface:FunctionalMockupUnitImport:From:Variable",
            "ExternalInterface:FunctionalMockupUnitExport:From:Variable",
            "EnergyManagementSystem:Sensor",
            "DemandManagerAssignmentList",
            "UtilityCost:Tariff",
            "ElectricLoadCenter:Transformer",
            "ElectricLoadCenter:Distribution"
        )
        stub_lines <- unlist(
            lapply(stub_classes, function(cls) {
                c(paste0(cls, ","), "  A1 ; \\field Name")
            }),
            use.names = FALSE
        )
        writeLines(
            c(
                sprintf("!IDD_Version %s", ver),
                "!IDD_BUILD 0000000000",
                "\\group Simulation Parameters",
                "Version,",
                "  \\unique-object",
                "  A1 ; \\field Version Identifier",
                sprintf("       \\default %s", maj_min),
                "Building,",
                "  \\unique-object",
                "  \\required-object",
                "  A1 , \\field Name",
                "       \\required-field",
                "  N1 ; \\field North Axis",
                "       \\minimum -360",
                "       \\maximum 360",
                "\\group Schedules",
                "Schedule:File,",
                "  A1 , \\field Name",
                "  A2 , \\field Schedule Type Limits Name",
                "  A3 , \\field File Name",
                "  N1 ; \\field Column Number",
                "\\group Transition Stubs",
                stub_lines
            ),
            idd_path
        )
    }
    eplusr::use_idd(idd_path)
}

# Create a minimal IDF referencing optional Building and Schedule:File CSVs
write_fixture_idf <- function(
    path,
    sched_csv = NULL,
    missing_csv = NULL,
    ver = "24.2",
    building = FALSE,
    building_name = "TestBuilding",
    north_axis = 0
) {
    lines <- sprintf("Version, %s;", ver)
    if (isTRUE(building)) {
        lines <- c(
            lines,
            sprintf("Building, %s, %s;", building_name, north_axis)
        )
    }
    idx <- 1L
    for (csv in sched_csv) {
        lines <- c(
            lines,
            sprintf("Schedule:File, Sch%d, , %s, 1;", idx, csv)
        )
        idx <- idx + 1L
    }
    for (csv in missing_csv) {
        lines <- c(
            lines,
            sprintf("Schedule:File, Missing%d, , %s, 1;", idx, csv)
        )
        idx <- idx + 1L
    }
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    writeLines(lines, path)
    invisible(path)
}

# Create a minimal placeholder EPW file for file-tracking tests
write_fixture_epw <- function(path, content = "LOCATION,TestCity") {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    writeLines(content, path)
    invisible(path)
}

# Return the newest installed EnergyPlus version, or skip when none is available
avail_test_eplus <- function() {
    vers <- eplusr::avail_eplus()
    if (!length(vers)) {
        testthat::skip(
            "No EnergyPlus installation available for live simulation tests."
        )
    }
    as.character(vers[[length(vers)]])
}

# Construct a minimal ErrFile-shaped data.table fixture with optional rows/attrs
make_fixture_errfile <- function(
    level = character(0L),
    message = character(0L),
    envir = rep("Run", length(level)),
    path = NULL,
    successful = TRUE
) {
    n <- length(level)
    ef <- data.table::data.table(
        index = seq_len(n),
        envir_index = rep(1L, n),
        envir = as.character(envir),
        level_index = seq_len(n),
        level = as.character(level),
        message = as.character(message)
    )
    if (!is.null(path)) {
        attr(ef, "path") <- path
    }
    attr(ef, "successful") <- successful
    class(ef) <- c("ErrFile", "data.table", "data.frame")
    ef
}

# Parse the declared Version string from an IDF file for offline engine fixtures
read_fixture_idf_ver <- function(path) {
    if (!file.exists(path)) {
        return("24.2.0")
    }
    lines <- readLines(path, warn = FALSE)
    m <- regmatches(
        lines,
        regexec("Version\\s*,\\s*([0-9]+\\.[0-9]+(?:\\.[0-9]+)?)", lines)
    )
    hits <- Filter(function(x) length(x) >= 2L, m)
    if (!length(hits)) {
        return("24.2.0")
    }
    ver <- hits[[1L]][[2L]]
    if (grepl("^[0-9]+\\.[0-9]+$", ver)) {
        paste0(ver, ".0")
    } else {
        ver
    }
}

# Build a real local-file offline eplusr engine adapter for tar_make() tests
make_offline_engine <- function(
    avail_versions = c("24.2.0", "25.1.0"),
    run_fn = NULL,
    status_fn = NULL,
    errors_fn = NULL,
    report_data_fn = NULL,
    tabular_data_fn = NULL
) {
    state <- new.env(parent = emptyenv())
    state$created <- list()
    state$runs <- list()
    state$read <- character(0L)
    manifests <- new.env(parent = emptyenv())

    make_job <- function(mode, idfs, epws) {
        idf_names <- names(idfs)
        idf_vec <- as.character(idfs)
        vers <- unique(vapply(idf_vec, read_fixture_idf_ver, character(1L)))
        job_state <- new.env(parent = emptyenv())
        job_state$mode <- mode
        job_state$idfs <- idf_vec
        job_state$idf_names <- idf_names
        job_state$epws <- epws
        job_state$out_dir <- NULL
        job_state$files <- character(0L)
        job_state$err_files <- character(0L)
        job_state$weather_names <- NULL
        job_state$case_names <- NULL
        job_state$applied_measure <- NULL
        job_state$param_called <- FALSE

        state$created[[length(state$created) + 1L]] <- list(
            mode = mode,
            idfs = idfs,
            epws = epws
        )

        job <- list(
            path = function(type = "idf") idf_vec[[1L]],
            weathers = function(names = NULL) {
                job_state$weather_names <- names
                invisible(job)
            },
            models = function(names = NULL) {
                job_state$case_names <- names
                invisible(job)
            },
            apply_measure = function(measure, ...) {
                job_state$applied_measure <- list(
                    measure = measure,
                    args = list(...)
                )
                invisible(job)
            },
            param = function(...) {
                job_state$param_called <- TRUE
                invisible(job)
            },
            run = function(dir, ...) {
                run_dots <- list(...)
                job_state$out_dir <- dir
                dir.create(dir, recursive = TRUE, showWarnings = FALSE)

                # Mirror real eplusr::group_job(separate = TRUE) collision check:
                # unnamed duplicate basenames must fail rather than silently numbering
                stems <- tools::file_path_sans_ext(basename(idf_vec))
                n_cases <- length(stems)
                if (
                    identical(mode, "group") &&
                        is.null(idf_names) &&
                        anyDuplicated(tolower(basename(idf_vec))) > 0L
                ) {
                    stop(
                        "Conflicting input model file(s) map to the same destination.",
                        call. = FALSE
                    )
                }

                if (is.function(run_fn)) {
                    run_fn(mode, job_state, run_dots)
                }

                case_dirs <- if (identical(mode, "group")) {
                    if (!is.null(idf_names)) idf_names else stems
                } else {
                    rep("", n_cases)
                }

                files <- character(2L * n_cases)
                err_files <- character(n_cases)
                for (i in seq_len(n_cases)) {
                    sub_dir <- if (nzchar(case_dirs[[i]])) {
                        d <- file.path(dir, case_dirs[[i]])
                        dir.create(d, recursive = TRUE, showWarnings = FALSE)
                        d
                    } else {
                        dir
                    }
                    err_p <- file.path(sub_dir, paste0(stems[[i]], ".err"))
                    sql_p <- file.path(sub_dir, paste0(stems[[i]], ".sql"))
                    writeLines(
                        "Program Version,EnergyPlus, Version 24.2.0",
                        err_p
                    )
                    writeLines("SQLITE_STUB", sql_p)
                    err_files[[i]] <- err_p
                    files[[2L * i - 1L]] <- err_p
                    files[[2L * i]] <- sql_p
                }
                job_state$err_files <- err_files
                job_state$files <- files

                state$runs[[length(state$runs) + 1L]] <- list(
                    mode = mode,
                    dir = dir,
                    args = run_dots,
                    env_versions = Sys.getenv(
                        "EPLUSR_EPLUS_VERSIONS",
                        unset = NA_character_
                    ),
                    weather_names = job_state$weather_names,
                    case_names = job_state$case_names,
                    applied_measure = job_state$applied_measure,
                    param_called = job_state$param_called
                )
                invisible(job)
            },
            status = function() {
                if (is.function(status_fn)) {
                    return(status_fn(mode, job_state))
                }
                list(
                    successful = TRUE,
                    terminated = FALSE,
                    job_status = data.frame(exit_status = 0L)
                )
            },
            errors = function(info = FALSE, ...) {
                if (is.function(errors_fn)) {
                    return(errors_fn(mode, job_state, info = info, ...))
                }
                if (identical(mode, "single")) {
                    return(make_fixture_errfile(
                        path = job_state$err_files[[1L]]
                    ))
                }
                out <- lapply(job_state$err_files, function(ep) {
                    make_fixture_errfile(path = ep)
                })
                names(out) <- paste0("case_", seq_along(out))
                out
            },
            list_files = function(simplify = TRUE, full = TRUE) {
                job_state$files
            },
            report_data = function(...) {
                if (is.function(report_data_fn)) {
                    return(report_data_fn(job_state, ...))
                }
                data.table::data.table(
                    case = basename(job_state$out_dir),
                    value = 1.0
                )
            },
            tabular_data = function(...) {
                if (is.function(tabular_data_fn)) {
                    return(tabular_data_fn(job_state, ...))
                }
                data.table::data.table(
                    case = basename(job_state$out_dir),
                    value = "1.0"
                )
            }
        )

        # Mirror real eplusr: EplusJob & ParametricJob expose $version(),
        # while EplusGroupJob omits $version()
        if (!identical(mode, "group")) {
            job$version <- function() numeric_version(vers[[1L]])
        }
        job
    }

    adapter <- list(
        eplus_job = function(idf, epw) make_job("single", idf, epw),
        group_job = function(idfs, epws) make_job("group", idfs, epws),
        param_job = function(idf, epws) make_job("param", idf, epws),
        job_versions = function(job, idf_paths) {
            if (is.function(job$version)) {
                return(unique(as.character(job$version())))
            }
            unique(vapply(
                unique(as.character(idf_paths)),
                read_fixture_idf_ver,
                character(1L)
            ))
        },
        eplus_config = function(ver) {
            req <- numeric_version(as.character(ver))
            allow_env <- Sys.getenv("EPLUSR_EPLUS_VERSIONS", unset = "")
            if (nzchar(allow_env)) {
                allowed <- trimws(strsplit(allow_env, ",", fixed = TRUE)[[1L]])
                allowed <- allowed[nzchar(allowed)]
                matched_allow <- vapply(
                    allowed,
                    function(a) {
                        numeric_version(a)[1L, 1L:2L] == req[1L, 1L:2L]
                    },
                    logical(1L)
                )
                if (!any(matched_allow)) {
                    stop(
                        sprintf(
                            "EnergyPlus v%s is not allowed by EPLUSR_EPLUS_VERSIONS ('%s').",
                            as.character(ver),
                            allow_env
                        ),
                        call. = FALSE
                    )
                }
            }

            for (av in avail_versions) {
                av_num <- numeric_version(av)
                if (av_num[1L, 1L:2L] == req[1L, 1L:2L]) {
                    return(list(
                        version = av_num,
                        dir = paste0("/offline/eplus-", av)
                    ))
                }
            }
            list()
        },
        save_job = function(job, path, hash, snapshot, root) {
            dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
            writeLines("{\"offline\":true}", path)
            if (isTRUE(snapshot)) {
                snap_dir <- file.path(dirname(path), "job_files", "model_store")
                dir.create(snap_dir, recursive = TRUE, showWarnings = FALSE)
                writeLines("Version, 24.2;", file.path(snap_dir, "case.idf"))
            }
            key <- normalizePath(path, winslash = "/", mustWork = TRUE)
            manifests[[key]] <- job
            invisible(path)
        },
        read_job = function(manifest) {
            key <- normalizePath(manifest, winslash = "/", mustWork = TRUE)
            state$read <- c(state$read, manifest)
            if (exists(key, envir = manifests, inherits = FALSE)) {
                return(get(key, envir = manifests, inherits = FALSE))
            }
            tag <- basename(dirname(manifest))
            make_job("single", paste0(tag, ".idf"), NULL)
        },
        state = state
    )

    adapter
}

# Bind an offline local-file engine adapter for the duration of a test without
# placing closure-bearing lists in the test frame hashed by targets::tar_make()
local_offline_engine <- function(..., .env = parent.frame()) {
    engine <- make_offline_engine(...)
    testthat::local_mocked_bindings(
        tar_eplus_engine__current = function() engine,
        .package = "eplustar",
        .env = .env
    )
    function() engine$state
}

test_that("simulation factories validate arguments and preserve static dependencies in AST", {
    expect_error(
        tar_eplus_run(bad_fmt, seed_idf, format = "rds"),
        "fixed to",
        class = "eplustar_invalid_arg"
    )
    # Reserved ... names abort before evaluating unevaluated symbols
    expect_error(
        tar_eplus_run(bad_cmd, seed_idf, command = nonexistent_upstream_sym),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_group(bad_fmt, seed_idfs, format = "rds"),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_param(bad_fmt, seed_idf, format = "rds"),
        class = "eplustar_invalid_arg"
    )
    expect_error(tar_eplus_run(no_idf), class = "eplustar_invalid_arg")
    expect_error(tar_eplus_group(no_idfs), class = "eplustar_invalid_arg")
    expect_error(tar_eplus_param(no_idf), class = "eplustar_invalid_arg")

    # Verify targets static analysis sees idf, epw, eplus, backend, measure, param, args
    t_run <- tar_eplus_run(
        sim_one,
        seed_idf,
        epw = weather_epw,
        eplus = ver_scalar,
        backend = r_controller
    )
    run_deps <- targets::tar_deps_raw(t_run$command$expr)
    expect_true(all(
        c("seed_idf", "weather_epw", "ver_scalar", "r_controller") %in% run_deps
    ))
    expect_identical(t_run$settings$format, "file")

    t_grp <- tar_eplus_group(
        sim_grp,
        proto_idfs,
        epws = weather_epws,
        backend = r_controller
    )
    grp_deps <- targets::tar_deps_raw(t_grp$command$expr)
    expect_true(all(
        c("proto_idfs", "weather_epws", "r_controller") %in% grp_deps
    ))

    t_param <- tar_eplus_param(
        sim_param,
        seed_idf,
        epw = weather_epws,
        measure = my_measure,
        args = list(lpd = lpd_vals),
        backend = r_controller
    )
    param_deps <- targets::tar_deps_raw(t_param$command$expr)
    expect_true(all(
        c(
            "seed_idf",
            "weather_epws",
            "my_measure",
            "lpd_vals",
            "r_controller"
        ) %in%
            param_deps
    ))
})

test_that("tar_eplus_param() rejects mutually exclusive measure and param and invalid runtime args", {
    use_mini_idd("24.2.0")

    targets::tar_dir({
        write_fixture_idf("data-raw/a.idf", ver = "24.2", building = TRUE)

        targets::tar_script({
            library(targets)
            library(eplustar)

            m_fn <- function(idf, x) idf
            p_fn <- function(pj) pj

            list(
                tar_eplus_idf(seed_a, "data-raw/a.idf"),
                tar_eplus_param(
                    bad_both,
                    seed_a,
                    measure = m_fn,
                    param = p_fn
                )
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "not both"
        )

        # Custom output profile omitting "err" aborts before touching output_dir
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_a, "data-raw/a.idf"),
                tar_eplus_run(bad_out, seed_a, output = "sql")
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "must include"
        )
        expect_false(dir.exists("data/sim/bad_out"))
    })
})

test_that("tar_eplus_run() offline lifecycle enforces strict_severe, Fatal/exit gates, version pinning unwind, and external-input protection", {
    use_mini_idd("24.2.0")

    err_mode <- "severe"
    run_mode <- "ok"
    status_mode <- "ok"
    engine_state <- local_offline_engine(
        avail_versions = c("24.2.0", "25.1.0"),
        run_fn = function(mode, job_state, run_dots) {
            if (identical(run_mode, "crash")) {
                stop("Simulated EnergyPlus crash during run", call. = FALSE)
            }
        },
        status_fn = function(mode, job_state) {
            if (identical(status_mode, "nonzero")) {
                return(list(
                    successful = TRUE,
                    terminated = FALSE,
                    job_status = data.frame(exit_status = 1L)
                ))
            }
            list(
                successful = TRUE,
                terminated = FALSE,
                job_status = data.frame(exit_status = 0L)
            )
        },
        errors_fn = function(mode, job_state, info = FALSE, ...) {
            ep <- job_state$err_files[[1L]]
            if (identical(err_mode, "read_error")) {
                stop("Corrupted .err file", call. = FALSE)
            }
            if (identical(err_mode, "severe")) {
                return(make_fixture_errfile(
                    level = "Severe",
                    message = "Bad surface geometry",
                    path = ep,
                    successful = TRUE
                ))
            }
            if (identical(err_mode, "fatal_row")) {
                return(make_fixture_errfile(
                    level = "Fatal",
                    message = "Simulation terminated fatally",
                    path = ep,
                    successful = FALSE
                ))
            }
            make_fixture_errfile(
                path = ep,
                successful = !identical(err_mode, "fatal_empty")
            )
        }
    )

    targets::tar_dir({
        write_fixture_idf("data-raw/model.idf", ver = "24.2", building = TRUE)
        write_fixture_epw("data-raw/site.epw")

        # 1. strict_severe = FALSE succeeds, forwards backend, pins EPLUSR_EPLUS_VERSIONS,
        # and self-heals deleted tracked outputs
        withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = "24.2.0,25.1.0"), {
            targets::tar_script({
                library(targets)
                library(eplustar)

                r_ctrl <- function(api, state) invisible(NULL)

                list(
                    tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                    tar_eplus_epw(site_epw, "data-raw/site.epw"),
                    tar_eplus_run(
                        sim_ok,
                        seed_idf,
                        epw = site_epw,
                        eplus = "24.2.0",
                        backend = r_ctrl,
                        strict_severe = FALSE
                    )
                )
            })
            targets::tar_make(callr_function = NULL, reporter = "silent")

            expect_identical(
                Sys.getenv("EPLUSR_EPLUS_VERSIONS"),
                "24.2.0,25.1.0"
            )
            expect_identical(engine_state()$runs[[1L]]$env_versions, "24.2.0")
            expect_true(is.function(engine_state()$runs[[1L]]$args$backend))

            files <- targets::tar_read("sim_ok")
            expect_identical(files[[1L]], "data/sim/sim_ok/job.json")
            expect_true(any(grepl("\\.err$", files)))
            expect_true(any(grepl("\\.sql$", files)))

            sql_file <- files[grepl("\\.sql$", files)][[1L]]
            unlink(sql_file, expand = FALSE)
            expect_false(file.exists(sql_file))
            targets::tar_make(callr_function = NULL, reporter = "silent")
            expect_true(file.exists(sql_file))
            prog_heal <- targets::tar_progress()
            expect_identical(
                prog_heal$progress[prog_heal$name == "sim_ok"],
                "completed"
            )
        })

        # 2. Exception thrown INSIDE job$run() still restores pinned EPLUSR_EPLUS_VERSIONS
        run_mode <- "crash"
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                tar_eplus_run(sim_crash, seed_idf, eplus = "24.2.0")
            )
        })
        withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = "24.2.0,25.1.0"), {
            expect_error(
                targets::tar_make(callr_function = NULL, reporter = "silent"),
                "Simulated EnergyPlus crash"
            )
            expect_identical(
                Sys.getenv("EPLUSR_EPLUS_VERSIONS"),
                "24.2.0,25.1.0"
            )
        })
        run_mode <- "ok"

        # 3. strict_severe = TRUE aborts on Severe errors while preserving .err on disk
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                tar_eplus_run(sim_sev, seed_idf, strict_severe = TRUE)
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "Severe errors"
        )
        expect_true(file.exists("data/sim/sim_sev/model.err"))

        # 4. Fatal row, 0-row successful = FALSE, non-zero exit_status, and unreadable
        # .err diagnostics (fail closed) all abort with .err preserved on disk
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                tar_eplus_run(sim_fail, seed_idf, strict_severe = TRUE)
            )
        })
        for (cfg in list(
            list(em = "fatal_row", sm = "ok", pat = "simulation failed"),
            list(em = "fatal_empty", sm = "ok", pat = "simulation failed"),
            list(em = "clean", sm = "nonzero", pat = "simulation failed"),
            list(
                em = "read_error",
                sm = "ok",
                pat = "Failed to read EnergyPlus diagnostics"
            )
        )) {
            err_mode <- cfg$em
            status_mode <- cfg$sm
            expect_error(
                targets::tar_make(callr_function = NULL, reporter = "silent"),
                cfg$pat
            )
            expect_true(file.exists("data/sim/sim_fail/model.err"))
        }
        status_mode <- "ok"
        err_mode <- "clean"

        # 5. Version mismatch & missing EnergyPlus abort before running
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                tar_eplus_run(sim_mismatch, seed_idf, eplus = "25.1.0")
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "does not match"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                tar_eplus_run(sim_missing, seed_idf, eplus = "23.2.0")
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "not available"
        )

        # 6. prepare_dir refuses to wipe out_dir when an external dependency CSV resides inside it
        dir.create("data/sim/sim_guard", recursive = TRUE, showWarnings = FALSE)
        writeLines("10", "data/sim/sim_guard/sched.csv")
        write_fixture_idf(
            "data-raw/with_ext.idf",
            sched_csv = "../data/sim/sim_guard/sched.csv",
            ver = "24.2",
            building = TRUE
        )
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(ext_idf, "data-raw/with_ext.idf"),
                tar_eplus_run(sim_guard, ext_idf)
            )
        })
        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_true(file.exists("data/sim/sim_guard/sched.csv"))
    })
})

test_that("tar_eplus_group() and tar_eplus_param() enforce version checks, duplicate-model naming, list EPWs, snapshots, and unnamed ErrFile diagnostics offline", {
    use_mini_idd("24.2.0")
    use_mini_idd("25.1.0")

    emit_unnamed_severe <- FALSE
    engine_state <- local_offline_engine(
        avail_versions = c("24.2.0", "25.1.0"),
        errors_fn = function(mode, job_state, info = FALSE, ...) {
            if (!isTRUE(emit_unnamed_severe)) {
                out <- lapply(job_state$err_files, function(ep) {
                    make_fixture_errfile(path = ep)
                })
                names(out) <- paste0("m", seq_along(out))
                return(out)
            }
            # Unnamed list exercises case_<n> fallback identically in gating
            e1 <- make_fixture_errfile(path = job_state$err_files[[1L]])
            e2 <- make_fixture_errfile(
                level = "Severe",
                message = "Missing schedule",
                path = job_state$err_files[[min(
                    2L,
                    length(job_state$err_files)
                )]]
            )
            list(e1, e2)
        }
    )

    targets::tar_dir({
        write_fixture_idf("data-raw/v24.idf", ver = "24.2", building = TRUE)
        write_fixture_idf("data-raw/v25.idf", ver = "25.1", building = TRUE)
        write_fixture_epw("data-raw/w1.epw")

        # 1. Grouped job verifies EVERY model's EnergyPlus version against allowlist
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(
                    mixed_idfs,
                    c("data-raw/v24.idf", "data-raw/v25.idf")
                ),
                tar_eplus_group(sim_grp_blocked, mixed_idfs)
            )
        })
        expect_error(
            withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = "24.2.0"), {
                targets::tar_make(callr_function = NULL, reporter = "silent")
            }),
            "not allowed"
        )

        # 2. Duplicate unnamed IDFs auto-disambiguate case dirs for eplusr::group_job(separate = TRUE)
        #    alongside list EPWs with NULL/NA and parametric snapshots
        targets::tar_script({
            library(targets)
            library(eplustar)

            my_measure <- function(idf, x) idf
            my_param <- function(pj) pj$param()

            list(
                tar_eplus_idf(m_v24, "data-raw/v24.idf"),
                tar_eplus_epw(w1, "data-raw/w1.epw"),
                tar_eplus_group(
                    sim_grp_ok,
                    list(m_v24, m_v24),
                    epws = list(w1, NULL)
                ),
                tar_eplus_param(
                    sim_pm,
                    m_v24,
                    epw = list(w1, NA_character_),
                    measure = my_measure,
                    args = list(x = c(1, 2)),
                    case_names = c("c1", "c2"),
                    weather_names = c("w_real", "w_dd"),
                    snapshot = TRUE
                ),
                tar_eplus_param(
                    sim_pd,
                    m_v24,
                    param = my_param,
                    case_names = c("p1", "p2"),
                    snapshot = TRUE
                )
            )
        })
        withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = "24.2.0"), {
            targets::tar_make(callr_function = NULL, reporter = "silent")
        })

        # Observable on-disk case subdirectories prove duplicate IDFs did not collide
        grp_files <- targets::tar_read("sim_grp_ok")
        expect_identical(grp_files[[1L]], "data/sim/sim_grp_ok/job.json")
        expect_true(all(
            c(
                "data/sim/sim_grp_ok/v24/v24.err",
                "data/sim/sim_grp_ok/v24_1/v24.err"
            ) %in%
                grp_files
        ))

        pm_files <- targets::tar_read("sim_pm")
        expect_true(any(grepl(
            "job_files/model_store/",
            pm_files,
            fixed = TRUE
        )))
        expect_identical(
            targets::tar_read("sim_pd")[[1L]],
            "data/sim/sim_pd/job.json"
        )

        # 3. Unnamed ErrFile list reports case_2 on strict_severe = TRUE for group & param
        emit_unnamed_severe <- TRUE
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(m_v24, "data-raw/v24.idf"),
                tar_eplus_group(
                    sim_grp_sev,
                    list(m_v24, m_v24),
                    strict_severe = TRUE
                )
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "case_2"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(m_v24, "data-raw/v24.idf"),
                tar_eplus_param(
                    sim_param_sev,
                    m_v24,
                    strict_severe = TRUE
                )
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "Severe errors"
        )
    })
})

test_that("tar_eplus_run() executes live simulation, self-heals deleted/corrupted outputs, and isolates multi-version allowlist", {
    ver <- avail_test_eplus()
    idf_src <- eplusr::path_eplus_example(ver, "1ZoneUncontrolled.idf")
    skip_if_not(
        file.exists(idf_src),
        "Bundled 1ZoneUncontrolled.idf not found."
    )

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        file.copy(idf_src, "data-raw/model.idf")

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/model.idf"),
                tar_eplus_run(
                    sim_base,
                    seed_idf,
                    epw = NULL,
                    output = "minimal",
                    snapshot = FALSE
                )
            )
        })

        # Initial run with allowlist containing only this EnergyPlus version
        withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = ver), {
            targets::tar_make(callr_function = NULL, reporter = "silent")
        })

        files <- targets::tar_read("sim_base")
        expect_identical(files[[1L]], "data/sim/sim_base/job.json")
        expect_true(any(grepl("\\.sql$", files)))
        expect_true(any(grepl("\\.err$", files)))
        expect_true(any(grepl("\\.rdd$", files)))
        expect_true(any(grepl("\\.mdd$", files)))
        expect_false(dir.exists("data/sim/sim_base/job_files"))

        # Standalone verification outside _targets/ passes
        restored <- eplusr::read_job(
            files[[1L]],
            validate = TRUE,
            verify = "error"
        )
        expect_true(inherits(restored, "EplusJob"))

        # Multi-version isolation: adding another version to EPLUSR_EPLUS_VERSIONS
        # leaves the completed branch 100% cached (skipped)
        other_ver <- if (identical(ver, "25.1.0")) "24.2.0" else "25.1.0"
        withr::with_envvar(
            c(EPLUSR_EPLUS_VERSIONS = paste(ver, other_ver, sep = ",")),
            {
                targets::tar_make(callr_function = NULL, reporter = "silent")
            }
        )
        expect_true(all(targets::tar_progress()$progress == "skipped"))

        # Self-healing layer 1: deleting .sql triggers automatic rebuild & restoration
        sql_path <- files[grepl("\\.sql$", files)][[1L]]
        unlink(sql_path, expand = FALSE)
        expect_false(file.exists(sql_path))

        withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = ver), {
            targets::tar_make(callr_function = NULL, reporter = "silent")
        })
        prog_del <- targets::tar_progress()
        status_del <- stats::setNames(prog_del$progress, prog_del$name)
        expect_identical(
            unname(status_del[c("seed_idf", "sim_base")]),
            c("skipped", "completed")
        )
        expect_true(file.exists(sql_path))

        # Self-healing layer 2: corrupting .sql triggers rebuild & clean verification
        writeBin(raw(16L), sql_path)
        withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = ver), {
            targets::tar_make(callr_function = NULL, reporter = "silent")
        })
        prog_corrupt <- targets::tar_progress()
        expect_identical(
            prog_corrupt$progress[prog_corrupt$name == "sim_base"],
            "completed"
        )
        expect_true(inherits(
            eplusr::read_job(files[[1L]], validate = TRUE, verify = "error"),
            "EplusJob"
        ))

        # Allowlist enforcement: removing ver blocks a fresh run
        unlink(sql_path, expand = FALSE)
        expect_error(
            withr::with_envvar(c(EPLUSR_EPLUS_VERSIONS = other_ver), {
                targets::tar_make(callr_function = NULL, reporter = "silent")
            }),
            "not allowed"
        )
    })
})

test_that("tar_eplus_run() aborts on Fatal errors while preserving .err on disk", {
    ver <- avail_test_eplus()
    maj_min <- sub("\\.[0-9]+$", "", ver)

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        writeLines(
            c(
                sprintf("Version, %s;", maj_min),
                "Building, Bad, 0.0, Suburbs, 0.04, 0.4, MinimalShadowing, 25, 6;",
                "SizingPeriod:DesignDay, Summer, 7, 21, SummerDesignDay, 30, 10, , , Wetbulb, 20, , , , , 101325, 2, 0, ASHRAEClearSky, , , , , 1;"
            ),
            "data-raw/bad.idf"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(bad_idf, "data-raw/bad.idf"),
                tar_eplus_run(sim_bad, bad_idf, epw = NULL, output = "minimal")
            )
        })

        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "simulation failed"
        )
        # .err file stays on disk for inspection
        expect_true(file.exists("data/sim/sim_bad/bad.err"))
    })
})

test_that("tar_eplus_group() and tar_eplus_param() run batch and parametric sweeps with verified manifests", {
    ver <- avail_test_eplus()
    idf_src <- eplusr::path_eplus_example(ver, "1ZoneUncontrolled.idf")
    skip_if_not(
        file.exists(idf_src),
        "Bundled 1ZoneUncontrolled.idf not found."
    )

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        file.copy(idf_src, "data-raw/m1.idf")
        file.copy(idf_src, "data-raw/m2.idf")

        targets::tar_script({
            library(targets)
            library(eplustar)

            rotate_bldg <- function(idf, axis) {
                idf$Building$set(north_axis = axis)
                idf
            }

            set_axes <- function(pj) {
                pj$param(
                    Building := list(north_axis = c(0, 45)),
                    .names = "axis",
                    .case_names = c("p0", "p45")
                )
            }

            list(
                tar_eplus_idf(seed_m1, "data-raw/m1.idf"),
                tar_eplus_idf(
                    grp_idfs,
                    c("data-raw/m1.idf", "data-raw/m2.idf")
                ),
                tar_eplus_group(
                    sim_grp,
                    grp_idfs,
                    epws = NULL,
                    output = "minimal",
                    snapshot = FALSE
                ),
                tar_eplus_param(
                    sim_param_measure,
                    seed_m1,
                    epw = NULL,
                    measure = rotate_bldg,
                    args = list(axis = c(0, 90)),
                    case_names = c("a0", "a90"),
                    output = "bare",
                    snapshot = TRUE
                ),
                tar_eplus_param(
                    sim_param_delta,
                    seed_m1,
                    epw = NULL,
                    param = set_axes,
                    output = "bare",
                    snapshot = TRUE
                )
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        grp_files <- targets::tar_read("sim_grp")
        expect_identical(grp_files[[1L]], "data/sim/sim_grp/job.json")
        grp_job <- eplusr::read_job(
            grp_files[[1L]],
            validate = TRUE,
            verify = "error"
        )
        expect_true(inherits(grp_job, "EplusGroupJob"))

        pm_files <- targets::tar_read("sim_param_measure")
        expect_identical(pm_files[[1L]], "data/sim/sim_param_measure/job.json")
        expect_true(any(grepl(
            "job_files/model_store/",
            pm_files,
            fixed = TRUE
        )))
        pm_job <- eplusr::read_job(
            pm_files[[1L]],
            validate = TRUE,
            verify = "error"
        )
        expect_true(inherits(pm_job, "ParametricJob"))
        expect_identical(pm_job$cases("model")$case, c("a0", "a90"))

        pd_files <- targets::tar_read("sim_param_delta")
        expect_identical(pd_files[[1L]], "data/sim/sim_param_delta/job.json")
        pd_job <- eplusr::read_job(
            pd_files[[1L]],
            validate = TRUE,
            verify = "error"
        )
        expect_true(inherits(pd_job, "ParametricJob"))
        expect_identical(pd_job$cases("model")$case, c("p0", "p45"))
    })
})

test_that("tar_eplus_run() supports dynamic branching, error = 'continue', and exact eplus pinning", {
    ver <- avail_test_eplus()
    idf_src <- eplusr::path_eplus_example(ver, "1ZoneUncontrolled.idf")
    skip_if_not(
        file.exists(idf_src),
        "Bundled 1ZoneUncontrolled.idf not found."
    )
    maj_min <- sub("\\.[0-9]+$", "", ver)

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        file.copy(idf_src, "data-raw/seed.idf")
        writeLines(
            c(
                sprintf("Version, %s;", maj_min),
                "Building, Bad, 0.0, Suburbs, 0.04, 0.4, MinimalShadowing, 25, 6;",
                "SizingPeriod:DesignDay, Summer, 7, 21, SummerDesignDay, 30, 10, , , Wetbulb, 20, , , , , 101325, 2, 0, ASHRAEClearSky, , , , , 1;"
            ),
            "data-raw/bad.idf"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            tar_option_set(error = "continue")

            set_axis <- function(idf, axis) {
                idf$Building$set(north_axis = axis)
                idf
            }

            list(
                tar_eplus_idf(seed_idf, "data-raw/seed.idf"),
                tar_eplus_idf(bad_idf, "data-raw/bad.idf"),
                tar_target(axes, c(0, 90)),
                tar_eplus_modify(
                    mod_cases,
                    seed_idf,
                    set_axis,
                    args = list(axis = axes),
                    pattern = map(axes)
                ),
                tar_eplus_run(
                    sim_cases,
                    mod_cases,
                    epw = NULL,
                    eplus = !!ver,
                    output = "bare",
                    pattern = map(mod_cases)
                ),
                tar_eplus_run(sim_bad, bad_idf, epw = NULL, output = "minimal")
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        # Under error = "continue", failing sim_bad is recorded as errored without
        # blocking sim_cases branches and preserves bad.err on disk
        prog <- targets::tar_progress()
        status <- stats::setNames(prog$progress, prog$name)
        expect_identical(unname(status["sim_bad"]), "errored")
        manifests <- unname(targets::tar_read("sim_cases"))
        manifests <- manifests[grepl("job\\.json$", manifests)]
        expect_length(manifests, 2L)
        expect_identical(length(unique(dirname(manifests))), 2L)
        expect_true(all(file.exists(manifests)))
        expect_true(file.exists("data/sim/sim_bad/bad.err"))
    })
})

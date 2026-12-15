test_that("simulation factories validate arguments and preserve static dependencies in AST", {
    expect_error(
        tar_eplus_run(bad_fmt, seed_idf, format = "rds"),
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

test_that("strict_severe = TRUE escalates Severe errors while preserving .err path info", {
    fake_err <- data.table::data.table(
        index = 1L,
        envir_index = 1L,
        envir = "Run",
        level_index = 1L,
        level = "Severe",
        message = "Bad surface geometry"
    )
    attr(fake_err, "path") <- "data/sim/case1/model.err"
    attr(fake_err, "successful") <- TRUE

    fake_job <- list(
        status = function() {
            list(successful = TRUE, terminated = FALSE)
        },
        errors = function(info = FALSE) fake_err,
        path = function(type = "idf") "model.idf"
    )

    expect_invisible(
        eplustar:::tar_eplus_run__check_status(
            fake_job,
            strict_severe = FALSE,
            branch_name = "case1"
        )
    )
    expect_error(
        eplustar:::tar_eplus_run__check_status(
            fake_job,
            strict_severe = TRUE,
            branch_name = "case1"
        ),
        class = "eplustar_sim_severe"
    )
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
        expect_identical(
            targets::tar_progress()[
                targets::tar_progress()$name == "sim_base",
            ]$progress,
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

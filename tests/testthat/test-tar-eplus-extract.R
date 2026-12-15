test_that("extraction factories validate arguments, resolve default format, and preserve AST dependencies", {
    withr::local_options(list(eplustar.format_df = NULL))

    expect_error(tar_eplus_data(no_job), class = "eplustar_invalid_arg")
    expect_error(tar_eplus_tabular(no_job), class = "eplustar_invalid_arg")
    expect_error(tar_eplus_errors(no_job), class = "eplustar_invalid_arg")
    expect_error(
        tar_eplus_data(bad_fmt, sim_job, format = ""),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_data(bad_tar_args, sim_job, tar_args = list(format = "rds")),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_tabular(bad_wide_pq, sim_job, wide = TRUE),
        class = "eplustar_invalid_arg"
    )

    t_data <- tar_eplus_data(
        zone_temp,
        sim_job,
        key_value = zone_key,
        variable = var_name,
        environment_name = env_nm
    )
    expect_identical(t_data$settings$format, tar_eplus_format_parquet())
    data_deps <- targets::tar_deps_raw(t_data$command$expr)
    expect_true(all(
        c("sim_job", "zone_key", "var_name", "env_nm") %in% data_deps
    ))

    # Global eplustar.format_df option flows into extraction targets
    withr::local_options(list(eplustar.format_df = "rds"))
    t_tab <- tar_eplus_tabular(eui_tbl, sim_job, report_name = rpt_nm)
    expect_identical(t_tab$settings$format, "rds")
    expect_true(all(
        c("sim_job", "rpt_nm") %in% targets::tar_deps_raw(t_tab$command$expr)
    ))
})

test_that("tar_eplus_data(), tar_eplus_tabular(), and tar_eplus_errors() store Parquet data.tables and support branching", {
    withr::local_options(list(eplustar.format_df = NULL))
    withr::local_envvar(c(TAR_ASK = "false"))

    captured_data <- list()
    captured_tab <- list()

    make_fake_job <- function(manifest) {
        tag <- basename(dirname(manifest))
        list(
            path = function(type = "idf") paste0(tag, ".idf"),
            report_data = function(...) {
                captured_data[[tag]] <<- list(...)
                data.table::data.table(
                    case = tag,
                    name = list(...)$name %||% "All",
                    value = if (identical(tag, "case_a")) 21.5 else 24.0
                )
            },
            tabular_data = function(..., wide = FALSE) {
                captured_tab[[tag]] <<- list(..., wide = wide)
                if (isTRUE(wide)) {
                    list(
                        EndUses = data.table::data.table(
                            case = tag,
                            electricity = 100.0
                        )
                    )
                } else {
                    data.table::data.table(
                        case = tag,
                        report_name = list(...)$report_name %||% "Summary",
                        value = "100.0"
                    )
                }
            },
            errors = function(info = FALSE, ...) {
                if (identical(tag, "case_a")) {
                    ef <- data.table::data.table(
                        index = integer(0L),
                        envir_index = integer(0L),
                        envir = character(0L),
                        level_index = integer(0L),
                        level = character(0L),
                        message = character(0L)
                    )
                    if (isTRUE(info)) {
                        ef <- data.table::data.table(
                            index = 1L,
                            envir_index = 1L,
                            envir = "Init",
                            level_index = 1L,
                            level = "Info",
                            message = "All branches passed"
                        )
                    }
                    class(ef) <- c("ErrFile", "data.table", "data.frame")
                    ef
                } else {
                    # Group/Parametric list of ErrFiles
                    e1 <- data.table::data.table(
                        index = 1L,
                        envir_index = 1L,
                        envir = "Run",
                        level_index = 1L,
                        level = "Warning",
                        message = "Weather mismatch"
                    )
                    e2 <- data.table::data.table(
                        index = integer(0L),
                        envir_index = integer(0L),
                        envir = character(0L),
                        level_index = integer(0L),
                        level = character(0L),
                        message = character(0L)
                    )
                    list(m1 = e1, m2 = e2)
                }
            }
        )
    }

    testthat::local_mocked_bindings(
        tar_eplus_extract__read_job = function(
            job,
            call = rlang::caller_env()
        ) {
            make_fake_job(job[[1L]])
        },
        .package = "eplustar"
    )

    targets::tar_dir({
        dir.create("data/sim/case_a", recursive = TRUE)
        dir.create("data/sim/case_b", recursive = TRUE)
        writeLines("{}", "data/sim/case_a/job.json")
        writeLines("{}", "data/sim/case_b/job.json")

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_target(
                    sim_jobs,
                    c("data/sim/case_a/job.json", "data/sim/case_b/job.json"),
                    iteration = "vector"
                ),
                tar_target(sim_a, "data/sim/case_a/job.json", format = "file"),
                tar_eplus_data(
                    ts_all,
                    sim_jobs,
                    variable = "Zone Mean Air Temperature",
                    all = TRUE,
                    pattern = map(sim_jobs)
                ),
                tar_eplus_tabular(
                    tab_long,
                    sim_a,
                    report_name = "AnnualBuildingUtilityPerformanceSummary"
                ),
                tar_eplus_tabular(
                    tab_wide,
                    sim_a,
                    wide = TRUE,
                    format = "rds"
                ),
                tar_eplus_errors(
                    err_branches,
                    sim_jobs,
                    info = FALSE,
                    pattern = map(sim_jobs)
                ),
                tar_eplus_errors(err_info, sim_a, info = TRUE)
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        # Verify Parquet on-disk storage and data.table values
        ts_val <- targets::tar_read("ts_all")
        expect_true(data.table::is.data.table(ts_val))
        expect_identical(ts_val$case, c("case_a", "case_b"))
        expect_identical(ts_val$value, c(21.5, 24.0))
        expect_identical(captured_data$case_a$name, "Zone Mean Air Temperature")
        expect_true(isTRUE(captured_data$case_a$all))

        tab_val <- targets::tar_read("tab_long")
        expect_true(data.table::is.data.table(tab_val))
        expect_identical(tab_val$value, "100.0")
        pq_path <- targets::tar_path_target("tab_long")
        expect_identical(
            as.data.frame(nanoparquet::read_parquet(pq_path)),
            as.data.frame(tab_val)
        )

        # Wide tabular returns named list of data.tables under format = "rds"
        wide_val <- targets::tar_read("tab_wide")
        expect_true(
            is.list(wide_val) && data.table::is.data.table(wide_val$EndUses)
        )
        expect_identical(wide_val$EndUses$electricity, 100.0)

        # Standardized errors across 0-row single ErrFile and multi-case list
        err_val <- targets::tar_read("err_branches")
        expect_true(data.table::is.data.table(err_val))
        expect_false(inherits(err_val, "ErrFile"))
        expect_identical(
            names(err_val),
            c(
                "case",
                "index",
                "envir_index",
                "envir",
                "level_index",
                "level",
                "message"
            )
        )
        expect_identical(err_val$case, "m1")
        expect_identical(err_val$level, "Warning")

        err_info_val <- targets::tar_read("err_info")
        expect_identical(err_info_val$case, "case_a")
        expect_identical(err_info_val$level, "Info")
    })
})

test_that("tar_eplus_errors() verifies real EnergyPlus job.json manifests end-to-end", {
    ver <- avail_test_eplus()
    idf_src <- eplusr::path_eplus_example(ver, "1ZoneUncontrolled.idf")
    skip_if_not(
        file.exists(idf_src),
        "Bundled 1ZoneUncontrolled.idf not found."
    )

    withr::local_options(list(eplustar.format_df = NULL))
    withr::local_envvar(c(TAR_ASK = "false"))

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
                    output = "minimal"
                ),
                tar_eplus_errors(err_warn, sim_base, info = FALSE),
                tar_eplus_errors(err_all, sim_base, info = TRUE)
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        err_warn <- targets::tar_read("err_warn")
        err_all <- targets::tar_read("err_all")
        expect_true(data.table::is.data.table(err_warn))
        expect_true(data.table::is.data.table(err_all))
        expect_identical(
            names(err_warn),
            c(
                "case",
                "index",
                "envir_index",
                "envir",
                "level_index",
                "level",
                "message"
            )
        )
        expect_gt(nrow(err_all), 0L)
        expect_true(all(err_all$case == "model"))

        # Multi-manifest vector without pattern = map() aborts cleanly
        expect_error(
            eplustar:::tar_eplus_extract__read_job(c(
                "data/sim/a/job.json",
                "data/sim/b/job.json"
            )),
            class = "eplustar_invalid_job"
        )

        # Verify manifest hash integrity check catches tampering on standalone read
        sim_files <- targets::tar_read("sim_base")
        err_file <- sim_files[grepl("\\.err$", sim_files)][[1L]]
        writeLines("tampered", err_file)
        expect_error(
            eplusr::read_job(
                sim_files[[1L]],
                validate = TRUE,
                verify = "error"
            ),
            "hash|verify|mismatch|modified|changed",
            ignore.case = TRUE
        )
    })
})

test_that("tar_eplus_data() and tar_eplus_tabular() extract real EnergyPlus SQL outputs when DuckDB sqlite is available", {
    ver <- avail_test_eplus()
    has_sqlite <- requireNamespace("duckdb", quietly = TRUE) &&
        isTRUE(tryCatch(
            {
                con <- duckdb::dbConnect(
                    suppressMessages(duckdb::duckdb()),
                    dbdir = ":memory:"
                )
                on.exit(
                    duckdb::dbDisconnect(con, shutdown = TRUE),
                    add = TRUE
                )
                duckdb::sql_exec("LOAD sqlite", conn = con)
                TRUE
            },
            error = function(e) FALSE
        ))
    skip_if_not(has_sqlite, "DuckDB sqlite extension is not installed.")
    idf_src <- eplusr::path_eplus_example(ver, "1ZoneUncontrolled.idf")
    skip_if_not(
        file.exists(idf_src),
        "Bundled 1ZoneUncontrolled.idf not found."
    )

    withr::local_options(list(eplustar.format_df = NULL))
    withr::local_envvar(c(TAR_ASK = "false"))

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
                    output = "minimal"
                ),
                tar_eplus_data(ts_out, sim_base),
                tar_eplus_tabular(tab_out, sim_base)
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")
        ts_out <- targets::tar_read("ts_out")
        tab_out <- targets::tar_read("tab_out")
        expect_true(data.table::is.data.table(ts_out) && nrow(ts_out) > 0L)
        expect_true(data.table::is.data.table(tab_out) && nrow(tab_out) > 0L)
    })
})

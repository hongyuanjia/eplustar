test_that("tar_eplus_idf() tracks external dependencies, caches cleanly, and invalidates on CSV edits", {
    use_mini_idd()

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        writeLines("10", "data-raw/sched.csv")
        write_fixture_idf(
            "data-raw/office.idf",
            sched_csv = "sched.csv",
            missing_csv = "optional-missing.csv"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_idf, "data-raw/office.idf"),
                tar_target(
                    sched_val,
                    readLines(seed_idf[2L])
                ),
                tar_eplus_idf(
                    seed_idf_only,
                    "data-raw/office.idf",
                    external = FALSE
                )
            )
        })

        # Initial build tracks primary .idf + existing .csv (ignoring missing)
        targets::tar_make(callr_function = NULL, reporter = "silent")

        tracked <- targets::tar_read("seed_idf")
        expect_identical(
            tracked,
            c("data-raw/office.idf", "data-raw/sched.csv")
        )
        expect_identical(targets::tar_read("sched_val"), "10")
        expect_identical(
            targets::tar_read("seed_idf_only"),
            "data-raw/office.idf"
        )

        # Second run with no file modifications skips all targets
        targets::tar_make(callr_function = NULL, reporter = "silent")
        prog_skip <- targets::tar_progress()
        expect_true(all(prog_skip$progress == "skipped"))

        # Editing ONLY the external CSV invalidates seed_idf & downstream, not external = FALSE
        writeLines("42", "data-raw/sched.csv")
        targets::tar_make(callr_function = NULL, reporter = "silent")
        prog_edit <- targets::tar_progress()
        status <- stats::setNames(prog_edit$progress, prog_edit$name)

        expect_identical(unname(status["seed_idf"]), "completed")
        expect_identical(unname(status["sched_val"]), "completed")
        expect_identical(unname(status["seed_idf_only"]), "skipped")
        expect_identical(targets::tar_read("sched_val"), "42")
    })
})

test_that("tar_eplus_idf() supports multiple IDF paths and upstream target expressions", {
    use_mini_idd()

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        writeLines("1", "data-raw/shared.csv")
        write_fixture_idf("data-raw/a.idf", sched_csv = "shared.csv")
        write_fixture_idf("data-raw/b.idf", sched_csv = "shared.csv")

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_target(idf_list, c("data-raw/a.idf", "data-raw/b.idf")),
                tar_eplus_idf(proto_idfs, idf_list)
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_identical(
            targets::tar_read("proto_idfs"),
            c("data-raw/a.idf", "data-raw/b.idf", "data-raw/shared.csv")
        )
    })
})

test_that("tar_eplus_epw() tracks weather files and invalidates on edits", {
    targets::tar_dir({
        write_fixture_epw(
            "data-raw/beijing.epw",
            content = "LOCATION,Beijing,v1"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
                tar_target(header, readLines(weather_epw, n = 1L))
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_identical(
            targets::tar_read("weather_epw"),
            "data-raw/beijing.epw"
        )
        expect_identical(targets::tar_read("header"), "LOCATION,Beijing,v1")

        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_true(all(targets::tar_progress()$progress == "skipped"))

        write_fixture_epw(
            "data-raw/beijing.epw",
            content = "LOCATION,Beijing,v2"
        )
        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_identical(targets::tar_read("header"), "LOCATION,Beijing,v2")
    })
})

test_that("tar_eplus_idf() and tar_eplus_epw() reject invalid inputs and reserved overrides", {
    expect_error(tar_eplus_idf(no_path), class = "eplustar_invalid_arg")
    expect_error(tar_eplus_epw(no_path), class = "eplustar_invalid_arg")
    expect_error(
        tar_eplus_idf(bad_fmt, "a.idf", format = "rds"),
        "fixed to",
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_epw(bad_fmt, "a.epw", format = "rds"),
        class = "eplustar_invalid_arg"
    )

    targets::tar_dir({
        writeLines("not an idf", "notes.txt")

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(tar_eplus_idf(missing_idf, "does-not-exist.idf"))
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "not found"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            list(tar_eplus_epw(wrong_ext, "notes.txt"))
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "\\.epw"
        )
    })
})

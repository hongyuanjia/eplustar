test_that("tar_eplus_transition() and tar_eplus_modify() chain pure model workflows and track measure edits", {
    use_mini_idd("24.1.0")
    use_mini_idd("24.2.0")

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        dir.create("R", recursive = TRUE)
        writeLines("10", "data-raw/sched.csv")
        write_fixture_idf(
            "data-raw/legacy.idf",
            sched_csv = "sched.csv",
            ver = "24.1",
            building = TRUE,
            building_name = "SeedOffice",
            north_axis = 0
        )

        # Measure 1 returns modified Idf; Measure 2 mutates in place and returns NULL
        writeLines(
            c(
                "set_north_axis <- function(idf, axis) {",
                "    idf$Building$set(north_axis = axis)",
                "    idf",
                "}",
                "rename_building <- function(idf, label) {",
                "    idf$Building$set(name = label)",
                "    NULL",
                "}"
            ),
            "R/measures.R"
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            tar_source()

            list(
                tar_eplus_idf(raw_idf, "data-raw/legacy.idf"),
                tar_eplus_transition(v242_idf, raw_idf, ver = "24.2"),
                tar_eplus_modify(
                    rot_idf,
                    v242_idf,
                    set_north_axis,
                    args = list(axis = 45)
                ),
                tar_eplus_modify(
                    final_idf,
                    rot_idf,
                    rename_building,
                    args = list(label = "RetrofittedOffice")
                )
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        v242_files <- targets::tar_read("v242_idf")
        rot_files <- targets::tar_read("rot_idf")
        final_files <- targets::tar_read("final_idf")

        expect_identical(
            v242_files,
            c(
                "data/models/v242_idf/v242_idf.idf",
                "data/models/v242_idf/sched.csv"
            )
        )
        expect_identical(
            rot_files,
            c(
                "data/models/rot_idf/rot_idf.idf",
                "data/models/rot_idf/sched.csv"
            )
        )
        expect_identical(
            final_files,
            c(
                "data/models/final_idf/final_idf.idf",
                "data/models/final_idf/sched.csv"
            )
        )

        # Verify upgraded version, sorted output, and chained mutations
        final_txt <- readLines(final_files[[1L]])
        expect_true(any(grepl("!-Option SortedOrder", final_txt, fixed = TRUE)))

        out_idf <- eplusr::read_idf(final_files[[1L]])
        expect_identical(as.character(out_idf$version()), "24.2.0")
        expect_identical(out_idf$Building$Name, "RetrofittedOffice")
        expect_identical(out_idf$Building$North_Axis, 45)

        # Re-running with no changes skips every target
        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_true(all(targets::tar_progress()$progress == "skipped"))

        # Editing measure function in R/measures.R invalidates downstream targets only
        writeLines(
            c(
                "set_north_axis <- function(idf, axis) {",
                "    idf$Building$set(north_axis = axis + 15)",
                "    idf",
                "}",
                "rename_building <- function(idf, label) {",
                "    idf$Building$set(name = label)",
                "    NULL",
                "}"
            ),
            "R/measures.R"
        )

        targets::tar_make(callr_function = NULL, reporter = "silent")
        prog <- targets::tar_progress()
        status <- stats::setNames(prog$progress, prog$name)

        expect_identical(
            unname(status[c("raw_idf", "v242_idf", "rot_idf", "final_idf")]),
            c("skipped", "skipped", "completed", "completed")
        )

        out_idf2 <- eplusr::read_idf(targets::tar_read("final_idf")[[1L]])
        expect_identical(out_idf2$Building$North_Axis, 60)
    })
})

test_that("tar_eplus_modify() supports dynamic branching with isolated directories and chaining", {
    use_mini_idd("24.2.0")

    targets::tar_dir({
        dir.create("data-raw", recursive = TRUE)
        writeLines("1", "data-raw/sched.csv")
        write_fixture_idf(
            "data-raw/seed.idf",
            sched_csv = "sched.csv",
            ver = "24.2",
            building = TRUE,
            building_name = "Base",
            north_axis = 0
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            set_axis <- function(idf, axis) {
                idf$Building$set(north_axis = axis)
                idf
            }
            tag_name <- function(idf) {
                ax <- idf$Building$North_Axis
                idf$Building$set(name = paste0("Case_", ax))
                idf
            }

            list(
                tar_eplus_idf(seed_idf, "data-raw/seed.idf"),
                tar_target(axes, c(0, 90)),
                tar_eplus_modify(
                    rot_cases,
                    seed_idf,
                    set_axis,
                    args = list(axis = axes),
                    pattern = map(axes)
                ),
                tar_eplus_modify(
                    named_cases,
                    rot_cases,
                    tag_name,
                    pattern = map(rot_cases)
                )
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        rot_all <- unname(targets::tar_read("rot_cases"))
        named_all <- unname(targets::tar_read("named_cases"))
        rot_idfs <- rot_all[grepl("\\.idf$", rot_all)]
        named_idfs <- named_all[grepl("\\.idf$", named_all)]

        expect_length(rot_idfs, 2L)
        expect_length(named_idfs, 2L)
        expect_identical(length(unique(dirname(rot_idfs))), 2L)
        expect_identical(length(unique(dirname(named_idfs))), 2L)

        # Each branch has its own isolated copied external CSV and transformed values
        expect_true(all(file.exists(file.path(
            dirname(named_idfs),
            "sched.csv"
        ))))
        names_out <- vapply(
            named_idfs,
            function(p) eplusr::read_idf(p)$Building$Name,
            character(1L),
            USE.NAMES = FALSE
        )
        expect_identical(names_out, c("Case_0", "Case_90"))
    })
})

test_that("tar_eplus_modify() enforces final, draft, and none validation gates before saving", {
    use_mini_idd("24.2.0")

    targets::tar_dir({
        write_fixture_idf(
            "data-raw/no_building.idf",
            ver = "24.2",
            building = FALSE
        )
        write_fixture_idf(
            "data-raw/valid.idf",
            ver = "24.2",
            building = TRUE
        )

        # Missing required Building object fails "final" before creating output file
        targets::tar_script({
            library(targets)
            library(eplustar)

            noop <- function(idf) idf

            list(
                tar_eplus_idf(seed_missing, "data-raw/no_building.idf"),
                tar_eplus_modify(
                    bad_final,
                    seed_missing,
                    noop,
                    validate = "final"
                )
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "missing_object"
        )
        expect_false(file.exists("data/models/bad_final/bad_final.idf"))

        # Same missing required object passes "draft", while out-of-range fails "draft"
        # and passes "none"
        targets::tar_script({
            library(targets)
            library(eplustar)

            noop <- function(idf) idf
            break_range <- function(idf) {
                eplusr::without_checking(
                    idf$Building$set(north_axis = 999)
                )
                idf
            }

            list(
                tar_eplus_idf(seed_missing, "data-raw/no_building.idf"),
                tar_eplus_idf(seed_valid, "data-raw/valid.idf"),
                tar_eplus_modify(
                    ok_draft,
                    seed_missing,
                    noop,
                    validate = "draft"
                ),
                tar_eplus_modify(
                    ok_none,
                    seed_valid,
                    break_range,
                    validate = "none"
                )
            )
        })
        targets::tar_make(callr_function = NULL, reporter = "silent")
        expect_true(file.exists(targets::tar_read("ok_draft")[[1L]]))
        expect_true(file.exists(targets::tar_read("ok_none")[[1L]]))

        targets::tar_script({
            library(targets)
            library(eplustar)

            break_range <- function(idf) {
                eplusr::without_checking(
                    idf$Building$set(north_axis = 999)
                )
                idf
            }

            list(
                tar_eplus_idf(seed_valid, "data-raw/valid.idf"),
                tar_eplus_modify(
                    bad_draft,
                    seed_valid,
                    break_range,
                    validate = "draft"
                )
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "invalid_range"
        )
        expect_false(file.exists("data/models/bad_draft/bad_draft.idf"))
    })
})

test_that("tar_eplus_modify() and tar_eplus_transition() handle copy_external = FALSE and nested/parent deps", {
    use_mini_idd("24.1.0")
    use_mini_idd("24.2.0")

    targets::tar_dir({
        dir.create("data-raw/sub", recursive = TRUE)
        dir.create("shared", recursive = TRUE)
        writeLines("7", "data-raw/sched.csv")
        writeLines("8", "data-raw/sub/nested.csv")
        writeLines("9", "shared/parent.csv")
        write_fixture_idf(
            "data-raw/office_v241.idf",
            sched_csv = c(
                "sched.csv",
                "sub/nested.csv",
                "../shared/parent.csv"
            ),
            ver = "24.1",
            building = TRUE
        )
        write_fixture_idf(
            "data-raw/office.idf",
            sched_csv = "sched.csv",
            ver = "24.2",
            building = TRUE
        )

        targets::tar_script({
            library(targets)
            library(eplustar)

            noop <- function(idf) idf

            list(
                tar_eplus_idf(seed_v241, "data-raw/office_v241.idf"),
                tar_eplus_idf(seed_v242, "data-raw/office.idf"),
                tar_eplus_transition(
                    trans_copy,
                    seed_v241,
                    ver = "24.2",
                    copy_external = TRUE
                ),
                tar_eplus_transition(
                    trans_nocopy,
                    seed_v241,
                    ver = "24.2",
                    copy_external = FALSE
                ),
                tar_eplus_modify(
                    mod_nocopy,
                    seed_v242,
                    noop,
                    copy_external = FALSE
                )
            )
        })

        expect_no_warning(
            targets::tar_make(callr_function = NULL, reporter = "silent")
        )

        expect_identical(
            targets::tar_read("trans_copy"),
            c(
                "data/models/trans_copy/trans_copy.idf",
                "data/models/trans_copy/nested.csv",
                "data/models/trans_copy/parent.csv",
                "data/models/trans_copy/sched.csv"
            )
        )
        # No orphaned nested subdirectory copied alongside flattened files
        expect_false(dir.exists("data/models/trans_copy/sub"))

        expect_identical(
            targets::tar_read("trans_nocopy"),
            c(
                "data/models/trans_nocopy/trans_nocopy.idf",
                "data-raw/sched.csv",
                "data-raw/sub/nested.csv",
                "shared/parent.csv"
            )
        )
        expect_identical(
            list.files("data/models/trans_nocopy"),
            "trans_nocopy.idf"
        )

        expect_identical(
            targets::tar_read("mod_nocopy"),
            c("data/models/mod_nocopy/mod_nocopy.idf", "data-raw/sched.csv")
        )
        expect_false(file.exists("data/models/mod_nocopy/sched.csv"))
    })
})

test_that("tar_eplus_modify() and tar_eplus_transition() reject invalid arguments and contracts", {
    expect_error(
        tar_eplus_modify(bad_fmt, seed_idf, identity, format = "rds"),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_transition(bad_fmt, seed_idf, ver = "24.2", format = "rds"),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_modify(no_idf, fun = identity),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_modify(no_fun, seed_idf),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_transition(no_ver, seed_idf),
        class = "eplustar_invalid_arg"
    )

    use_mini_idd("24.2.0")

    targets::tar_dir({
        write_fixture_idf("data-raw/a.idf", ver = "24.2", building = TRUE)
        write_fixture_idf("data-raw/b.idf", ver = "24.2", building = TRUE)

        # Invalid measure return value aborts with eplustar_invalid_measure
        targets::tar_script({
            library(targets)
            library(eplustar)

            bad_measure <- function(idf) "not-an-idf"

            list(
                tar_eplus_idf(seed_a, "data-raw/a.idf"),
                tar_eplus_modify(bad_out, seed_a, bad_measure)
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "must return an"
        )

        # Multiple primary IDFs without branching aborts cleanly
        targets::tar_script({
            library(targets)
            library(eplustar)

            noop <- function(idf) idf

            list(
                tar_eplus_idf(multi, c("data-raw/a.idf", "data-raw/b.idf")),
                tar_eplus_modify(bad_multi, multi, noop)
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "single primary"
        )

        # Invalid target version aborts in tar_eplus_transition()
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_eplus_idf(seed_a, "data-raw/a.idf"),
                tar_eplus_transition(bad_ver, seed_a, ver = NA_character_)
            )
        })
        expect_error(
            targets::tar_make(callr_function = NULL, reporter = "silent"),
            "non-missing EnergyPlus version"
        )
    })
})

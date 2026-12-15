test_that("use_eplustar() scaffolds a uvr Research Compendium with compliant .gitignore", {
    proj <- withr::local_tempdir(pattern = "eplustar-uvr-")

    res <- expect_invisible(use_eplustar(
        path = proj,
        eplus = c("24.2.0", "25.1.0"),
        r_version = "4.5.0",
        env_manager = "uvr"
    ))

    expect_identical(res$eplus, c("24.2.0", "25.1.0"))
    expect_identical(res$r_version, "4.5.0")
    expect_identical(res$env_manager, "uvr")
    expect_identical(res$skipped, character(0L))
    expect_identical(
        res$created,
        c(
            ".eplus-version",
            ".gitignore",
            "_targets.R",
            "R/measures.R",
            "README.md",
            "uvr.toml"
        )
    )

    # Required directory structure exists
    expect_true(all(dir.exists(file.path(
        proj,
        c("R", "data-raw", "data/figures", "data/tables")
    ))))

    # .eplus-version contains exact versions one per line
    expect_identical(
        readLines(file.path(proj, ".eplus-version")),
        c("24.2.0", "25.1.0")
    )

    # .gitignore MUST ignore .eplus/, data/models/, data/sim/ and omit _targets/ and .Renviron
    expect_identical(
        readLines(file.path(proj, ".gitignore")),
        c(".eplus/", "data/models/", "data/sim/")
    )

    # uvr.toml uses canonical top-level [dependencies] table and pinned R version
    uvr_txt <- paste(readLines(file.path(proj, "uvr.toml")), collapse = "\n")
    expect_true(grepl('r_version = ">=4.5.0"', uvr_txt, fixed = TRUE))
    expect_true(grepl("[dependencies]", uvr_txt, fixed = TRUE))
    expect_true(grepl(
        'eplustar = { git = "hongyuanjia/eplustar" }',
        uvr_txt,
        fixed = TRUE
    ))
    expect_true(grepl(basename(proj), uvr_txt, fixed = TRUE))

    # README lists all pinned EnergyPlus versions and uvr workflow
    readme_txt <- paste(
        readLines(file.path(proj, "README.md")),
        collapse = "\n"
    )
    expect_true(grepl("uvr lock && uvr sync", readme_txt, fixed = TRUE))
    expect_true(grepl("24.2.0, 25.1.0", readme_txt, fixed = TRUE))

    # Generated R files parse cleanly
    expect_no_error(parse(file.path(proj, "_targets.R")))
    expect_no_error(parse(file.path(proj, "R/measures.R")))

    # Re-running with overwrite = FALSE preserves existing files
    writeLines("# custom", file.path(proj, "R/measures.R"))
    res_skip <- use_eplustar(path = proj, eplus = "25.1.0", overwrite = FALSE)
    expect_identical(res_skip$created, character(0L))
    expect_identical(readLines(file.path(proj, "R/measures.R")), "# custom")

    # overwrite = TRUE regenerates scaffold files
    res_over <- use_eplustar(path = proj, eplus = "25.1.0", overwrite = TRUE)
    expect_identical(res_over$skipped, character(0L))
    expect_identical(readLines(file.path(proj, ".eplus-version")), "25.1.0")
})

test_that("use_eplustar() supports env_manager = 'renv', default eplus = NULL, and validates arguments", {
    proj <- withr::local_tempdir(pattern = "eplustar-renv-")

    res <- use_eplustar(
        path = proj,
        eplus = "25.1.0",
        env_manager = "renv"
    )
    expect_identical(res$env_manager, "renv")
    expect_false(file.exists(file.path(proj, "uvr.toml")))
    readme_txt <- paste(
        readLines(file.path(proj, "README.md")),
        collapse = "\n"
    )
    expect_true(grepl("renv::init()", readme_txt, fixed = TRUE))
    expect_true(grepl("renv::restore()", readme_txt, fixed = TRUE))
    expect_true(grepl("renv.lock", readme_txt, fixed = TRUE))

    # eplus = NULL auto-detects installed EnergyPlus or aborts cleanly if none found
    proj_auto <- withr::local_tempdir(pattern = "eplustar-auto-")
    if (length(eplusr::avail_eplus())) {
        res_auto <- use_eplustar(path = proj_auto, eplus = NULL)
        expect_identical(
            res_auto$eplus,
            as.character(eplusr::avail_eplus()[[length(eplusr::avail_eplus())]])
        )
    }
    empty_cache <- withr::local_tempdir(pattern = "eplustar-empty-cache-")
    expect_error(
        withr::with_envvar(
            c(
                EPLUSR_STRICT = "true",
                EPLUSR_EPLUS_DIRS = "",
                EPLUSR_CACHE_DIR = empty_cache
            ),
            use_eplustar(path = proj_auto, eplus = NULL)
        ),
        class = "eplustar_invalid_arg"
    )

    # Invalid arguments abort cleanly with accurate argument names
    expect_error(
        use_eplustar(path = proj, eplus = "25.1"),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        use_eplustar(path = proj, eplus = 25.1),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        use_eplustar(path = proj, eplus = "999.0.0"),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        use_eplustar(path = proj, r_version = "not-a-ver"),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        use_eplustar(path = ""),
        "`path`"
    )

    f_existing <- file.path(proj, "README.md")
    expect_error(
        use_eplustar(path = f_existing),
        class = "eplustar_invalid_arg"
    )
})

test_that("scaffolded compendium runs targets::tar_make() end-to-end when EnergyPlus is available", {
    ver <- avail_test_eplus()
    idf_src <- eplusr::path_eplus_example(ver, "1ZoneUncontrolled.idf")
    skip_if_not(
        file.exists(idf_src),
        "Bundled 1ZoneUncontrolled.idf not found."
    )

    cfg <- eplusr::eplus_config(ver)
    proj <- withr::local_tempdir(pattern = "eplustar-live-")

    use_eplustar(path = proj, eplus = ver)
    file.copy(idf_src, file.path(proj, "data-raw/seed.idf"))

    withr::with_dir(proj, {
        withr::with_envvar(
            c(
                TAR_ASK = "false",
                EPLUSR_EPLUS_DIRS = cfg$dir,
                EPLUSR_EPLUS_VERSIONS = ver,
                EPLUSR_STRICT = "true"
            ),
            {
                targets::tar_make(callr_function = NULL, reporter = "silent")

                sim_files <- targets::tar_read("sim_base")
                expect_identical(sim_files[[1L]], "data/sim/sim_base/job.json")
                expect_true(inherits(
                    eplusr::read_job(
                        sim_files[[1L]],
                        validate = TRUE,
                        verify = "error"
                    ),
                    "EplusJob"
                ))

                errs <- targets::tar_read("sim_errors")
                expect_true(data.table::is.data.table(errs))
            }
        )
    })
})

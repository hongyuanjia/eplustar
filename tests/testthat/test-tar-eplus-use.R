test_that("tar_eplus_use() forwards arguments and configures format_df option", {
    withr::local_options(list(eplustar.format_df = NULL))

    captured <- NULL
    fake_meta <- data.table::data.table(
        version = "24.2.0",
        dir = "/fake/eplus",
        source = "cache"
    )

    testthat::local_mocked_bindings(
        tar_eplus_use__sync_eplus = function(path, ver, install, strict) {
            captured <<- list(
                path = path,
                ver = ver,
                install = install,
                strict = strict
            )
            fake_meta
        }
    )

    fmt <- tar_eplus_format_parquet(compression = "gzip")
    out <- expect_invisible(
        tar_eplus_use(
            ver = "24.2.0",
            path = ".",
            strict = TRUE,
            install = FALSE,
            format_df = fmt
        )
    )

    expect_identical(out, fake_meta)
    expect_identical(
        captured,
        list(path = ".", ver = "24.2.0", install = FALSE, strict = TRUE)
    )
    expect_identical(getOption("eplustar.format_df"), fmt)
})

test_that("tar_eplus_use() validates arguments before calling sync_eplus()", {
    expect_error(tar_eplus_use(strict = "yes"))
    expect_error(tar_eplus_use(install = 1L))
    expect_error(tar_eplus_use(path = ""))
    expect_error(tar_eplus_use(format_df = ""))
})

test_that("tar_eplus_use() errors cleanly when installed eplusr lacks sync_eplus()", {
    skip_if(
        exists("sync_eplus", envir = asNamespace("eplusr"), inherits = FALSE),
        "Installed eplusr provides sync_eplus()"
    )

    withr::local_options(list(eplustar.format_df = "rds"))

    expect_error(
        tar_eplus_use(format_df = "qs"),
        class = "eplustar_eplusr_version"
    )
    # Option must not be mutated if synchronization fails
    expect_identical(getOption("eplustar.format_df"), "rds")
})

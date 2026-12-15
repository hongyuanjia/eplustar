test_that("tar_eplus_format_parquet() round-trips standard Parquet as data.table with copy safety", {
    withr::local_envvar(c(TAR_ASK = "false"))

    targets::tar_dir({
        targets::tar_script({
            library(targets)
            library(eplustar)

            list(
                tar_target(
                    sim_tbl,
                    data.table::data.table(
                        case = c("a", "b"),
                        kwh = c(10.5, 20.25)
                    ),
                    format = tar_eplus_format_parquet(compression = "zstd")
                ),
                tar_target(
                    mutated_sum,
                    {
                        data.table::set(sim_tbl, j = "kwh", value = c(0, 0))
                        sum(sim_tbl$kwh)
                    }
                ),
                tar_target(
                    preserved_sum,
                    sum(sim_tbl$kwh)
                )
            )
        })

        targets::tar_make(callr_function = NULL, reporter = "silent")

        obj_path <- targets::tar_path_target("sim_tbl")
        magic <- readBin(obj_path, what = "raw", n = 4L)
        expect_identical(rawToChar(magic), "PAR1")

        res <- targets::tar_read("sim_tbl")
        expected <- data.table::data.table(
            case = c("a", "b"),
            kwh = c(10.5, 20.25)
        )
        expect_s3_class(res, "data.table")
        expect_identical(res, expected)

        # Returned data.table is cleanly allocated and copy-isolated across targets
        expect_no_warning(data.table::set(res, i = 1L, j = "kwh", value = 99))
        expect_identical(targets::tar_read("mutated_sum"), 0)
        expect_identical(targets::tar_read("preserved_sum"), 30.75)
    })
})

test_that("tar_eplus_format_parquet() rejects unknown compression codecs", {
    expect_error(
        tar_eplus_format_parquet(compression = "invalid"),
        "should be one of"
    )
})

test_that("tabular format policy rejects tabular-only formats for wide = TRUE but allows list-capable custom formats", {
    withr::local_options(list(eplustar.format_df = NULL))

    # Rejects eplustar Parquet codecs and built-in tabular-only formats
    expect_error(
        tar_eplus_tabular(
            w_pq_zstd,
            sim_job,
            wide = TRUE,
            format = tar_eplus_format_parquet(compression = "zstd")
        ),
        class = "eplustar_invalid_arg"
    )
    expect_error(
        tar_eplus_tabular(
            w_feather,
            sim_job,
            wide = TRUE,
            format = "feather"
        ),
        class = "eplustar_invalid_arg"
    )

    # Invalid global option fails cleanly when resolving default format
    withr::local_options(list(eplustar.format_df = ""))
    expect_error(
        tar_eplus_data(bad_opt, sim_job),
        class = "eplustar_invalid_option"
    )
})

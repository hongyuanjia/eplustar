# Package-private cache holding the serialized strings of tar_eplus_format_parquet()
tar_eplus_format__cache <- new.env(parent = emptyenv())

# Supported Parquet compression codecs derived from tar_eplus_format_parquet()
tar_eplus_format__compressions <- function() {
    eval(formals(tar_eplus_format_parquet)$compression)
}

# Validate that a targets storage format specification is a non-empty string
tar_eplus_format__assert_valid <- function(
    format,
    arg = "format",
    call = rlang::caller_env()
) {
    if (!checkmate::test_string(format, na.ok = FALSE, min.chars = 1L)) {
        eplustar__abort(
            "{.arg {arg}} must be a single non-empty character storage format.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    invisible(format)
}

# Resolve the active default targets storage format for tabular extraction
tar_eplus_format__default <- function(call = rlang::caller_env()) {
    opt <- getOption("eplustar.format_df", default = NULL)
    if (is.null(opt)) {
        return(tar_eplus_format_parquet())
    }

    if (!checkmate::test_string(opt, na.ok = FALSE, min.chars = 1L)) {
        eplustar__abort(
            "Option {.code eplustar.format_df} must be a single non-empty character string or {.code NULL}.",
            class = "eplustar_invalid_option",
            call = call
        )
    }

    opt
}

# Store the global default tabular extraction format option (assumes pre-validated)
tar_eplus_format__set_default <- function(format_df) {
    options(eplustar.format_df = format_df)
    invisible(format_df)
}

# Return cached tar_eplus_format_parquet() strings for exact tabular-only matching
tar_eplus_format__parquet_signatures <- function() {
    if (!exists("parquet", envir = tar_eplus_format__cache, inherits = FALSE)) {
        tar_eplus_format__cache$parquet <- vapply(
            tar_eplus_format__compressions(),
            tar_eplus_format_parquet,
            character(1L)
        )
    }
    tar_eplus_format__cache$parquet
}

# Identify storage formats restricted to rectangular data.frame/data.table values
tar_eplus_format__is_tabular_only <- function(format) {
    if (!checkmate::test_string(format, na.ok = FALSE, min.chars = 1L)) {
        return(FALSE)
    }

    builtin_tabular <- c("parquet", "feather", "fst", "fst_dt", "fst_tbl")
    if (format %in% builtin_tabular) {
        return(TRUE)
    }

    # Match cached eplustar Parquet formats exactly so user-supplied
    # list-capable custom targets::tar_format() values remain permitted
    format %in% tar_eplus_format__parquet_signatures()
}

# Guard wide tabular extraction against tabular-only storage formats
tar_eplus_format__assert_list_capable <- function(
    format,
    call = rlang::caller_env()
) {
    tar_eplus_format__assert_valid(format, arg = "format", call = call)

    if (tar_eplus_format__is_tabular_only(format)) {
        eplustar__abort(
            c(
                "{.code wide = TRUE} in {.fn tar_eplus_tabular} returns a named list of {.cls data.table}s and cannot be stored with a tabular-only format.",
                "i" = "Pass a list-capable format such as {.code format = \"rds\"} or {.code format = \"qs\"} when using {.code wide = TRUE}."
            ),
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    invisible(format)
}

#' Parquet Storage Format Returning `data.table`
#'
#' Creates a custom [targets::tar_format()] specification that serializes
#' tabular targets as standard Apache Parquet files using
#' [nanoparquet::write_parquet()] and reads them directly back as
#' [data.table::data.table] objects via [nanoparquet::read_parquet()] and
#' [data.table::setDT()].
#'
#' Unlike `targets`' built-in `format = "parquet"` (which requires `arrow`),
#' this format uses lightweight `nanoparquet` with zero C++ `arrow` runtime
#' dependency and deep-copies `data.table` objects across in-memory target
#' handoffs via [data.table::copy()] so in-place modifications in one target
#' cannot mutate another.
#'
#' Note that recent versions of `targets` prompt before reading stores that
#' contain custom `tar_format()` code; in trusted non-interactive sessions (such
#' as CI), set `TAR_ASK = "false"`.
#'
#' @param compression Character scalar specifying the Parquet compression
#'   codec passed to [nanoparquet::write_parquet()]. One of `"snappy"`
#'   (default), `"gzip"`, `"zstd"`, or `"uncompressed"`.
#'
#' @return A character scalar returned by [targets::tar_format()], suitable for
#'   the `format` argument of [targets::tar_target()],
#'   [targets::tar_option_set()], or `options(eplustar.format_df = ...)`.
#'
#' @examples
#' fmt <- tar_eplus_format_parquet()
#' fmt_zstd <- tar_eplus_format_parquet(compression = "zstd")
#'
#' @export
tar_eplus_format_parquet <- function(
    compression = c("snappy", "gzip", "zstd", "uncompressed")
) {
    compression <- match.arg(compression)

    targets::tar_format(
        read = function(path) {
            data.table::setDT(nanoparquet::read_parquet(path))
        },
        write = function(object, path) {
            nanoparquet::write_parquet(
                object,
                file = path,
                compression = compression
            )
        },
        convert = function(object) {
            if (is.null(object)) {
                return(NULL)
            }
            if (!is.data.frame(object)) {
                stop(
                    "tar_eplus_format_parquet() requires a data.frame or data.table, not '",
                    class(object)[[1L]],
                    "'. Use format = \"rds\" for list targets.",
                    call. = FALSE
                )
            }
            data.table::as.data.table(object)
        },
        copy = function(object) {
            if (is.null(object)) {
                return(NULL)
            }
            data.table::copy(object)
        },
        substitute = list(compression = compression)
    )
}

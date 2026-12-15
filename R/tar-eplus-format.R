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

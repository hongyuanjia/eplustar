# Parquet Storage Format Returning `data.table`

Creates a custom
[`targets::tar_format()`](https://docs.ropensci.org/targets/reference/tar_format.html)
specification that serializes tabular targets as standard Apache Parquet
files using
[`nanoparquet::write_parquet()`](https://nanoparquet.r-lib.org/reference/write_parquet.html)
and reads them directly back as
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
objects via
[`nanoparquet::read_parquet()`](https://nanoparquet.r-lib.org/reference/read_parquet.html)
and
[`data.table::setDT()`](https://rdrr.io/pkg/data.table/man/setDT.html).

## Usage

``` r
tar_eplus_format_parquet(
  compression = c("snappy", "gzip", "zstd", "uncompressed")
)
```

## Arguments

- compression:

  Character scalar specifying the Parquet compression codec passed to
  [`nanoparquet::write_parquet()`](https://nanoparquet.r-lib.org/reference/write_parquet.html).
  One of `"snappy"` (default), `"gzip"`, `"zstd"`, or `"uncompressed"`.

## Value

A character scalar returned by
[`targets::tar_format()`](https://docs.ropensci.org/targets/reference/tar_format.html),
suitable for the `format` argument of
[`targets::tar_target()`](https://docs.ropensci.org/targets/reference/tar_target.html),
[`targets::tar_option_set()`](https://docs.ropensci.org/targets/reference/tar_option_set.html),
or `options(eplustar.format_df = ...)`.

## Details

Unlike `targets`' built-in `format = "parquet"` (which requires
`arrow`), this format uses lightweight `nanoparquet` with zero C++
`arrow` runtime dependency and deep-copies `data.table` objects across
in-memory target handoffs via
[`data.table::copy()`](https://rdrr.io/pkg/data.table/man/copy.html) so
in-place modifications in one target cannot mutate another.

Note that recent versions of `targets` prompt before reading stores that
contain custom
[`tar_format()`](https://docs.ropensci.org/targets/reference/tar_format.html)
code; in trusted non-interactive sessions (such as CI), set
`TAR_ASK = "false"`.

## Examples

``` r
fmt <- tar_eplus_format_parquet()
fmt_zstd <- tar_eplus_format_parquet(compression = "zstd")
```

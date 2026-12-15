# eplustar 0.0.0.9000

* Initial package scaffold and M1 target factories:
  * `tar_eplus_format_parquet()` for lightweight Parquet + `data.table` target storage via `nanoparquet`.
  * `tar_eplus_use()` for strict EnergyPlus environment binding via `eplusr::sync_eplus()` and global tabular format configuration (`options(eplustar.format_df = ...)`).
  * `tar_eplus_idf()` and `tar_eplus_epw()` for file-tracked EnergyPlus model (including external dependencies) and weather inputs.

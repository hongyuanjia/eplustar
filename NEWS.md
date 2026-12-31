# eplustar 0.0.0.9000

* Initial release candidate of `eplustar` with full Targetopia factory coverage and Research Compendium scaffolding:
  * **Environment & storage**: `tar_eplus_use()` (strict `.eplus-version` binding via `eplusr::sync_eplus()`) and `tar_eplus_format_parquet()` (lightweight `nanoparquet` + `data.table` storage with deep-copy safety).
  * **Input tracking**: `tar_eplus_idf()` (automatic external dependency discovery) and `tar_eplus_epw()`.
  * **Model transformation & upgrades**: `tar_eplus_modify()` (static AST tracking of measure functions, validation gates, branch-isolated outputs) and `tar_eplus_transition()` (pure-R version upgrades with detached external dependency resolution).
  * **Simulation execution**: `tar_eplus_run()`, `tar_eplus_group()`, and `tar_eplus_param()` with isolated branch directories, scalar EnergyPlus version verification, `output` profiles, `backend` forwarding, `strict_severe` gates, and dual-layer `job.json` self-healing.
  * **Result extraction & auditing**: `tar_eplus_data()`, `tar_eplus_tabular()`, and `tar_eplus_errors()` backed by verified `eplusr::read_job(..., verify = "error")` manifests and `data.table` Parquet caching.
  * **Project scaffolding**: `use_eplustar()` for standardized `rig proj` (`rproj.toml`, default) / `uvr` / `renv` EnergyPlus Research Compendia.

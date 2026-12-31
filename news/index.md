# Changelog

## eplustar 0.0.0.9000

- Initial release candidate of `eplustar` with full Targetopia factory
  coverage and Research Compendium scaffolding:
  - **Environment & storage**:
    [`tar_eplus_use()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_use.md)
    (strict `.eplus-version` binding via
    [`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html))
    and
    [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md)
    (lightweight `nanoparquet` + `data.table` storage with deep-copy
    safety).
  - **Input tracking**:
    [`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md)
    (automatic external dependency discovery) and
    [`tar_eplus_epw()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_epw.md).
  - **Model transformation & upgrades**:
    [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
    (static AST tracking of measure functions, validation gates,
    branch-isolated outputs) and
    [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md)
    (pure-R version upgrades with detached external dependency
    resolution).
  - **Simulation execution**:
    [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md),
    [`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md),
    and
    [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
    with isolated branch directories, scalar EnergyPlus version
    verification, `output` profiles, `backend` forwarding,
    `strict_severe` gates, and dual-layer `job.json` self-healing.
  - **Result extraction & auditing**:
    [`tar_eplus_data()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_data.md),
    [`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md),
    and
    [`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md)
    backed by verified `eplusr::read_job(..., verify = "error")`
    manifests and `data.table` Parquet caching.
  - **Project scaffolding**:
    [`use_eplustar()`](https://hongyuanjia.github.io/eplustar/reference/use_eplustar.md)
    for standardized `rig proj` (`rproj.toml`, default) / `uvr` / `renv`
    EnergyPlus Research Compendia.

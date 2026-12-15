# Reproducible EnergyPlus Pipelines with eplustar

`eplustar` turns [EnergyPlus](https://energyplus.net/) building energy
simulation studies built with
[`eplusr`](https://hongyuanjia.github.io/eplusr/) into incremental,
self-healing [`targets`](https://docs.ropensci.org/targets/) pipelines
and standardized Research Compendia.

## The Zero-R6 Boundary Contract

`eplusr` core objects (`Idf`, `Epw`, `EplusJob`, `EplusGroupJob`,
`ParametricJob`) are R6 reference objects backed by mutable internal
`data.table` state. In `eplustar`, R6 objects live strictly inside
target execution bodies and are **never** serialized across target
boundaries:

- **Input, transformation, and simulation targets** exchange tracked
  file vectors (`format = "file"`).
- **Extraction targets**
  ([`tar_eplus_data()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_data.md),
  [`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md),
  [`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md))
  return pure value-semantic `data.table` objects stored as standard
  Apache Parquet files via
  [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md).

## 1. Scaffolding a Research Compendium

Start a new study with
[`use_eplustar()`](https://hongyuanjia.github.io/eplustar/reference/use_eplustar.md):

``` r

library(eplustar)

use_eplustar(
    path = "my-bes-study",
    eplus = "25.1.0",
    env_manager = "uvr"
)
```

This creates a portable directory layout:

``` text
my-bes-study/
├── .eplus-version      # Pinned exact EnergyPlus version(s)
├── .gitignore          # Ignores .eplus/, data/models/, data/sim/
├── uvr.toml            # Pinned R version and R package declarations
├── _targets.R          # Declarative targets + eplustar pipeline
├── README.md           # Reproduction steps for collaborators & reviewers
├── R/
│   └── measures.R      # Pure eplusr measures loaded by tar_source()
├── data-raw/           # Immutable seed .idf, .epw, and external CSV inputs
└── data/
    ├── figures/        # Publication figures
    └── tables/         # Publication tables
```

Notice that `.gitignore` intentionally omits `_targets/` (managed by
`targets`’s own `_targets/.gitignore`) and `.Renviron` (safe for
non-sensitive project settings such as `TZ=UTC` or
`EPLUSR_STRICT=true`).

On a fresh machine, collaborators reproduce the study in three commands:

``` bash
uvr sync
uvr run Rscript -e "eplusr::sync_eplus()"
uvr run Rscript -e "targets::tar_make()"
```

## 2. Pure Model Chaining and Version Upgrades

Model preparation can be cached and validated independently of
simulations:

``` r

# _targets.R
library(targets)
library(eplustar)

tar_eplus_use()
tar_source()

list(
    tar_eplus_idf(raw_idf, "data-raw/prototype_v24_1.idf"),
    tar_eplus_transition(v25_idf, raw_idf, ver = "25.1.0"),
    tar_eplus_modify(
        env_idf,
        v25_idf,
        upgrade_envelope,
        validate = "final"
    ),
    tar_eplus_modify(
        final_idf,
        env_idf,
        apply_measured_schedules,
        args = list(scale = 1.05),
        validate = "final"
    )
)
```

- **What are `v25_idf` and `env_idf`, and how are they stored?** Neither
  target holds an
  [`eplusr::Idf`](https://hongyuanjia.github.io/eplusr/reference/Idf.html)
  R6 object. Both are `targets` file targets (`format = "file"`) whose R
  value is a **character vector of portable relative file paths**
  (primary `.idf` first, followed by sorted existing external
  dependencies):

  ``` r

  targets::tar_read(v25_idf)
  #> [1] "data/models/v25_idf/v25_idf.idf" "data/models/v25_idf/sched.csv"

  targets::tar_read(env_idf)
  #> [1] "data/models/env_idf/env_idf.idf" "data/models/env_idf/sched.csv"
  ```

  Internally, the `.idf` and copied external files live on disk in
  isolated directories (`data/models/<target_name>/` or
  `data/models/<branch_name>/` under dynamic branching) — they are
  **not** duplicated into `_targets/objects/`. Instead,
  `_targets/meta/meta` records only the file path vector and content
  hashes. When `env_idf` runs,
  [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
  extracts `v25_idf[1L]`, temporarily opens an in-memory
  [`eplusr::Idf`](https://hongyuanjia.github.io/eplusr/reference/Idf.html)
  with `read_idf()`, calls `upgrade_envelope(idf)`, validates the model,
  writes the new `.idf` (`save_format = "sorted"`,
  `copy_external = TRUE`) to `data/models/env_idf/`, immediately
  discards the R6 `Idf`, and returns the new path vector.

- Editing any external file referenced by `raw_idf` (`Schedule:File`
  CSV, `Table:Lookup`, FMU, `PythonPlugin`, EPMacro `##include`)
  invalidates `raw_idf` and rebuilds downstream models automatically.

- Editing `upgrade_envelope()` in `R/measures.R` invalidates `env_idf`
  and `final_idf` while keeping `raw_idf` and `v25_idf` cached.

## 3. Dynamic Branching Parametric Workflows

For small-to-medium parametric studies where each case benefits from
individual caching and `crew` parallelism, combine
[`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
and
[`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md)
with `pattern = map(...)`:

``` r

library(targets)
library(eplustar)

tar_eplus_use(format_df = tar_eplus_format_parquet(compression = "zstd"))
tar_source()

list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_epw(
        epw_files,
        c("data-raw/beijing.epw", "data-raw/shanghai.epw")
    ),
    tar_target(
        cases,
        data.table::CJ(sp = c(24, 26, 28), epw = epw_files)
    ),
    tar_eplus_modify(
        case_idf,
        seed_idf,
        set_cooling_sp,
        args = list(sp = cases$sp),
        pattern = map(cases)
    ),
    tar_eplus_run(
        sim_job,
        case_idf,
        cases$epw,
        output = "minimal",
        pattern = map(case_idf, cases)
    ),
    tar_eplus_data(
        energy_dt,
        sim_job,
        variable = "Electricity:Facility",
        environment_name = "RUN PERIOD 1",
        all = TRUE,
        pattern = map(sim_job)
    ),
    tar_eplus_errors(sim_err, sim_job, pattern = map(sim_job))
)
```

## 4. Grouped Multi-Prototype and Large-Scale Parametric Sweeps

`eplustar` maintains 1-to-1 symmetry with `eplusr`’s three job engines:

- **[`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md)**
  ([`eplusr::eplus_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusJob.html),
  default `snapshot = FALSE`): single cases and dynamic branches.
- **[`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md)**
  ([`eplusr::group_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusGroupJob.html),
  default `snapshot = FALSE`): heterogeneous or cross-version batches in
  one target.
- **[`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)**
  ([`eplusr::param_job()`](https://hongyuanjia.github.io/eplusr/reference/ParametricJob.html),
  default `snapshot = TRUE`): large sweeps of fast cases using
  `measure` + `args` or `param = function(pj) pj$param(...)` with
  `output = "bare"`.

``` r

list(
    tar_eplus_idf(proto_idfs, c("data-raw/office.idf", "data-raw/retail.idf")),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
    tar_eplus_group(proto_sim, proto_idfs, weather_epw, output = "minimal"),
    tar_eplus_tabular(
        proto_eui,
        proto_sim,
        report_name = "AnnualBuildingUtilityPerformanceSummary",
        table_name = "End Uses"
    ),
    tar_eplus_param(
        sweep_sim,
        proto_idfs[1L],
        weather_epw,
        measure = set_cooling_sp,
        args = list(sp = seq(22, 28, by = 1)),
        output = "bare"
    )
)
```

## 5. Dual-Layer Self-Healing and Archival Verification

Every simulation target writes a portable `job.json` manifest at index
`1L` (`relative = TRUE`, `hash = TRUE`, `root = getwd()`) alongside all
output files under `format = "file"`:

1.  **Live self-healing**: deleting or corrupting any `.sql`, `.err`, or
    `job.json` file on disk invalidates that target/branch on the next
    [`targets::tar_make()`](https://docs.ropensci.org/targets/reference/tar_make.html),
    automatically re-running only the damaged case.
2.  **Standalone archival verification & zero-rerun reuse**: archived
    `data/sim/` directories can be verified independently of `_targets/`
    via
    `eplusr::read_job("data/sim/sim_base/job.json", validate = TRUE, verify = "error")`,
    and all extraction factories enforce `verify = "error"` before
    reading data. When sharing a completed study snapshot (for example
    via Zenodo, OSF, or a `targets` cloud store), archive both
    `_targets/` and `data/sim/` so reviewers can restore the environment
    and run
    [`targets::tar_make()`](https://docs.ropensci.org/targets/reference/tar_make.html)
    to skip completed simulations while still verifying file hashes.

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
    env_manager = "rig"
)
```

Key arguments of
[`use_eplustar()`](https://hongyuanjia.github.io/eplustar/reference/use_eplustar.md):

- **`path`** (default `"."`): target directory for the Research
  Compendium. Created recursively if it does not yet exist; aborts if
  `path` points to an existing regular file.
- **`eplus`** (default `NULL`): character or `numeric_version` vector of
  exact `major.minor.patch` EnergyPlus version(s) written to
  `.eplus-version` (one per line, validated via
  [`eplusr::parse_eplus_ver()`](https://hongyuanjia.github.io/eplusr/reference/parse_eplus_ver.html)).
  For multi-version studies, pass a vector such as
  `c("24.2.0", "25.1.0")`. When `NULL`, defaults to the newest installed
  version returned by
  [`eplusr::avail_eplus()`](https://hongyuanjia.github.io/eplusr/reference/use_eplus.html)
  (or aborts if no EnergyPlus installation is detected).
- **`r_version`** (default `NULL`): R version string (for example
  `"4.6.1"`) recorded in `rproj.toml` / `uvr.toml` and `README.md`.
  Defaults to the active R session version.
- **`env_manager`** (default `"rig"`): selects the R environment manager
  template—`"rig"` (generates `rproj.toml` for `rig proj` with fixed
  cross-platform lock targets and `rig` setup/restore commands), `"uvr"`
  (generates `uvr.toml` and `uvr` commands), or `"renv"` (omits TOML
  manifests and populates `renv::init()` / `renv::restore()`
  instructions in `README.md`).
- **`overwrite`** (default `FALSE`): when `FALSE`, existing files are
  left untouched and reported in `$skipped`; set `TRUE` to regenerate
  scaffold files.

[`use_eplustar()`](https://hongyuanjia.github.io/eplustar/reference/use_eplustar.md)
invisibly returns a list (`path`, `created`, `skipped`, `eplus`,
`r_version`, `env_manager`) and initializes this portable directory
layout:

``` text
my-bes-study/
├── .eplus-version      # Pinned exact EnergyPlus version(s)
├── .gitignore          # Ignores .eplus/, data/models/, data/sim/, .rvenv/, .Renviron.rig
├── rproj.toml          # Pinned R version and R package declarations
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
`targets`’s own `_targets/.gitignore`) and `.Renviron` (committed under
`rig proj`, and safe for non-sensitive project settings such as `TZ=UTC`
or `EPLUSR_STRICT=true`; local secrets go in `.Renviron.rig`).

First-time setup locks dependencies and generates `.Renviron` and
`.rvenvlib/` (commit `rproj.lock`, `.Renviron`, and `.rvenvlib/` to
Git):

``` bash
cd my-bes-study
rig proj lock && rig proj sync
rig run Rscript -e "eplusr::sync_eplus()"
# Place your seed model at data-raw/seed.idf, then run the pipeline
rig run Rscript -e "targets::tar_make()"
```

On a fresh machine, collaborators reproduce the locked study in three
commands:

``` bash
rig proj sync --locked
rig run Rscript -e "eplusr::sync_eplus()"
rig run Rscript -e "targets::tar_make()"
```

## 2. Pure Model Chaining, Measures, and Version Upgrades

Model preparation can be cached and validated independently of
simulations. Define pure measure functions in `R/measures.R` following
`eplusr` conventions: each measure takes an
[`eplusr::Idf`](https://hongyuanjia.github.io/eplusr/reference/Idf.html)
as its first argument and returns the modified `Idf` (or mutates `idf`
in place and returns `NULL`):

``` r

# R/measures.R
upgrade_envelope <- function(idf) {
    idf$set(
        `Material:NoMass` = list(
            RoofInsulation = list(thermal_resistance = 5.5)
        )
    )
    idf
}

apply_measured_schedules <- function(idf, scale = 1.0) {
    idf$Building$set(north_axis = 0)
    # Additional schedule adjustments using `scale` ...
    idf
}
```

Then chain
[`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md),
[`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md),
and
[`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
in `_targets.R`:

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

- Because
  [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
  keeps the `fun` symbol directly in the target command AST, editing
  `upgrade_envelope()` in `R/measures.R` invalidates `env_idf` and
  `final_idf` while keeping `raw_idf` and `v25_idf` cached.

## 3. Dynamic Branching and Parallel Execution with `crew`

For small-to-medium parametric studies where each case benefits from
individual caching and parallel workers, combine
[`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
and
[`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md)
with `pattern = map(...)` and a
[`crew`](https://wlandau.github.io/crew/) controller:

``` r

library(targets)
library(eplustar)

tar_eplus_use(format_df = tar_eplus_format_parquet(compression = "zstd"))
tar_option_set(
    controller = crew::crew_controller_local(workers = 4)
)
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

Because
[`tar_eplus_use()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_use.md)
exports the resolved EnergyPlus directories, version whitelist, and
strict-mode flags through `EPLUSR_*` environment variables via
[`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html),
every `callr` or `crew` worker inherits the exact same EnergyPlus
binaries automatically—and each dynamic branch writes to its own
isolated subdirectory (`data/sim/sim_job_<hash>/`) so parallel workers
never collide.

## 4. Multi-Version EnergyPlus Studies

To compare simulation results across multiple EnergyPlus releases in one
project, list every required exact version in `.eplus-version` (one per
line):

``` text
24.2.0
25.1.0
```

Each simulation target verifies only its own scalar EnergyPlus version
against the active whitelist—never binding the entire `.eplus-version`
file as a combined input:

``` r

list(
    tar_eplus_idf(idf_v24, "data-raw/office_v24_2.idf"),
    tar_eplus_transition(idf_v25, idf_v24, ver = "25.1.0"),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
    # Default (eplus = NULL): automatically resolves the IDF's own version (24.2)
    # against the active EPLUSR_EPLUS_VERSIONS allowlist
    tar_eplus_run(sim_v24, idf_v24, weather_epw),
    # Optional explicit pinning: asserts the model matches 25.1 and pins 25.1.0
    tar_eplus_run(sim_v25, idf_v25, weather_epw, eplus = "25.1.0")
)
```

- **Do you need to specify `eplus` explicitly?** Usually **no**. When
  `eplus = NULL` (the default),
  [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md)
  reads the model’s declared `Version` field (`24.2` for `idf_v24`,
  `25.1` for `idf_v25`), checks that scalar version against the active
  `EPLUSR_EPLUS_VERSIONS` whitelist and `EPLUSR_STRICT` policy via
  [`eplusr::eplus_config()`](https://hongyuanjia.github.io/eplusr/reference/use_eplus.html),
  and runs the matching EnergyPlus binary.
- **When should you pass `eplus = "25.1.0"`?** Pass an explicit scalar
  version when you want to (a) pin an exact patch release if multiple
  patches of the same `major.minor` series are installed, or (b) add an
  explicit guard that aborts with `eplustar_version_mismatch` if the
  upstream `.idf` does not match the expected version. During
  `job$run()`, `EPLUSR_EPLUS_VERSIONS` is transiently narrowed to that
  exact version and restored on exit.
- Adding a third EnergyPlus version (such as `25.2.0`) to
  `.eplus-version` later leaves `sim_v24` and `sim_v25` completely
  cached.

## 5. Grouped Multi-Prototype and Large-Scale Parametric Sweeps

`eplustar` maintains 1-to-1 symmetry with `eplusr`’s three job engines:

- **[`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md)**
  ([`eplusr::eplus_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusJob.html),
  default `snapshot = FALSE`): single cases and dynamic branches.
- **[`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md)**
  ([`eplusr::group_job()`](https://hongyuanjia.github.io/eplusr/reference/EplusGroupJob.html),
  default `snapshot = FALSE`): heterogeneous or cross-version batches in
  one target. Every model’s EnergyPlus version is verified against the
  active allowlist before running, and duplicate unnamed model basenames
  are automatically disambiguated under `separate = TRUE`.
- **[`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)**
  ([`eplusr::param_job()`](https://hongyuanjia.github.io/eplusr/reference/ParametricJob.html),
  default `snapshot = TRUE`): large sweeps of fast cases using
  `measure` + `args` or `param = function(pj) pj$param(...)` with
  `output = "bare"`.

In every case, the simulation target produces a tracked file vector
anchored by `job.json`, and downstream extraction targets
([`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md),
[`tar_eplus_data()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_data.md),
[`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md))
read and verify that manifest to produce `data.table` outputs:

``` r

list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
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
        seed_idf,
        weather_epw,
        measure = set_cooling_sp,
        args = list(sp = seq(22, 28, by = 1)),
        case_names = paste0("sp_", seq(22, 28, by = 1)),
        output = "bare"
    ),
    tar_eplus_tabular(
        sweep_eui,
        sweep_sim,
        report_name = "AnnualBuildingUtilityPerformanceSummary",
        table_name = "End Uses"
    )
)
```

What each target actually returns via
[`targets::tar_read()`](https://docs.ropensci.org/targets/reference/tar_read.html):

- **`proto_sim`
  ([`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md))**
  — a `format = "file"` character vector with `job.json` at index `1L`,
  followed by sorted output files across each model’s isolated
  subdirectory (no `EplusGroupJob` R6 object is stored):

  ``` r

  targets::tar_read(proto_sim)
  #> [1] "data/sim/proto_sim/job.json"
  #> [2] "data/sim/proto_sim/office/office.err"
  #> [3] "data/sim/proto_sim/office/office.mdd"
  #> [4] "data/sim/proto_sim/office/office.rdd"
  #> [5] "data/sim/proto_sim/office/office.sql"
  #> [6] "data/sim/proto_sim/retail/retail.err"
  #> [7] "data/sim/proto_sim/retail/retail.mdd"
  #> [8] "data/sim/proto_sim/retail/retail.rdd"
  #> [9] "data/sim/proto_sim/retail/retail.sql"
  ```

- **`proto_eui`
  ([`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md))**
  — a plain long-format `data.table` (cached as Apache Parquet in
  `_targets/objects/proto_eui`) with `index` and `case` identifying each
  prototype in the group:

  ``` r

  targets::tar_read(proto_eui)
  #>    index   case                           report_name      report_for table_name column_name row_name  units  value
  #>    <int> <char>                                <char>          <char>     <char>      <char>   <char> <char> <char>
  #> 1:     1 office AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Heating     GJ  12.40
  #> 2:     1 office AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Cooling     GJ  84.15
  #> 3:     2 retail AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Heating     GJ  18.90
  #> 4:     2 retail AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Cooling     GJ 112.60
  ```

- **`sweep_sim`
  ([`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md))**
  — a `format = "file"` character vector anchored by `job.json`, listing
  each case’s `"bare"` outputs (`.err` and `.sql`) plus the snapshotted
  generated models under `job_files/` (because
  [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
  defaults to `snapshot = TRUE`):

  ``` r

  targets::tar_read(sweep_sim)
  #>  [1] "data/sim/sweep_sim/job.json"
  #>  [2] "data/sim/sweep_sim/job_files/model_store/sp_22.idf"
  #>  ...
  #>  [8] "data/sim/sweep_sim/job_files/model_store/sp_28.idf"
  #>  [9] "data/sim/sweep_sim/sp_22/sp_22.err"
  #> [10] "data/sim/sweep_sim/sp_22/sp_22.sql"
  #>  ...
  #> [22] "data/sim/sweep_sim/sp_28/sp_28.sql"
  ```

- **`sweep_eui`
  ([`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md)
  downstream of `sweep_sim`)** — the same extraction factory works
  transparently on
  [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
  targets, returning one combined Parquet-backed `data.table` across all
  7 parametric cases (`sp_22` through `sp_28`) ready for plotting or
  statistical analysis:

  ``` r

  targets::tar_read(sweep_eui)
  #>     index   case                           report_name      report_for table_name column_name row_name  units  value
  #>     <int> <char>                                <char>          <char>     <char>      <char>   <char> <char> <char>
  #>  1:     1  sp_22 AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Cooling     GJ 102.30
  #>  2:     2  sp_23 AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Cooling     GJ  95.80
  #>  ...
  #>  7:     7  sp_28 AnnualBuildingUtilityPerformanceSu... Entire Facility   End Uses Electricity  Cooling     GJ  68.10
  ```

## 6. Failure Handling, `strict_severe`, and Diagnostic Auditing

By default, any simulation that exits non-zero, terminates abnormally,
or reports a Fatal error aborts the target while preserving the `.err`
file(s) on disk and printing their project-relative path(s) for
post-mortem inspection:

- Set `strict_severe = TRUE` on
  [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md),
  [`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md),
  or
  [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
  to escalate EnergyPlus Severe errors to target failures.
- Combine with `tar_option_set(error = "continue")` in large dynamic
  sweeps so one failing branch does not block healthy branches from
  completing.
- Audit warnings and severe messages across all completed cases with
  [`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md),
  which normalizes single, grouped, and parametric `ErrFile` outputs
  into one standardized 7-column `data.table`:

``` r

tar_option_set(error = "continue")

list(
    tar_eplus_run(sim_job, case_idf, weather_epw, strict_severe = TRUE, pattern = map(case_idf)),
    tar_eplus_errors(sim_err, sim_job, info = FALSE, pattern = map(sim_job))
)

# targets::tar_read(sim_err) returns a plain 7-column data.table:
#>       case index envir_index envir level_index   level                 message
#>     <char> <int>       <int> <char>      <int>  <char>                  <char>
#> 1: case_01     1           1    Run          1 Warning Weather file date ...
```

## 7. Storage Formats, Wide Tables, and Co-Simulation Backends

- **Default Parquet + `data.table` storage**: Extraction factories
  default to `options("eplustar.format_df")` or
  [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md),
  which writes standard Apache Parquet files via `nanoparquet` (no
  `arrow` required) and deep-copies `data.table` objects across
  in-memory target handoffs. Configure the global default once via
  `tar_eplus_use(format_df = ...)` or
  `options(eplustar.format_df = ...)`. In trusted non-interactive CI
  environments, set `TAR_ASK = "false"` so `targets` does not prompt
  when loading custom
  [`tar_format()`](https://docs.ropensci.org/targets/reference/tar_format.html)
  stores.

- **Wide tabular extraction (`wide = TRUE`)**:
  `tar_eplus_tabular(..., wide = TRUE)` returns a named list of
  `data.table`s, which cannot be stored in tabular-only formats like
  Parquet. Pair `wide = TRUE` with `"rds"`, `"qs"`, or any list-capable
  custom
  [`targets::tar_format()`](https://docs.ropensci.org/targets/reference/tar_format.html):

  ``` r

  tar_eplus_tabular(
      end_uses_wide,
      sim_job,
      report_name = "AnnualBuildingUtilityPerformanceSummary",
      table_name = "End Uses",
      wide = TRUE,
      format = "rds"
  )
  ```

- **Co-simulation & R plugin backends**: Pass `backend` directly to
  [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md),
  [`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md),
  or
  [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
  (for example `"api"`, a callback `function(api, state)`, or
  `eplusr::eplus_plugin(...)`). Because `backend` stays in the target
  command AST, editing your R controller function automatically
  invalidates and re-runs dependent simulations.

## 8. Dual-Layer Self-Healing and Archival Verification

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

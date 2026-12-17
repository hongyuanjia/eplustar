# eplustar

`eplustar` provides Targetopia-style
[`targets`](https://docs.ropensci.org/targets/) factories and Research
Compendium scaffolding for reproducible
[EnergyPlus](https://energyplus.net/) building energy simulation
workflows built on [`eplusr`](https://hongyuanjia.github.io/eplusr/).

Documentation: <https://hongyuanjia.github.io/eplustar/>

## Zero-R6 Pipeline Data Flow

`eplusr` core objects (`Idf`, `Epw`, `EplusJob`, `EplusGroupJob`,
`ParametricJob`) are R6 reference objects backed by mutable internal
`data.table` state. In `eplustar`, R6 objects live strictly inside
target execution bodies and are never serialized across target
boundaries:

``` text
.eplus-version ──▶ tar_eplus_use()           [binds EPLUSR_* env vars for callr/crew]

data-raw/*.idf ──▶ tar_eplus_idf()           ──┐ format = "file"
data-raw/*.epw ──▶ tar_eplus_epw()           ──┤ (path vectors: primary + external deps)
                        │                      │
                        ▼                      │
              tar_eplus_transition()           │ format = "file"
              tar_eplus_modify()               │ (isolated data/models/<branch>/)
                        │                      │
                        ▼                      ▼
              tar_eplus_run() / _group() / _param()
                        │  format = "file"
                        │  c("data/sim/<branch>/job.json", outputs...)
                        ▼
              tar_eplus_data() / _tabular() / _errors()
                        │  tar_eplus_format_parquet() (nanoparquet, no arrow)
                        ▼
                   data.table                 (value-semantic, copy-isolated)
```

## Function Overview

| Stage | `eplustar` Function(s) | Underlying `eplusr` Engine | Target Format |
|----|----|----|----|
| **Environment & Format** | [`tar_eplus_use()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_use.md), [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md) | [`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html) | Session / custom Parquet |
| **Input Tracking** | [`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md), [`tar_eplus_epw()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_epw.md) | [`eplusr::read_idf()`](https://hongyuanjia.github.io/eplusr/reference/read_idf.html) (`$external_deps()`) | `"file"` |
| **Model Chaining** | [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md), [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md) | `Idf$save()`, [`eplusr::transition()`](https://hongyuanjia.github.io/eplusr/reference/transition.html) | `"file"` |
| **Simulation** | [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md), [`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md), [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md) | `eplus_job()`, `group_job()`, `param_job()` | `"file"` (`job.json` + outputs) |
| **Result Extraction** | [`tar_eplus_data()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_data.md), [`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md), [`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md) | `read_job(verify = "error")` | [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md) |
| **Project Scaffold** | [`use_eplustar()`](https://hongyuanjia.github.io/eplustar/reference/use_eplustar.md) | [`eplusr::parse_eplus_ver()`](https://hongyuanjia.github.io/eplusr/reference/parse_eplus_ver.html) | Compendium directory layout |

## Core Design Principles

- **Zero-R6 target contract**: Targets exchange tracked file vectors
  (`format = "file"`) and value-semantic `data.table` objects rather
  than mutable R6 handles.
- **Strict EnergyPlus environment binding**:
  [`tar_eplus_use()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_use.md)
  delegates to
  [`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html)
  to enforce `.eplus-version` whitelists and propagate `EPLUSR_*`
  settings to `callr` and `crew` workers, while simulation targets
  verify only their own scalar EnergyPlus version(s) for multi-version
  cache isolation.
- **External dependency tracking & pure model chaining**:
  [`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md)
  tracks `.idf`/`.imf` models alongside existing external dependencies
  (`Schedule:File`, `Table:Lookup`, FMU, `PythonPlugin`, EPMacro
  `##include`), while
  [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
  and
  [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md)
  chain validated, deterministically formatted model transformations
  without running simulations.
- **Dual-layer self-healing & portable verification**:
  [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md),
  [`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md),
  and
  [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
  write branch-isolated outputs with portable `job.json` manifests
  (`relative = TRUE`, `hash = TRUE`), enabling live `targets`
  self-healing on deleted/corrupted outputs and standalone archival
  verification via `eplusr::read_job(..., verify = "error")`.
- **Lightweight Parquet + `data.table` storage**:
  [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md)
  writes standard Apache Parquet files via `nanoparquet` (no `arrow` C++
  dependency required) and reads them directly back as `data.table`
  objects with deep-copy safety.

## Installation

`eplustar` currently depends on the development version of `eplusr`
(declared in `Remotes`, which `pak` resolves automatically):

``` r

# install.packages("pak")
pak::pak("hongyuanjia/eplustar")
```

Before running simulations, ensure the EnergyPlus version(s) declared in
`.eplus-version` are installed locally (for example via
[`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html)
or `eplusr::install_eplus("25.1.0")`).

## Quick Start

Scaffold a new reproducible Research Compendium in one call:

``` r

eplustar::use_eplustar("my-bes-study", eplus = "25.1.0")
```

Or define a pure measure in `R/measures.R` and wire the pipeline in
`_targets.R`:

``` r

# R/measures.R
set_north_axis <- function(idf, axis) {
    idf$Building$set(north_axis = axis)
    idf
}
```

``` r

# _targets.R
library(targets)
library(eplustar)

tar_eplus_use()
tar_source()

list(
    tar_eplus_idf(seed_idf, "data-raw/office.idf"),
    tar_eplus_epw(weather_epw, "data-raw/beijing.epw"),
    tar_target(axes, c(0, 90)),
    tar_eplus_modify(
        case_idf,
        seed_idf,
        set_north_axis,
        args = list(axis = axes),
        pattern = map(axes)
    ),
    tar_eplus_run(
        sim_job,
        case_idf,
        weather_epw,
        output = "minimal",
        pattern = map(case_idf)
    ),
    tar_eplus_data(
        zone_temp,
        sim_job,
        variable = "Zone Mean Air Temperature",
        environment_name = "RUN PERIOD 1",
        all = TRUE,
        pattern = map(sim_job)
    ),
    tar_eplus_errors(sim_errors, sim_job, pattern = map(sim_job))
)
```

See
[`vignette("eplustar")`](https://hongyuanjia.github.io/eplustar/articles/eplustar.md)
or the [online
documentation](https://hongyuanjia.github.io/eplustar/articles/eplustar.html)
for end-to-end workflows covering Research Compendium scaffolding, pure
model chaining, `crew` parallelism, multi-version EnergyPlus studies,
grouped and parametric sweeps, failure gating, and archival
verification.

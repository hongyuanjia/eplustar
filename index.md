# eplustar

`eplustar` provides Targetopia-style
[`targets`](https://docs.ropensci.org/targets/) factories and Research
Compendium scaffolding for reproducible
[EnergyPlus](https://energyplus.net/) building energy simulation
workflows built on [`eplusr`](https://hongyuanjia.github.io/eplusr/).

## Core Design Principles

- **Zero-R6 target contract**: `eplusr` R6 objects (`Idf`, `Epw`,
  `EplusJob`, `EplusGroupJob`, `ParametricJob`) live strictly inside
  target execution bodies and are never serialized across target
  boundaries. Targets exchange tracked file vectors (`format = "file"`)
  and value-semantic `data.table` objects.
- **Strict EnergyPlus environment binding**:
  [`tar_eplus_use()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_use.md)
  delegates to
  [`eplusr::sync_eplus()`](https://hongyuanjia.github.io/eplusr/reference/sync_eplus.html)
  to enforce `.eplus-version` whitelists and propagate `EPLUSR_*`
  settings to `callr` and `crew` workers, while simulation targets bind
  only their own scalar EnergyPlus version for multi-version cache
  isolation.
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
  objects with deep-copy safety for
  [`tar_eplus_data()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_data.md),
  [`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md),
  and
  [`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md).

## Installation

``` r

# install.packages("pak")
pak::pak("hongyuanjia/eplustar")
```

## Quick Start

Scaffold a new reproducible Research Compendium in one call:

``` r

eplustar::use_eplustar("my-bes-study", eplus = "25.1.0")
```

Or define a pipeline directly in `_targets.R`:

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
for end-to-end workflows covering pure model chaining, dynamic
branching, grouped multi-version studies, parametric sweeps, and
Research Compendium publishing.

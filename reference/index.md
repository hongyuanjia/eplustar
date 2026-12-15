# Package index

## Environment & Storage Formats

Bind EnergyPlus versions and configure lightweight tabular storage
formats.

- [`tar_eplus_use()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_use.md)
  :

  Bind EnergyPlus Versions and Defaults for a `targets` Pipeline

- [`tar_eplus_format_parquet()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_format_parquet.md)
  :

  Parquet Storage Format Returning `data.table`

## Input File Tracking

Track EnergyPlus model files, external dependencies, and weather files.

- [`tar_eplus_idf()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_idf.md)
  : Track EnergyPlus Model Files and External Dependencies

- [`tar_eplus_epw()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_epw.md)
  :

  Track EnergyPlus Weather (`.epw`) Files

## Model Transformation & Transition

Apply pure R measure functions and EnergyPlus version upgrades.

- [`tar_eplus_modify()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_modify.md)
  : Transform an EnergyPlus Model with a Pure R Measure Function
- [`tar_eplus_transition()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_transition.md)
  : Upgrade an EnergyPlus Model to a Target Version

## Simulation Execution

Run isolated single, grouped, and parametric EnergyPlus simulations with
manifest verification.

- [`tar_eplus_run()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_run.md)
  : Run a Single EnergyPlus Simulation Target
- [`tar_eplus_group()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_group.md)
  : Run a Grouped Batch of EnergyPlus Simulations
- [`tar_eplus_param()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_param.md)
  : Run a Parametric EnergyPlus Sweep Target

## Result Extraction & Diagnostics

Extract verified time-series, tabular, and error tables as data.table
objects.

- [`tar_eplus_data()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_data.md)
  : Extract Time-Series Report Data from an EnergyPlus Simulation Target

- [`tar_eplus_tabular()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_tabular.md)
  : Extract Tabular Summary Reports from an EnergyPlus Simulation Target

- [`tar_eplus_errors()`](https://hongyuanjia.github.io/eplustar/reference/tar_eplus_errors.md)
  :

  Extract Standardized `.err` Diagnostics from an EnergyPlus Simulation
  Target

## Project Scaffolding

Initialize reproducible EnergyPlus Research Compendium projects.

- [`use_eplustar()`](https://hongyuanjia.github.io/eplustar/reference/use_eplustar.md)
  : Scaffold a Reproducible EnergyPlus Research Compendium

# {{PROJECT_NAME}}

Reproducible building energy simulation Research Compendium powered by
[`eplustar`](https://hongyuanjia.github.io/eplustar/),
[`eplusr`](https://hongyuanjia.github.io/eplusr/), and
[`targets`](https://docs.ropensci.org/targets/).

## Environment

- **R**: `{{R_VERSION}}` ({{ENV_MANAGER_LABEL}})
- **EnergyPlus**: pinned in `.eplus-version` (`{{EPLUS_LIST}}`)

## First-Time Setup

```bash
{{ENV_FIRST_SETUP}}
```

## Reproducing This Study

```bash
{{ENV_RESTORE_STEPS}}
```

To reuse published simulation archives (for example, from Zenodo or OSF)
without unnecessary reruns, unpack the archived `data/sim/` outputs alongside
`_targets/` (or configure a shared `targets` cloud store) before running
`targets::tar_make()`, or verify archived `data/sim/` manifests standalone with
`eplusr::read_job("data/sim/sim_base/job.json", validate = TRUE, verify = "error")`.

## Directory Layout

- `.eplus-version`: exact EnergyPlus version whitelist (version-controlled).
- `_targets.R`: declarative `targets` + `eplustar` pipeline definition.
- `R/measures.R`: pure `eplusr` model transformation functions loaded by `tar_source()`.
- `data-raw/`: immutable raw `.idf`, `.epw`, and external CSV inputs.
- `data/models/`: generated model variants (ignored by Git; reproducible).
- `data/sim/`: isolated simulation outputs and portable `job.json` manifests (ignored by Git).
- `data/figure/` & `data/table/`: publication figures and summary tables.

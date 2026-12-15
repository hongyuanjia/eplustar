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

```text
{{PROJECT_NAME}}/
├── .eplus-version      # Pinned exact EnergyPlus version whitelist (Git)
├── .gitignore          # Ignores .eplus/, data/models/, data/sim/ (omits _targets/ & .Renviron)
├── {{ENV_TREE_ENTRY}}
├── _targets.R          # Declarative targets + eplustar pipeline definition
├── README.md           # Setup, reproduction, and archival verification guide
├── R/
│   └── measures.R      # Pure eplusr measure functions loaded by tar_source()
├── data-raw/           # Immutable seed .idf, .epw, and external CSV inputs (Git)
├── data/
│   ├── models/         # Generated model variants (ignored by Git; reproducible)
│   ├── sim/            # Isolated simulation outputs & job.json manifests (ignored; archive on Zenodo/OSF)
│   ├── figure/         # Publication figures (Git)
│   └── table/          # Publication summary tables (Git)
├── _targets/           # Local targets cache & metadata (managed by _targets/.gitignore)
└── .eplus/             # Optional exported portable EnergyPlus binaries (ignored)
```

library(targets)
library(eplustar)

# Enforce the exact EnergyPlus version(s) pinned in .eplus-version and
# propagate EPLUSR_* settings to callr / crew workers.
tar_eplus_use()

# Load pure measure and analysis functions from R/ for static AST tracking.
tar_source()

list(
    # 1. Track input model (.idf/.imf) and its existing external dependencies.
    tar_eplus_idf(seed_idf, "data-raw/seed.idf"),

    # Optional: track weather file(s) for annual simulations.
    # tar_eplus_epw(weather_epw, "data-raw/weather.epw"),

    # 2. Apply pure model transformations with validation before simulation.
    tar_eplus_modify(
        rot_idf,
        seed_idf,
        set_north_axis,
        args = list(axis = 90)
    ),

    # 3. Run isolated simulation with minimal outputs and portable job.json.
    tar_eplus_run(
        sim_base,
        rot_idf,
        epw = NULL,
        output = "minimal"
    ),

    # 4. Extract verified diagnostics and results as Parquet data.tables.
    tar_eplus_errors(sim_errors, sim_base)

    # Optional: extract time-series and tabular reports (requires DuckDB sqlite).
    # tar_eplus_data(
    #     zone_temp,
    #     sim_base,
    #     variable = "Zone Mean Air Temperature",
    #     all = TRUE
    # ),
    # tar_eplus_tabular(
    #     end_uses,
    #     sim_base,
    #     report_name = "AnnualBuildingUtilityPerformanceSummary",
    #     table_name = "End Uses"
    # )
)

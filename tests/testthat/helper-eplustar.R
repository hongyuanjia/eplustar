# Load a lightweight synthetic IDD so offline tests work without EnergyPlus
use_mini_idd <- function(ver = "24.2.0", dir = tempdir()) {
    maj_min <- sub("\\.[0-9]+$", "", ver)
    idd_path <- file.path(dir, sprintf("eplustar-mini-%s.idd", ver))
    if (!file.exists(idd_path)) {
        # Minimal class stubs required by eplusr::transition() v24.1 -> v24.2
        stub_classes <- c(
            "HeatPump:PlantLoop:EIR:Cooling",
            "HeatPump:PlantLoop:EIR:Heating",
            "ZoneHVAC:TerminalUnit:VariableRefrigerantFlow",
            "OutputControl:Files",
            "Output:Variable",
            "Output:Meter",
            "Output:Meter:MeterFileOnly",
            "Output:Meter:Cumulative",
            "Output:Meter:Cumulative:MeterFileOnly",
            "Output:Table:TimeBins",
            "Output:Table:Monthly",
            "Output:Table:Annual",
            "Meter:Custom",
            "Meter:CustomDecrement",
            "ExternalInterface:FunctionalMockupUnitImport:From:Variable",
            "ExternalInterface:FunctionalMockupUnitExport:From:Variable",
            "EnergyManagementSystem:Sensor",
            "DemandManagerAssignmentList",
            "UtilityCost:Tariff",
            "ElectricLoadCenter:Transformer",
            "ElectricLoadCenter:Distribution"
        )
        stub_lines <- unlist(
            lapply(stub_classes, function(cls) {
                c(paste0(cls, ","), "  A1 ; \\field Name")
            }),
            use.names = FALSE
        )
        writeLines(
            c(
                sprintf("!IDD_Version %s", ver),
                "!IDD_BUILD 0000000000",
                "\\group Simulation Parameters",
                "Version,",
                "  \\unique-object",
                "  A1 ; \\field Version Identifier",
                sprintf("       \\default %s", maj_min),
                "Building,",
                "  \\unique-object",
                "  \\required-object",
                "  A1 , \\field Name",
                "       \\required-field",
                "  N1 ; \\field North Axis",
                "       \\minimum -360",
                "       \\maximum 360",
                "\\group Schedules",
                "Schedule:File,",
                "  A1 , \\field Name",
                "  A2 , \\field Schedule Type Limits Name",
                "  A3 , \\field File Name",
                "  N1 ; \\field Column Number",
                "\\group Transition Stubs",
                stub_lines
            ),
            idd_path
        )
    }
    eplusr::use_idd(idd_path)
}

# Create a minimal IDF referencing optional Building and Schedule:File CSVs
write_fixture_idf <- function(
    path,
    sched_csv = NULL,
    missing_csv = NULL,
    ver = "24.2",
    building = FALSE,
    building_name = "TestBuilding",
    north_axis = 0
) {
    lines <- sprintf("Version, %s;", ver)
    if (isTRUE(building)) {
        lines <- c(
            lines,
            sprintf("Building, %s, %s;", building_name, north_axis)
        )
    }
    idx <- 1L
    for (csv in sched_csv) {
        lines <- c(
            lines,
            sprintf("Schedule:File, Sch%d, , %s, 1;", idx, csv)
        )
        idx <- idx + 1L
    }
    for (csv in missing_csv) {
        lines <- c(
            lines,
            sprintf("Schedule:File, Missing%d, , %s, 1;", idx, csv)
        )
        idx <- idx + 1L
    }
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    writeLines(lines, path)
    invisible(path)
}

# Create a minimal placeholder EPW file for file-tracking tests
write_fixture_epw <- function(path, content = "LOCATION,TestCity") {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    writeLines(content, path)
    invisible(path)
}

# Return the newest installed EnergyPlus version, or skip when none is available
avail_test_eplus <- function() {
    vers <- eplusr::avail_eplus()
    if (!length(vers)) {
        testthat::skip(
            "No EnergyPlus installation available for live simulation tests."
        )
    }
    as.character(vers[[length(vers)]])
}

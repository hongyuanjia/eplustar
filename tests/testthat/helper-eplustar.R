# Load a lightweight synthetic IDD v24.2.0 so input tests work without EnergyPlus
use_mini_idd <- function(dir = tempdir()) {
    idd_path <- file.path(dir, "eplustar-mini-24.2.0.idd")
    if (!file.exists(idd_path)) {
        writeLines(
            c(
                "!IDD_Version 24.2.0",
                "!IDD_BUILD 0000000000",
                "\\group Simulation Parameters",
                "Version,",
                "  \\unique-object",
                "  A1 ; \\field Version Identifier",
                "       \\default 24.2",
                "\\group Schedules",
                "Schedule:File,",
                "  A1 , \\field Name",
                "  A2 , \\field Schedule Type Limits Name",
                "  A3 , \\field File Name",
                "  N1 ; \\field Column Number"
            ),
            idd_path
        )
    }
    eplusr::use_idd(idd_path)
}

# Create a minimal v24.2 IDF referencing optional Schedule:File CSV dependencies
write_fixture_idf <- function(path, sched_csv = NULL, missing_csv = NULL) {
    lines <- c("Version, 24.2;")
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

# Validate and resolve exact major.minor.patch EnergyPlus version(s)
use_eplustar__resolve_eplus <- function(eplus, call = rlang::caller_env()) {
    if (is.null(eplus)) {
        avail <- eplusr::avail_eplus()
        if (length(avail)) {
            return(as.character(avail[[length(avail)]]))
        }
        return("25.1.0")
    }

    if (
        !length(eplus) ||
            anyNA(eplus) ||
            !(is.character(eplus) || inherits(eplus, "numeric_version"))
    ) {
        eplustar__abort(
            "{.arg eplus} must be {.code NULL} or a non-empty character or {.cls numeric_version} vector of exact EnergyPlus versions (e.g., {.val 25.1.0}).",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    vers <- trimws(as.character(eplus))
    valid_eplus <- vapply(
        vers,
        function(v) {
            grepl("^[0-9]+\\.[0-9]+\\.[0-9]+$", v) &&
                isTRUE(tryCatch(
                    eplusr::is_eplus_ver(v, strict = TRUE),
                    error = function(e) FALSE
                ))
        },
        logical(1L),
        USE.NAMES = FALSE
    )

    if (any(!valid_eplus)) {
        bad <- vers[!valid_eplus]
        eplustar__abort(
            c(
                "{.arg eplus} must contain exact {.code major.minor.patch} EnergyPlus version(s):",
                rlang::set_names(
                    sprintf("Invalid version: {.val %s}", bad),
                    rep("x", length(bad))
                )
            ),
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    unique(vers)
}

# Validate and resolve R version string for compendium templates
use_eplustar__resolve_r_version <- function(
    r_version,
    call = rlang::caller_env()
) {
    if (is.null(r_version)) {
        return(paste(R.version$major, R.version$minor, sep = "."))
    }

    if (inherits(r_version, "numeric_version") && length(r_version) == 1L) {
        r_version <- as.character(r_version)
    }

    if (
        !checkmate::test_string(r_version, na.ok = FALSE, min.chars = 1L) ||
            !grepl("^[0-9]+\\.[0-9]+(\\.[0-9]+)?$", trimws(r_version))
    ) {
        eplustar__abort(
            "{.arg r_version} must be {.code NULL} or an R version string such as {.val 4.5.0}.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    trimws(r_version)
}

# Build environment-manager-specific README token values
use_eplustar__env_tokens <- function(env_manager) {
    if (identical(env_manager, "uvr")) {
        return(list(
            ENV_MANAGER_LABEL = "managed via `uvr` / `uvr.toml`",
            ENV_FIRST_SETUP = paste(
                c(
                    "# 1. Lock and install R + R packages (commit uvr.lock afterwards)",
                    "uvr lock && uvr sync",
                    "",
                    "# 2. Populate/verify EnergyPlus from .eplus-version",
                    'uvr run Rscript -e "eplusr::sync_eplus()"',
                    "",
                    "# 3. Place seed model at data-raw/seed.idf and run the pipeline",
                    'uvr run Rscript -e "targets::tar_make()"'
                ),
                collapse = "\n"
            ),
            ENV_RESTORE_STEPS = paste(
                c(
                    "# 1. Restore the locked R version and R packages",
                    "uvr sync",
                    "",
                    "# 2. Populate/verify the pinned EnergyPlus binary from .eplus-version",
                    'uvr run Rscript -e "eplusr::sync_eplus()"',
                    "",
                    "# 3. Run the incremental pipeline",
                    'uvr run Rscript -e "targets::tar_make()"'
                ),
                collapse = "\n"
            )
        ))
    }

    list(
        ENV_MANAGER_LABEL = "managed via `renv`",
        ENV_FIRST_SETUP = paste(
            c(
                "# 1. Initialize renv and snapshot renv.lock (commit renv.lock afterwards)",
                'Rscript -e "renv::init()"',
                "",
                "# 2. Populate/verify EnergyPlus from .eplus-version",
                'Rscript -e "eplusr::sync_eplus()"',
                "",
                "# 3. Place seed model at data-raw/seed.idf and run the pipeline",
                'Rscript -e "targets::tar_make()"'
            ),
            collapse = "\n"
        ),
        ENV_RESTORE_STEPS = paste(
            c(
                "# 1. Restore the locked R packages from renv.lock",
                'Rscript -e "renv::restore()"',
                "",
                "# 2. Populate/verify the pinned EnergyPlus binary from .eplus-version",
                'Rscript -e "eplusr::sync_eplus()"',
                "",
                "# 3. Run the incremental pipeline",
                'Rscript -e "targets::tar_make()"'
            ),
            collapse = "\n"
        )
    )
}

# Read a bundled template from inst/templates/ and substitute {{KEY}} tokens
use_eplustar__render_template <- function(
    template_name,
    tokens,
    call = rlang::caller_env()
) {
    tpl_path <- system.file("templates", template_name, package = "eplustar")
    if (!nzchar(tpl_path) || !file.exists(tpl_path)) {
        eplustar__abort(
            "Bundled template {.val {template_name}} not found in {.pkg eplustar}.",
            class = "eplustar_io_error",
            call = call
        )
    }

    lines <- readLines(tpl_path, warn = FALSE, encoding = "UTF-8")
    for (nm in names(tokens)) {
        lines <- gsub(
            paste0("{{", nm, "}}"),
            tokens[[nm]],
            lines,
            fixed = TRUE
        )
    }
    # Expand embedded newlines (e.g., multi-version .eplus-version or README blocks)
    # so writeLines emits consistent platform line endings while preserving blanks
    if (any(grepl("\n", lines, fixed = TRUE))) {
        parts <- lapply(lines, function(ln) {
            if (!nzchar(ln)) {
                return("")
            }
            strsplit(ln, "\n", fixed = TRUE)[[1L]]
        })
        lines <- unlist(parts, use.names = FALSE)
    }
    lines
}

# Write a scaffold file if absent or overwrite = TRUE; returns "created" or "skipped"
use_eplustar__write_file <- function(dest, lines, overwrite) {
    if (file.exists(dest) && !isTRUE(overwrite)) {
        return("skipped")
    }

    parent <- dirname(dest)
    if (!dir.exists(parent)) {
        dir.create(parent, recursive = TRUE, showWarnings = FALSE)
    }
    writeLines(lines, dest, useBytes = TRUE)
    "created"
}

#' Scaffold a Reproducible EnergyPlus Research Compendium
#'
#' Initializes a standardized `eplustar` Research Compendium layout containing
#' `.eplus-version`, `_targets.R`, `.gitignore`, `README.md`, `R/measures.R`,
#' `data-raw/`, `data/figure/`, `data/table/`, and environment configuration
#' (`uvr.toml` when `env_manager = "uvr"`, or `renv` setup instructions when
#' `env_manager = "renv"`).
#'
#' The generated `.gitignore` intentionally ignores `.eplus/`, `data/models/`,
#' and `data/sim/` while omitting `_targets/` (managed by `targets`'s own
#' `_targets/.gitignore`) and `.Renviron` (which can safely store non-sensitive
#' project environment defaults such as `TZ=UTC` or `EPLUSR_STRICT=true`).
#'
#' @param path Character scalar path to the target project directory. Created
#'   recursively if it does not yet exist. Defaults to `"."`.
#' @param eplus Optional character or [base::numeric_version] vector of exact
#'   `major.minor.patch` EnergyPlus version(s) written to `.eplus-version` (one
#'   per line). When `NULL` (default), uses the newest installed EnergyPlus
#'   version from [eplusr::avail_eplus()], or `"25.1.0"` if no EnergyPlus
#'   installation is currently detected.
#' @param r_version Optional character scalar or [base::numeric_version] giving
#'   the R version recorded in `uvr.toml` and `README.md`. Defaults to the
#'   active R session version.
#' @param env_manager Character scalar selecting the R environment manager
#'   template: `"uvr"` (default) or `"renv"`.
#' @param overwrite Logical scalar. When `FALSE` (default), existing files are
#'   preserved and reported in `$skipped`; when `TRUE`, scaffold files are
#'   overwritten.
#'
#' @return Invisibly returns a list with elements `path`, `created`, `skipped`,
#'   `eplus`, `r_version`, and `env_manager`.
#'
#' @examples
#' \dontrun{
#' use_eplustar("my-bes-study", eplus = "25.1.0")
#' use_eplustar("my-renv-study", eplus = c("24.2.0", "25.1.0"), env_manager = "renv")
#' }
#'
#' @export
use_eplustar <- function(
    path = ".",
    eplus = NULL,
    r_version = NULL,
    env_manager = c("uvr", "renv"),
    overwrite = FALSE
) {
    root <- eplustar__normalize_dir(path, arg = "path")
    if (file.exists(root) && !dir.exists(root)) {
        eplustar__abort(
            "{.arg path} points to an existing file, not a directory: {.path {root}}.",
            class = "eplustar_invalid_arg"
        )
    }

    env_manager <- match.arg(env_manager)
    checkmate::assert_flag(overwrite)
    eplus_vers <- use_eplustar__resolve_eplus(eplus)
    r_ver <- use_eplustar__resolve_r_version(r_version)

    if (!dir.exists(root)) {
        dir.create(root, recursive = TRUE, showWarnings = FALSE)
    }
    if (!dir.exists(root)) {
        eplustar__abort(
            "Failed to create project directory {.path {root}}.",
            class = "eplustar_io_error"
        )
    }

    root_norm <- normalizePath(root, winslash = "/", mustWork = TRUE)
    project_name <- basename(root_norm)

    # Create standard tracked compendium directories (add .gitkeep if empty)
    dir.create(file.path(root, "R"), recursive = TRUE, showWarnings = FALSE)
    for (rel_dir in c("data-raw", "data/figure", "data/table")) {
        d <- file.path(root, rel_dir)
        if (!dir.exists(d)) {
            dir.create(d, recursive = TRUE, showWarnings = FALSE)
        }
        if (!length(list.files(d, all.files = TRUE, no.. = TRUE))) {
            writeLines(character(0L), file.path(d, ".gitkeep"))
        }
    }

    tokens <- c(
        list(
            PROJECT_NAME = project_name,
            EPLUS_VERSIONS = paste(eplus_vers, collapse = "\n"),
            EPLUS_LIST = paste(eplus_vers, collapse = ", "),
            R_VERSION = r_ver
        ),
        use_eplustar__env_tokens(env_manager)
    )

    file_map <- c(
        ".eplus-version" = "eplus-version",
        ".gitignore" = "gitignore",
        "_targets.R" = "targets.R",
        "R/measures.R" = "measures.R",
        "README.md" = "README.md"
    )
    if (identical(env_manager, "uvr")) {
        file_map <- c(file_map, "uvr.toml" = "uvr.toml")
    }

    rel_paths <- names(file_map)
    statuses <- character(length(rel_paths))
    for (i in seq_along(rel_paths)) {
        lines <- use_eplustar__render_template(file_map[[i]], tokens)
        statuses[[i]] <- use_eplustar__write_file(
            dest = file.path(root, rel_paths[[i]]),
            lines = lines,
            overwrite = overwrite
        )
    }

    invisible(list(
        path = root_norm,
        created = rel_paths[statuses == "created"],
        skipped = rel_paths[statuses == "skipped"],
        eplus = eplus_vers,
        r_version = r_ver,
        env_manager = env_manager
    ))
}

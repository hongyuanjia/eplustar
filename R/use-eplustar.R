# Validate and resolve exact major.minor.patch EnergyPlus version(s)
use_eplustar__resolve_eplus <- function(eplus, call = rlang::caller_env()) {
    if (is.null(eplus)) {
        avail <- eplusr::avail_eplus()
        if (!length(avail)) {
            eplustar__abort(
                c(
                    "No installed EnergyPlus version was detected.",
                    "i" = "Pass {.arg eplus} explicitly with exact {.code major.minor.patch} version(s) (for example, {.code eplus = \"26.2.0\"})."
                ),
                class = "eplustar_invalid_arg",
                call = call
            )
        }
        return(as.character(avail[[length(avail)]]))
    }

    tryCatch(
        eplusr::parse_eplus_ver(eplus),
        error = function(e) {
            eplustar__abort(
                conditionMessage(e),
                class = "eplustar_invalid_arg",
                parent = e,
                call = call
            )
        }
    )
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
            !grepl(
                "^(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)(\\.(0|[1-9][0-9]*))?$",
                trimws(r_version)
            )
    ) {
        eplustar__abort(
            "{.arg r_version} must be {.code NULL} or an R version string such as {.val 4.6.1} without leading zeros.",
            class = "eplustar_invalid_arg",
            call = call
        )
    }

    trimws(r_version)
}

# Escape a string for safe interpolation inside a TOML basic string ("...")
# shortcut: escapes standard path/whitespace chars (\, ", \t, \n, \r); does not
# encode exotic ASCII control bytes (e.g., \f, \b, DEL) in directory basenames.
use_eplustar__toml_escape <- function(x) {
    x <- gsub("\\", "\\\\", x, fixed = TRUE)
    x <- gsub('"', '\\"', x, fixed = TRUE)
    x <- gsub("\t", "\\t", x, fixed = TRUE)
    x <- gsub("\n", "\\n", x, fixed = TRUE)
    gsub("\r", "\\r", x, fixed = TRUE)
}

# Build README first-setup / restore command blocks from shared steps
use_eplustar__env_commands <- function(
    step1_comment,
    step1_cmd,
    runner,
    step3_comment
) {
    paste(
        c(
            step1_comment,
            step1_cmd,
            "",
            "# 2. Populate/verify EnergyPlus from .eplus-version",
            paste0(runner, ' -e "eplusr::sync_eplus()"'),
            "",
            step3_comment,
            paste0(runner, ' -e "targets::tar_make()"')
        ),
        collapse = "\n"
    )
}

# Single dispatch table for environment-manager templates, markers, and README tokens
use_eplustar__env_spec <- function(env_manager) {
    default_gi_note <- "Ignores .eplus/, data/models/, data/sim/ (omits _targets/ & .Renviron)"
    setup_step3 <- "# 3. Place seed model at data-raw/seed.idf and run the pipeline"
    restore_step3 <- "# 3. Run the incremental pipeline"
    switch(
        env_manager,
        rig = list(
            gitignore_template = "gitignore-rig",
            manifest = c("rproj.toml" = "rproj.toml"),
            markers = c(
                "rproj.toml",
                "rproj.lock",
                ".rvenv",
                ".rvenvlib",
                ".Renviron.rig"
            ),
            tokens = list(
                ENV_MANAGER_LABEL = "managed via `rig proj` / `rproj.toml`",
                ENV_GITIGNORE_NOTE = "Ignores .eplus/, data/models/, data/sim/, .rvenv/, .Renviron.rig (omits _targets/ & .Renviron)",
                ENV_TREE_ENTRY = "rproj.toml          # Pinned R version and R packages (commit rproj.lock, .Renviron, .rvenvlib/ after rig proj lock)",
                ENV_FIRST_SETUP = use_eplustar__env_commands(
                    "# 1. Lock and install R + R packages (commit rproj.lock, .Renviron, and .rvenvlib/ afterwards)",
                    "rig proj lock && rig proj sync",
                    "rig run Rscript",
                    setup_step3
                ),
                ENV_RESTORE_STEPS = use_eplustar__env_commands(
                    "# 1. Restore the locked R version and R packages",
                    "rig proj sync --locked",
                    "rig run Rscript",
                    restore_step3
                )
            )
        ),
        uvr = list(
            gitignore_template = "gitignore",
            manifest = c("uvr.toml" = "uvr.toml"),
            markers = c("uvr.toml", "uvr.lock", ".uvr"),
            tokens = list(
                ENV_MANAGER_LABEL = "managed via `uvr` / `uvr.toml`",
                ENV_GITIGNORE_NOTE = default_gi_note,
                ENV_TREE_ENTRY = "uvr.toml            # Pinned R version and R packages (commit uvr.lock after uvr lock)",
                ENV_FIRST_SETUP = use_eplustar__env_commands(
                    "# 1. Lock and install R + R packages (commit uvr.lock afterwards)",
                    "uvr lock && uvr sync",
                    "uvr run Rscript",
                    setup_step3
                ),
                ENV_RESTORE_STEPS = use_eplustar__env_commands(
                    "# 1. Restore the locked R version and R packages",
                    "uvr sync",
                    "uvr run Rscript",
                    restore_step3
                )
            )
        ),
        renv = list(
            gitignore_template = "gitignore",
            manifest = character(0L),
            markers = c("renv.lock", "renv"),
            tokens = list(
                ENV_MANAGER_LABEL = "managed via `renv`",
                ENV_GITIGNORE_NOTE = default_gi_note,
                ENV_TREE_ENTRY = "renv.lock           # Generated by renv::init() / renv::snapshot() (commit to Git)",
                ENV_FIRST_SETUP = use_eplustar__env_commands(
                    "# 1. Initialize renv and snapshot renv.lock (commit renv.lock afterwards)",
                    'Rscript -e "renv::init()"',
                    "Rscript",
                    setup_step3
                ),
                ENV_RESTORE_STEPS = use_eplustar__env_commands(
                    "# 1. Restore the locked R packages from renv.lock",
                    'Rscript -e "renv::restore()"',
                    "Rscript",
                    restore_step3
                )
            )
        )
    )
}

# Reject switching env_manager on a directory that already holds another manager's files
# shortcut: checks materialized manager files/dirs only; does not parse README.md
# prose for pre-renv::init() scaffolds or inspect dangling symlinks.
use_eplustar__check_env_conflict <- function(
    root,
    env_manager,
    call = rlang::caller_env()
) {
    if (!dir.exists(root)) {
        return(invisible(NULL))
    }

    others <- setdiff(c("rig", "uvr", "renv"), env_manager)
    for (other in others) {
        markers <- use_eplustar__env_spec(other)$markers
        paths <- file.path(root, markers)
        present <- markers[file.exists(paths) | dir.exists(paths)]
        if (length(present)) {
            eplustar__abort(
                c(
                    "Target directory already contains {.val {other}} environment files ({.path {present}}).",
                    "i" = "Pass {.code env_manager = \"{other}\"} to keep the existing manager, or remove those files manually before switching to {.val {env_manager}}."
                ),
                class = "eplustar_invalid_arg",
                call = call
            )
        }
    }

    invisible(NULL)
}

# Read a bundled template from inst/templates/ and substitute {{KEY}} tokens in a single pass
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
    matches <- gregexpr("\\{\\{[A-Z0-9_]+\\}\\}", lines, perl = TRUE)
    regmatches(lines, matches) <- lapply(
        regmatches(lines, matches),
        function(hits) {
            if (!length(hits)) {
                return(hits)
            }
            keys <- substr(hits, 3L, nchar(hits) - 2L)
            known <- keys %in% names(tokens)
            hits[known] <- vapply(
                keys[known],
                function(k) tokens[[k]],
                character(1L),
                USE.NAMES = FALSE
            )
            hits
        }
    )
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
#' `data-raw/`, `data/figures/`, `data/tables/`, and environment configuration
#' (`rproj.toml` when `env_manager = "rig"`, `uvr.toml` when
#' `env_manager = "uvr"`, or `renv` setup instructions when
#' `env_manager = "renv"`).
#'
#' The generated `.gitignore` intentionally ignores `.eplus/`, `data/models/`,
#' and `data/sim/` (plus the standard `# rig rvenv` block ignoring `/.rvenv/`
#' and `/.Renviron.rig` when `env_manager = "rig"`) while omitting `_targets/`
#' (managed by `targets`'s own `_targets/.gitignore`) and `.Renviron` (which is
#' committed under `rig proj` and can safely store non-sensitive project
#' environment defaults such as `TZ=UTC` or `EPLUSR_STRICT=true`).
#'
#' For `env_manager = "rig"`, authors initialize and commit the environment with
#' `rig proj lock && rig proj sync` (which also creates `.Renviron` and
#' `.rvenvlib/`), and collaborators reproduce the locked environment with
#' `rig proj sync --locked`, followed by `rig run Rscript -e "eplusr::sync_eplus()"`
#' and `rig run Rscript -e "targets::tar_make()"`. Switching `env_manager` in a
#' directory that already holds another manager's files aborts to prevent mixed
#' manifests or exposing `.Renviron.rig`.
#'
#' @param path Character scalar path to the target project directory. Created
#'   recursively if it does not yet exist. Defaults to `"."`.
#' @param eplus Optional character or [base::numeric_version] vector of exact
#'   `major.minor.patch` EnergyPlus version(s) written to `.eplus-version` (one
#'   per line). When `NULL` (default), uses the newest installed EnergyPlus
#'   version from [eplusr::avail_eplus()], or aborts if no EnergyPlus
#'   installation is currently detected.
#' @param r_version Optional character scalar or [base::numeric_version] giving
#'   the R version recorded in `rproj.toml` / `uvr.toml` and `README.md`.
#'   Defaults to the active R session version.
#' @param env_manager Character scalar selecting the R environment manager
#'   template: `"rig"` (default), `"uvr"`, or `"renv"`.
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
#' use_eplustar("my-uvr-study", eplus = "25.1.0", env_manager = "uvr")
#' use_eplustar("my-renv-study", eplus = c("24.2.0", "25.1.0"), env_manager = "renv")
#' }
#'
#' @export
use_eplustar <- function(
    path = ".",
    eplus = NULL,
    r_version = NULL,
    env_manager = c("rig", "uvr", "renv"),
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
    use_eplustar__check_env_conflict(root, env_manager)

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
    env_spec <- use_eplustar__env_spec(env_manager)

    # Create standard tracked compendium directories (add .gitkeep if empty)
    dir.create(file.path(root, "R"), recursive = TRUE, showWarnings = FALSE)
    for (rel_dir in c("data-raw", "data/figures", "data/tables")) {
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
            PROJECT_NAME_TOML = use_eplustar__toml_escape(project_name),
            EPLUS_VERSIONS = paste(eplus_vers, collapse = "\n"),
            EPLUS_LIST = paste(eplus_vers, collapse = ", "),
            R_VERSION = r_ver
        ),
        env_spec$tokens
    )

    file_map <- c(
        ".eplus-version" = "eplus-version",
        ".gitignore" = env_spec$gitignore_template,
        "_targets.R" = "targets.R",
        "R/measures.R" = "measures.R",
        "README.md" = "README.md",
        env_spec$manifest
    )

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

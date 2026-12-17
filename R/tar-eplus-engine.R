# Extract unique scalar EnergyPlus version strings from any eplusr job handle
# (falling back to reading unique IDF paths for EplusGroupJob, which omits $version())
tar_eplus_engine__job_versions <- function(job, idf_paths) {
    if (is.function(job$version)) {
        return(unique(as.character(job$version())))
    }

    unique_paths <- unique(as.character(idf_paths))
    vers <- character(length(unique_paths))
    for (i in seq_along(unique_paths)) {
        idf <- eplusr::read_idf(unique_paths[[i]])
        vers[[i]] <- as.character(idf$version())
        rm(idf)
    }

    unique(vers)
}

# Single internal seam returning the active eplusr engine adapter (thin
# passthrough over native eplusr calls; substituted in offline tests)
tar_eplus_engine__current <- function() {
    list(
        # Construct an EplusJob handle for a single model + optional weather
        eplus_job = function(idf, epw) {
            eplusr::eplus_job(idf, epw)
        },
        # Construct an EplusGroupJob handle for multi-model batch runs
        group_job = function(idfs, epws) {
            eplusr::group_job(idfs, epws)
        },
        # Construct a ParametricJob handle for measure/parameter sweeps
        param_job = function(idf, epws) {
            eplusr::param_job(idf, epws)
        },
        # Resolve unique scalar EnergyPlus version strings required by the job
        job_versions = tar_eplus_engine__job_versions,
        # Query active EnergyPlus installation & EPLUSR_EPLUS_VERSIONS policy
        eplus_config = function(ver) {
            suppressWarnings(eplusr::eplus_config(ver))
        },
        # Serialize a portable, relative-path job.json manifest with optional hashes/snapshots
        save_job = function(job, path, hash, snapshot, root) {
            eplusr::save_job(
                x = job,
                path = path,
                overwrite = TRUE,
                relative = TRUE,
                hash = hash,
                snapshot = snapshot,
                root = root
            )
        },
        # Reload and integrity-verify a saved job.json manifest for extraction
        read_job = function(manifest) {
            eplusr::read_job(manifest, validate = TRUE, verify = "error")
        }
    )
}

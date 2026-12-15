# Pure eplusr measure functions loaded automatically by targets::tar_source().
# Each measure receives an eplusr::Idf object as its first argument and returns
# the modified Idf (never serialize R6 objects across targets).

set_north_axis <- function(idf, axis = 0) {
    idf$Building$set(north_axis = axis)
    idf
}

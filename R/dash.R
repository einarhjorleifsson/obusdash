# dash.R — the few helpers the dashboard and its check share.

# A stored table back into an obus summary, so that obus::autoplot() draws it.
# Parquet keeps the columns but not the class and attributes the dr_summarise_*()
# verbs set; this puts them back with obus's own constructor (not exported).
as_summary <- function(x, statistic, by) {
  obus:::.dr_new_summary(x, statistic, by)
}

# One species' rectangles in one survey and quarter, the zeros restored: every
# rectangle and year (or decade: `when`) with a haul (cells_hauls) that has no
# stored row caught none, so p and cpue are 0 there. build.R stores the caught
# rows, and the rows whose catch per hour is unknown, only.
cells_for <- function(cells, cells_hauls, survey, quarter, species, when = "Year") {
  keys <- c("Survey", "Quarter", when, "cell_lon", "cell_lat")
  caught <- cells |>
    dplyr::filter(Survey == survey, Quarter == quarter, latin == species) |>
    dplyr::select(dplyr::all_of(keys), n_present, p, cpue) |>
    dplyr::mutate(.stored = TRUE)
  cells_hauls |>
    dplyr::filter(Survey == survey, Quarter == quarter) |>
    dplyr::left_join(caught, by = keys) |>
    dplyr::mutate(latin     = species,
                  .stored   = dplyr::coalesce(.stored, FALSE),
                  n_present = dplyr::if_else(.stored, n_present, 0),
                  p         = dplyr::if_else(.stored, p, 0),
                  cpue      = dplyr::if_else(.stored, cpue, 0),
                  .stored   = NULL)
}

# One species' tows in one survey and quarter, the zeros restored: a tow with
# no stored row did not catch it, and its numbers per hour are 0. build.R
# stores the caught rows, and the rows whose rate per hour is not defined, only.
tows_for <- function(tows, tow_catch, survey, quarter, species) {
  caught <- tow_catch |>
    dplyr::filter(Survey == survey, Quarter == quarter, latin == species) |>
    dplyr::select(.id, present, cpue) |>
    dplyr::mutate(.stored = TRUE)
  tows |>
    dplyr::filter(Survey == survey, Quarter == quarter) |>
    dplyr::left_join(caught, by = ".id") |>
    dplyr::mutate(latin   = species,
                  .stored = dplyr::coalesce(.stored, FALSE),
                  present = dplyr::if_else(.stored, present, FALSE),
                  cpue    = dplyr::if_else(.stored, cpue, 0),
                  .stored = NULL)
}

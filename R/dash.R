# dash.R — the few helpers the dashboard and its check share.

# A stored table back into an obus summary, so that obus::autoplot() draws it.
# Parquet keeps the columns but not the class and attributes the dr_summarise_*()
# verbs set; this puts them back with obus's own constructor (not exported).
as_summary <- function(x, statistic, by) {
  obus:::.dr_new_summary(x, statistic, by)
}

# One species' rectangles in one survey and quarter, the zeros restored: every
# rectangle and year with a haul (cells_hauls) that has no stored row caught
# none, so p and cpue are 0 there. build.R stores the caught rows only.
cells_for <- function(cells, cells_hauls, survey, quarter, species) {
  keys <- c("Survey", "Quarter", "Year", "cell_lon", "cell_lat")
  caught <- cells |>
    dplyr::filter(Survey == survey, Quarter == quarter, latin == species) |>
    dplyr::select(dplyr::all_of(keys), n_present, p, cpue)
  cells_hauls |>
    dplyr::filter(Survey == survey, Quarter == quarter) |>
    dplyr::left_join(caught, by = keys) |>
    dplyr::mutate(latin     = species,
                  n_present = dplyr::coalesce(n_present, 0),
                  p         = dplyr::coalesce(p, 0),
                  cpue      = dplyr::if_else(n_present == 0, 0, cpue))
}

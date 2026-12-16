# check_build.R — the stored tables against obus, asked afresh.
#
# For a few survey, quarter and species combinations, each table the dashboard
# reads must equal what obus's verbs return now, and the rectangle tables, with
# their zeros restored by cells_for(), must equal the zero-filled summary.
# Exact checks need the build and this run to read the same tables release.
#
# Run from the repository's root:  Rscript tests/check_build.R

suppressPackageStartupMessages({
  library(dplyr)
  library(obus)
})
source("R/dash.R")

data <- Sys.getenv("OBUSDASH_OUT", "data")
read <- function(nm) arrow::read_parquet(file.path(data, paste0(nm, ".parquet")))
meta <- readRDS(file.path(data, "meta.rds"))
stopifnot(identical(meta$source, obus:::DR_WEB))

stored <- lapply(c(cpue = "cpue", occurrence = "occurrence", length = "length",
                   cells = "cells", cells_hauls = "cells_hauls", species = "species"),
                 read)

hh <- dr_con("HH") |>
  filter(HaulValidity %in% !!meta$haul_validity) |>
  dr_add_cell()

# A common, a middling and a rare species in each survey and quarter tried
cases <- stored$species |>
  group_by(Survey, Quarter) |>
  filter(n() >= 3) |>
  slice(c(1L, ceiling(n() / 2), n())) |>
  ungroup()
pick <- unique(cases[, c("Survey", "Quarter")])
pick <- pick[unique(round(seq(1, nrow(pick), length.out = min(4, nrow(pick))))), ]
cases <- semi_join(cases, pick, by = c("Survey", "Quarter"))

same <- function(a, b, keys, what) {
  a <- as_tibble(a) |> arrange(across(all_of(keys)))
  b <- as_tibble(b) |> arrange(across(all_of(keys)))
  ok <- isTRUE(all.equal(as.data.frame(a), as.data.frame(b),
                         tolerance = 1e-9, check.attributes = FALSE))
  if (!ok) message("  DIFFERS: ", what, "\n", paste(all.equal(as.data.frame(a), as.data.frame(b),
                                                       tolerance = 1e-9, check.attributes = FALSE),
                                                     collapse = "\n"))
  ok
}

results <- logical()
for (k in seq_len(nrow(cases))) {
  s <- cases$Survey[k]; q <- cases$Quarter[k]; sp <- cases$latin[k]
  h <- hh |> filter(Survey == !!s, Quarter == !!q)
  tag <- sprintf("%s Q%d %s", s, q, sp)
  message(tag)
  yr <- c("Survey", "Quarter", "Year", "latin")

  results[paste(tag, "cpue")] <- same(
    filter(stored$cpue, Survey == s, Quarter == q, latin == sp),
    dr_summarise_cpue(h, sp, Survey, Quarter, Year), yr, "cpue by year")
  results[paste(tag, "occurrence")] <- same(
    filter(stored$occurrence, Survey == s, Quarter == q, latin == sp),
    dr_summarise_occurrence(h, sp, Survey, Quarter, Year), yr, "occurrence by year")
  results[paste(tag, "length")] <- same(
    filter(stored$length, Survey == s, Quarter == q, latin == sp),
    dr_summarise_length(h, sp, Survey, Quarter, Year), c(yr, "length_cm"), "length by year")

  cell_keys <- c("Survey", "Quarter", "Year", "cell_lon", "cell_lat", "latin")
  fresh_occ <- dr_summarise_occurrence(h, sp, Survey, Quarter, Year, cell_lon, cell_lat) |>
    as_tibble() |> filter(!is.na(cell_lon), !is.na(cell_lat))
  fresh_cpue <- dr_summarise_cpue(h, sp, Survey, Quarter, Year, cell_lon, cell_lat) |>
    as_tibble() |> filter(!is.na(cell_lon), !is.na(cell_lat))
  fresh <- fresh_occ |>
    select(all_of(cell_keys), n_hauls, n_present, p) |>
    left_join(select(fresh_cpue, all_of(cell_keys), cpue), by = cell_keys)
  restored <- cells_for(stored$cells, stored$cells_hauls, s, q, sp) |>
    select(all_of(cell_keys), n_hauls, n_present, p, cpue)
  results[paste(tag, "cells")] <- same(restored, fresh, cell_keys, "cells, zeros restored")
}

message(sprintf("\n%d of %d checks pass", sum(results), length(results)))
if (!all(results)) {
  message("Failed: ", paste(names(results)[!results], collapse = "; "))
  quit(status = 1)
}

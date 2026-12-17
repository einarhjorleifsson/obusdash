# check_build.R — the stored tables against obus, asked afresh.
#
# For a few survey, quarter and species combinations, each table the dashboard
# reads must equal what obus's verbs return now, and the rectangle tables, with
# their zeros restored by cells_for(), must equal the zero-filled summary. Each
# tow's catch, its zeros restored by tows_for(), must equal dr_add_catch(), and
# add up to the yearly counts and means.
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
# the options the build passed (absent from a build made before they existed)
interval <- meta$interval %||% "normal"
coarse   <- meta$coarse %||% "keep"

stored <- lapply(c(cpue = "cpue", occurrence = "occurrence", length = "length",
                   cells = "cells", cells_hauls = "cells_hauls",
                   cells_decade = "cells_decade", cells_decade_hauls = "cells_decade_hauls",
                   species = "species", tows = "tows", tow_catch = "tow_catch"),
                 read)

hh <- dr_con("HH") |>
  filter(HaulValidity %in% !!meta$haul_validity) |>
  dr_add_cell() |>
  mutate(Decade = Year - Year %% 10L)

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
    dr_summarise_cpue(h, sp, Survey, Quarter, Year, interval = interval), yr, "cpue by year")
  results[paste(tag, "occurrence")] <- same(
    filter(stored$occurrence, Survey == s, Quarter == q, latin == sp),
    dr_summarise_occurrence(h, sp, Survey, Quarter, Year), yr, "occurrence by year")
  results[paste(tag, "length")] <- same(
    filter(stored$length, Survey == s, Quarter == q, latin == sp),
    dr_summarise_length(h, sp, Survey, Quarter, Year, coarse = coarse), c(yr, "length_cm"), "length by year")

  for (when in c("Year", "Decade")) {
    cell_keys <- c("Survey", "Quarter", when, "cell_lon", "cell_lat", "latin")
    w <- rlang::sym(when)
    fresh_occ <- dr_summarise_occurrence(h, sp, Survey, Quarter, !!w, cell_lon, cell_lat) |>
      as_tibble() |> filter(!is.na(cell_lon), !is.na(cell_lat))
    fresh_cpue <- dr_summarise_cpue(h, sp, Survey, Quarter, !!w, cell_lon, cell_lat) |>
      as_tibble() |> filter(!is.na(cell_lon), !is.na(cell_lat))
    fresh <- fresh_occ |>
      select(all_of(cell_keys), n_hauls, n_present, p) |>
      left_join(select(fresh_cpue, all_of(cell_keys), cpue), by = cell_keys)
    tables <- if (when == "Year") c("cells", "cells_hauls") else c("cells_decade", "cells_decade_hauls")
    restored <- cells_for(stored[[tables[1]]], stored[[tables[2]]], s, q, sp, when) |>
      select(all_of(cell_keys), n_hauls, n_present, p, cpue)
    results[paste(tag, tables[1])] <- same(restored, fresh, cell_keys,
                                           paste(tables[1], "zeros restored"))
  }

  # each tow's catch against dr_add_catch(), and the yearly tables taken over it
  tw <- tows_for(stored$tows, stored$tow_catch, s, q, sp) |> select(.id, Year, present, cpue)
  fresh_tw <- dr_add_catch(h, sp) |>
    select(.id, Year, present, cpue = n_totalnumber_hour) |>
    collect()
  results[paste(tag, "tows")] <- same(tw, fresh_tw, ".id", "tows zeros restored")
  added <- tw |>
    group_by(Year) |>
    summarise(n_present = sum(present),
              cpue = if (all(is.na(cpue))) NA_real_ else mean(cpue, na.rm = TRUE))
  yearly <- filter(stored$occurrence, Survey == s, Quarter == q, latin == sp) |>
    select(Year, n_present) |>
    left_join(filter(stored$cpue, Survey == s, Quarter == q, latin == sp) |> select(Year, cpue),
              by = "Year")
  results[paste(tag, "tows add up")] <- same(added, yearly, "Year", "tows summed by year")

  # the species list's first and last year caught, from the yearly table
  occ <- filter(stored$occurrence, Survey == s, Quarter == q, latin == sp, n_present > 0)
  row <- filter(stored$species, Survey == s, Quarter == q, latin == sp)
  results[paste(tag, "first/last year")] <-
    identical(c(row$first_year, row$last_year), c(min(occ$Year), max(occ$Year)))
}

message(sprintf("\n%d of %d checks pass", sum(results), length(results)))
if (!all(results)) {
  message("Failed: ", paste(names(results)[!results], collapse = "; "))
  quit(status = 1)
}

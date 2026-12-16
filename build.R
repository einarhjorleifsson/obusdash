# build.R — the dashboard's tables, pre-computed with obus's own verbs.
#
# Every number the dashboard shows comes from a dr_summarise_*() call made
# here, for every survey, quarter and species, so the dashboard carries obus's
# rules (the zeros, DataType, the SpeciesValidity reduction) and implements
# none of its own. The app only filters these tables and sums haul counts.
#
# The tables are a product of the obus release they were built with (the
# tables-v<version> release it reads), recorded in data/meta.rds. Rebuild them
# when obus moves to a new release.
#
# Run from the repository's root:  Rscript build.R
# Writes data/*.parquet and data/meta.rds (gitignored).

suppressPackageStartupMessages({
  library(dplyr)
  library(obus)
})

# For a trial run: OBUSDASH_ONLY="ROCKALL,SNS" builds those surveys alone,
# into OBUSDASH_OUT if set.
out  <- Sys.getenv("OBUSDASH_OUT", "data")
only <- strsplit(Sys.getenv("OBUSDASH_ONLY"), ",")[[1]]
dir.create(out, showWarnings = FALSE, recursive = TRUE)

# Which hauls count: valid hauls (V), and N, "no oxygen", a code only BITS
# uses. ICES's BITS index counts V and N (Indices_Calculation_Steps_BITS,
# Annex 2). An N station records a zero catch where the bottom water has no
# oxygen, and it may not have been towed at all: only the hydrography is taken
# (the variance-estimation workshop report). Outside BITS this is V alone.
HAUL_VALIDITY <- c("V", "N")
# Species per call for the rectangle tables, whose zero-filled form is large
CHUNK <- 150

say <- function(...) message(format(Sys.time(), "%H:%M:%S"), "  ", sprintf(...))
t0 <- Sys.time()

hh <- dr_con("HH") |>
  filter(HaulValidity %in% !!HAUL_VALIDITY) |>
  dr_add_cell()
hl_summary <- dr_con("HL_summary")
known <- dr_con("species") |> select(Valid_Aphia) |> collect() |> pull()

sq <- hh |> distinct(Survey, Quarter) |> arrange(Survey, Quarter) |> collect()
if (length(only)) sq <- filter(sq, Survey %in% only)

res <- list(hauls = list(), cpue = list(), cpue_gear = list(), occurrence = list(),
            length = list(), cells = list(), cells_hauls = list())

for (i in seq_len(nrow(sq))) {
  s <- sq$Survey[i]
  q <- sq$Quarter[i]
  h <- hh |> filter(Survey == !!s, Quarter == !!q)

  # the species this survey and quarter reported, in the hauls that count
  spp <- hl_summary |>
    semi_join(h, by = ".id") |>
    filter(!is.na(Valid_Aphia)) |>
    distinct(Valid_Aphia) |>
    pull()
  spp <- intersect(spp, known)
  say("%s Q%d: %d species", s, q, length(spp))

  res$hauls[[i]]       <- dr_summarise_hauls(h, Survey, Quarter, Year, Gear, Country)
  res$cells_hauls[[i]] <- dr_summarise_hauls(h, Survey, Quarter, Year, cell_lon, cell_lat)
  if (!length(spp)) next

  res$cpue[[i]]       <- dr_summarise_cpue(h, spp, Survey, Quarter, Year)
  res$cpue_gear[[i]]  <- dr_summarise_cpue(h, spp, Survey, Quarter, Year, Gear)
  res$occurrence[[i]] <- dr_summarise_occurrence(h, spp, Survey, Quarter, Year)
  res$length[[i]]     <- dr_summarise_length(h, spp, Survey, Quarter, Year)

  # By rectangle and year, kept only where the species was caught: the zeros
  # are every other rectangle in cells_hauls, and the app restores them.
  chunks <- split(spp, ceiling(seq_along(spp) / CHUNK))
  res$cells[[i]] <- bind_rows(lapply(chunks, function(sp) {
    keys <- c("Survey", "Quarter", "Year", "cell_lon", "cell_lat", "latin")
    occ <- dr_summarise_occurrence(h, sp, Survey, Quarter, Year, cell_lon, cell_lat)
    cp  <- dr_summarise_cpue(h, sp, Survey, Quarter, Year, cell_lon, cell_lat)
    occ |>
      as_tibble() |>
      filter(n_present > 0, !is.na(cell_lon), !is.na(cell_lat)) |>
      select(all_of(keys), n_hauls, n_present, p) |>
      left_join(as_tibble(cp) |> select(all_of(keys), cpue), by = keys)
  }))
}

tables <- lapply(res, function(x) bind_rows(lapply(x, as_tibble)))
tables$cells_hauls <- filter(tables$cells_hauls, !is.na(cell_lon), !is.na(cell_lat))

# The species list of each survey and quarter, ordered by how often caught
tables$species <- tables$occurrence |>
  group_by(Survey, Quarter, latin) |>
  summarise(n_hauls   = sum(n_hauls),
            n_present = sum(n_present),
            first_year = min(Year[n_present > 0]),
            last_year  = max(Year[n_present > 0]),
            .groups = "drop") |>
  mutate(share = n_present / n_hauls) |>
  arrange(Survey, Quarter, desc(share))

for (nm in names(tables)) {
  arrow::write_parquet(tables[[nm]], file.path(out, paste0(nm, ".parquet")),
                       compression = "zstd")
  say("%-12s %9d rows  %6.1f MB", nm, nrow(tables[[nm]]),
      file.size(file.path(out, paste0(nm, ".parquet"))) / 1e6)
}

saveRDS(list(obus = as.character(utils::packageVersion("obus")),
             source = obus:::DR_WEB,   # the tables release read; not exported by obus
             built = Sys.time(),
             haul_validity = HAUL_VALIDITY),
        file.path(out, "meta.rds"))
say("done in %.1f min", as.numeric(difftime(Sys.time(), t0, units = "mins")))

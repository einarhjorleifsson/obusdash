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
# The yearly catch per hour gets obus's bootstrap interval: the normal one is
# floored at 0 for about half of the species-years with a catch, nearly all of
# rarely caught species. The maps show no interval, so they keep the default.
INTERVAL <- "bootstrap"
# Length classes wider than 1 cm (5 cm in some NS-IBTS years) are spread evenly
# over their 1 cm classes, for display: kept, they draw a comb beside the 1 cm
# years. share_spread says where it was assumed.
COARSE <- "spread"

say <- function(...) message(format(Sys.time(), "%H:%M:%S"), "  ", sprintf(...))
t0 <- Sys.time()

# Decade: the maps pool a rectangle's hauls over ten years, where one year
# often holds one or two hauls and a share of them says little.
hh <- dr_con("HH") |>
  filter(HaulValidity %in% !!HAUL_VALIDITY) |>
  dr_add_cell() |>
  mutate(Decade = Year - Year %% 10L)
hl_summary <- dr_con("HL_summary")
known <- dr_con("species") |> select(Valid_Aphia) |> collect() |> pull()

sq <- hh |> distinct(Survey, Quarter) |> arrange(Survey, Quarter) |> collect()
if (length(only)) sq <- filter(sq, Survey %in% only)

res <- list(hauls = list(), cpue = list(), occurrence = list(),
            length = list(), cells = list(), cells_hauls = list(),
            cells_decade = list(), cells_decade_hauls = list(),
            tows = list(), tow_catch = list())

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
  res$cells_decade_hauls[[i]] <- dr_summarise_hauls(h, Survey, Quarter, Decade, cell_lon, cell_lat)
  # Each tow, for the one-year map: where it was shot and where it was hauled
  # (missing where HH has no such position; about a fifth of hauls have no
  # haul position)
  res$tows[[i]] <- h |>
    select(Survey, Quarter, Year, .id, lon = ShootLongitude, lat = ShootLatitude,
           hlon = HaulLongitude, hlat = HaulLatitude) |>
    collect()
  if (!length(spp)) next

  res$cpue[[i]]       <- dr_summarise_cpue(h, spp, Survey, Quarter, Year, interval = INTERVAL)
  res$occurrence[[i]] <- dr_summarise_occurrence(h, spp, Survey, Quarter, Year)
  res$length[[i]]     <- dr_summarise_length(h, spp, Survey, Quarter, Year, coarse = COARSE)

  # By rectangle and year, and by rectangle and decade, kept only where the
  # species was caught: the zeros are every other rectangle in cells_hauls
  # (cells_decade_hauls), and the app restores them. A rectangle none of whose
  # hauls has a known duration has no catch per hour even where nothing was
  # caught (obus decides that by the haul), so it is kept too: what the app
  # restores is then exactly zero.
  chunks <- split(spp, ceiling(seq_along(spp) / CHUNK))
  by_cell <- function(when) bind_rows(lapply(chunks, function(sp) {
    keys <- c("Survey", "Quarter", when, "cell_lon", "cell_lat", "latin")
    occ <- dr_summarise_occurrence(h, sp, Survey, Quarter, !!rlang::sym(when), cell_lon, cell_lat)
    cp  <- dr_summarise_cpue(h, sp, Survey, Quarter, !!rlang::sym(when), cell_lon, cell_lat)
    occ |>
      as_tibble() |>
      filter(!is.na(cell_lon), !is.na(cell_lat)) |>
      select(all_of(keys), n_hauls, n_present, p) |>
      left_join(as_tibble(cp) |> select(all_of(keys), cpue), by = keys) |>
      filter(n_present > 0 | is.na(cpue))
  }))
  res$cells[[i]]        <- by_cell("Year")
  res$cells_decade[[i]] <- by_cell("Decade")

  # Each tow's catch, from dr_add_catch(), the table the means above are taken
  # over: numbers per hour, the route dr_summarise_cpue() takes. As for the
  # rectangles, it is kept only where the species was caught or where the rate
  # is not defined on the tow, and the app restores the zeros.
  res$tow_catch[[i]] <- bind_rows(lapply(chunks, function(sp) {
    dr_add_catch(h, sp) |>
      filter(present | is.na(n_totalnumber_hour)) |>
      select(Survey, Quarter, .id, latin, present, cpue = n_totalnumber_hour) |>
      collect()
  }))
}

tables <- lapply(res, function(x) bind_rows(lapply(x, as_tibble)))
tables$cells_hauls <- filter(tables$cells_hauls, !is.na(cell_lon), !is.na(cell_lat))
tables$cells_decade_hauls <- filter(tables$cells_decade_hauls, !is.na(cell_lon), !is.na(cell_lat))

# The species list of each survey and quarter, ordered by how often caught
tables$species <- tables$occurrence |>
  group_by(Survey, Quarter, latin) |>
  # the years first: summarise() reads each new column, so after n_present is
  # summed, Year[n_present > 0] would be every year
  summarise(first_year = min(Year[n_present > 0]),
            last_year  = max(Year[n_present > 0]),
            n_hauls   = sum(n_hauls),
            n_present = sum(n_present),
            .groups = "drop") |>
  mutate(share = n_present / n_hauls) |>
  arrange(Survey, Quarter, desc(share))

for (nm in names(tables)) {
  arrow::write_parquet(tables[[nm]], file.path(out, paste0(nm, ".parquet")),
                       compression = "zstd")
  say("%-12s %9d rows  %6.1f MB", nm, nrow(tables[[nm]]),
      file.size(file.path(out, paste0(nm, ".parquet"))) / 1e6)
}

# The raw archive behind the tables, for the citation of DATRAS: opus records
# when each file was built from its download, not when ICES was queried, so the
# citation names the archive and that date.
# obus's version number does not change with every commit, so the commit it
# was installed from is recorded too (NA when installed from a plain checkout).
obus_sha <- utils::packageDescription("obus")$RemoteSha
saveRDS(list(obus = as.character(utils::packageVersion("obus")),
             obus_sha = if (is.null(obus_sha)) NA_character_ else substr(obus_sha, 1, 7),
             source = obus:::DR_WEB,   # the tables release read; not exported by obus
             raw = basename(opus::op_archive()),
             raw_built = substr(opus::op_provenance("HH")$built_utc, 1, 10),
             built = Sys.time(),
             haul_validity = HAUL_VALIDITY,
             interval = INTERVAL,
             coarse = COARSE),
        file.path(out, "meta.rds"))
say("done in %.1f min", as.numeric(difftime(Sys.time(), t0, units = "mins")))

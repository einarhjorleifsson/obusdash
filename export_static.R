# export_static.R — the built tables as small JSON files for the static page.
#
# The static dashboard (static/index.qmd) draws in the browser and needs no R:
# it fetches one file when a survey and quarter are picked, and one more when a
# species is. This script cuts data/*.parquet (from build.R) into those files.
# It computes nothing: every number was made by obus in build.R.
#
#   static/data/index.json             surveys and quarters, provenance
#   static/data/coast.json             the coastline, for the maps
#   static/data/<SQ>.json              per survey and quarter: hauls, the
#                                      rectangles fished by year and by
#                                      decade, species list, species
#                                      recorded per year
#   static/data/<SQ>/<n>.json          per species in it: catch per hour,
#                                      probability of capture, lengths, the
#                                      rectangles where caught by year and
#                                      by decade
#   static/data/<SQ>/tows.json         each tow: year, shoot and haul position
#   static/data/<SQ>/tows/<n>.json     per species: the tows that caught it,
#                                      by their place in tows.json, and
#                                      numbers per hour in each
#
# The tow files are fetched only when the one-year map shows the tows.
# Run from the repository's root, after build.R:  Rscript export_static.R

suppressPackageStartupMessages(library(dplyr))

src <- Sys.getenv("OBUSDASH_OUT", "data")   # as build.R writes it
out <- file.path("static", "data")
unlink(out, recursive = TRUE)
dir.create(out, recursive = TRUE)

read <- function(nm) arrow::read_parquet(file.path(src, paste0(nm, ".parquet")))
meta <- readRDS(file.path(src, "meta.rds"))
hauls       <- read("hauls")
cpue        <- read("cpue")
occurrence  <- read("occurrence")
lengths     <- read("length")
cells       <- read("cells")
cells_hauls <- read("cells_hauls")
cells_decade       <- read("cells_decade")
cells_decade_hauls <- read("cells_decade_hauls")
species     <- read("species")
# a tow is named by its place in its survey and quarter's tows.json
tows <- read("tows") |>
  arrange(Survey, Quarter, Year, .id) |>
  group_by(Survey, Quarter) |>
  mutate(i = row_number() - 1L) |>
  ungroup()
tow_catch <- read("tow_catch") |>
  inner_join(select(tows, Survey, Quarter, .id, i), by = c("Survey", "Quarter", ".id")) |>
  select(Survey, Quarter, latin, i, cpue, present) |>
  arrange(Survey, Quarter, latin, i)

# columns, not rows: {"Year": [...], "cpue": [...]}. Measures to four
# significant digits, which is what a plot can show; counts exactly. The
# parquet files store counts as doubles, and four significant digits would
# write 20,883 hauls as 20,880, so a double column that holds only whole
# numbers is written as an integer first.
as_counts <- function(x) {
  if (is.data.frame(x)) {
    whole <- vapply(x, function(v) is.double(v) && all(is.na(v) | (v == round(v) & abs(v) < 2e9)),
                    logical(1))
    x[whole] <- lapply(x[whole], as.integer)
    x
  } else if (is.list(x)) lapply(x, as_counts) else x
}
put <- function(x, path) {
  jsonlite::write_json(as_counts(x), path, dataframe = "columns", digits = I(4),
                       na = "null", auto_unbox = TRUE)
}
sq_id <- function(s, q) paste0(gsub("[^A-Za-z0-9-]", "_", s), "_Q", q)

sq <- distinct(hauls, Survey, Quarter) |>
  arrange(Survey, Quarter) |>
  mutate(id = sq_id(Survey, Quarter))

put(list(meta = list(obus = meta$obus, obus_sha = meta$obus_sha,
                     source = basename(meta$source),
                     raw = meta$raw, raw_built = meta$raw_built,
                     built = format(meta$built, "%Y-%m-%d"),
                     haul_validity = meta$haul_validity,
                     interval = meta$interval, coarse = meta$coarse),
         surveys = sq),
    file.path(out, "index.json"))

# the coastline around the DATRAS surveys, as polygons (maps, as autoplot uses)
w <- maps::map("world", xlim = c(-40, 45), ylim = c(25, 82), fill = TRUE, plot = FALSE)
piece <- cumsum(is.na(w$x))
coast <- tibble(id = piece, lon = round(w$x, 3), lat = round(w$y, 3)) |>
  filter(!is.na(lon))
put(coast, file.path(out, "coast.json"))

# the species files, by survey, quarter and species
species <- species |>
  group_by(Survey, Quarter) |>
  mutate(file = row_number()) |>
  ungroup()
key <- function(x) paste(x$Survey, x$Quarter, x$latin, sep = "\r")
by_key <- function(x, drop) split(select(x, -all_of(drop)), key(x))
drop <- c("Survey", "Quarter", "latin")
parts <- list(cpue       = by_key(cpue, drop),
              occurrence = by_key(occurrence, drop),
              length     = by_key(lengths, drop),
              cells      = by_key(select(cells, -n_hauls), drop),
              cells_decade = by_key(select(cells_decade, -n_hauls), drop))
tow_parts <- by_key(tow_catch, drop)

recorded <- occurrence |>
  filter(n_present > 0) |>
  count(Survey, Quarter, Year, name = "n_species")

n_files <- 0L
for (i in seq_len(nrow(sq))) {
  s <- sq$Survey[i]; q <- sq$Quarter[i]; id <- sq$id[i]
  sp <- filter(species, Survey == s, Quarter == q)
  put(list(
    hauls       = filter(hauls, Survey == s, Quarter == q) |> select(-Survey, -Quarter),
    cells_hauls = filter(cells_hauls, Survey == s, Quarter == q) |> select(-Survey, -Quarter),
    cells_decade_hauls = filter(cells_decade_hauls, Survey == s, Quarter == q) |> select(-Survey, -Quarter),
    recorded    = filter(recorded, Survey == s, Quarter == q) |> select(-Survey, -Quarter),
    species     = select(sp, -Survey, -Quarter)
  ), file.path(out, paste0(id, ".json")))

  dir.create(file.path(out, id, "tows"), recursive = TRUE)
  put(filter(tows, Survey == s, Quarter == q) |> select(Year, lon, lat, any_of(c("hlon", "hlat"))),
      file.path(out, id, "tows.json"))
  for (j in seq_len(nrow(sp))) {
    k <- paste(s, q, sp$latin[j], sep = "\r")
    put(lapply(parts, function(p) p[[k]] %||% data.frame()),
        file.path(out, id, paste0(sp$file[j], ".json")))
    put(tow_parts[[k]] %||% data.frame(i = integer(), cpue = numeric(), present = logical()),
        file.path(out, id, "tows", paste0(sp$file[j], ".json")))
    n_files <- n_files + 1L
  }
}

f <- list.files(out, recursive = TRUE, full.names = TRUE)
message(sprintf("%d species files, %d files in all, %.1f MB; largest %.0f KB (%s)",
                n_files, length(f), sum(file.size(f)) / 1e6,
                max(file.size(f)) / 1e3, basename(f[which.max(file.size(f))])))

# release_static.R — pack the static page's data for a GitHub release.
#
# The static page (static/index.qmd) is published on GitHub Pages by
# .github/workflows/pages.yml. The data it reads are not in git: they go up as
# one archive, static-data.tar.gz, attached to a release of this repository,
# and the workflow downloads the release that DATA_RELEASE names.
#
# While the dashboard is being developed there is one release, data-dev, and
# each build overwrites its archive. Later, a release named for its version
# (data-v2026.12, say) is made once and never overwritten, as obus's tables
# releases are. Either way the page states which build it shows: the sidebar
# reads the obus version, the tables release and the build date from the data.
#
# Run from the repository's root, after export_static.R:
#   Rscript release_static.R             # data-dev
#   Rscript release_static.R data-v...   # a release that is never overwritten
# It packs the archive and writes DATA_RELEASE, and prints the gh commands
# that upload it. It uploads nothing itself.

DEV <- "data-dev"
args <- commandArgs(trailingOnly = TRUE)
tag  <- if (length(args)) args[[1]] else DEV
stopifnot(grepl("^data-[A-Za-z0-9.-]+$", tag))

src <- file.path("static", "data")
if (!file.exists(file.path(src, "index.json"))) {
  stop("No ", src, "/index.json: run build.R and export_static.R first.")
}
meta <- jsonlite::read_json(file.path(src, "index.json"))$meta

dir.create("release", showWarnings = FALSE)
archive <- file.path("release", "static-data.tar.gz")
unlink(archive)
# R's own tar writes plain archives, without the macOS extended attributes
# that GNU tar on the GitHub runner warns about. Paths are relative to static/.
old <- setwd("static")
utils::tar(file.path("..", archive), files = "data", compression = "gzip", tar = "internal")
setwd(old)

writeLines(tag, "DATA_RELEASE")

notes <- sprintf(paste0("Data for the static dashboard. Built %s with obus %s%s from ",
                        "%s; hauls with HaulValidity %s."),
                 meta$built, meta$obus,
                 if (is.null(meta$obus_sha) || is.na(meta$obus_sha)) "" else sprintf(" (%s)", meta$obus_sha),
                 meta$source,
                 paste(unlist(meta$haul_validity), collapse = " or "))
q <- function(x) shQuote(x, type = "sh")

cat(sprintf("\n%s: %.1f MB, for release %s. DATA_RELEASE names it.\n",
            archive, file.size(archive) / 1e6, tag))
if (identical(tag, DEV)) {
  cat("\nThe first time, create the release:\n",
      sprintf("  gh release create %s %s --prerelease --title %s --notes %s\n",
              tag, archive, q(tag), q(notes)),
      "\nAfter that, overwrite its archive and notes:\n",
      sprintf("  gh release upload %s %s --clobber\n", tag, archive),
      sprintf("  gh release edit %s --notes %s\n", tag, q(notes)),
      "\nAn upload does not start the workflow: start it by hand,\n",
      "  gh workflow run pages.yml\n", sep = "")
} else {
  cat("\nCreate the release. It is never overwritten: a refresh is a new one.\n",
      sprintf("  gh release create %s %s --title %s --notes %s\n",
              tag, archive, q(tag), q(notes)),
      "\nThen commit DATA_RELEASE and push, which publishes the page.\n", sep = "")
}

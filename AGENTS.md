# obusdash: an interactive dashboard of the DATRAS surveys

A Quarto dashboard over ICES DATRAS survey data, in two versions over the same
pre-computed tables: one with a Shiny server, and a static one that needs
neither R nor a server to view. You pick a survey, a quarter
and a species, and it shows catch per hour and probability of capture by year,
length distributions, maps by ICES rectangle, and the survey's hauls. It is built
on obus (`../obus`), which owns the data access and the statistics. Read
`../obus/AGENTS.md` before changing anything here that touches what a number
means.

## How it works

- **`build.R`** pre-computes every table the dashboard shows. It calls obus's
  exported `dr_summarise_*()` verbs once per survey and quarter, for every
  species that survey and quarter reported, and writes them to `data/`
  (gitignored). The tables come from the obus release that was installed when
  they were built, which is recorded in `data/meta.rds`. Rebuild them when obus
  moves to a new tables release.
- **`dashboard.qmd`** is a Quarto dashboard with `server: shiny`. It reads
  `data/` once at startup. After that, a change of survey, quarter or species is
  an in-memory filter and a redraw with obus's `autoplot()`. Run it with
  `quarto serve dashboard.qmd`.
- **`export_static.R`** cuts `data/` into small JSON files in `static/data/`
  (gitignored): one index, one coastline, one file per survey and quarter, and
  one per species within it. It computes nothing. Measures are written to four
  significant digits, which is what a plot can show, and counts exactly.
- **`static/index.qmd`** is the static dashboard: the same pages, drawn in the
  browser with Observable Plot. Picking a survey and quarter fetches one file,
  and picking a species one more. Render it with `quarto render` inside
  `static/`, and serve the `static/` folder over http, because a page opened
  from disk cannot fetch its data. Plot and d3 come from a CDN
  (cdn.jsdelivr.net), so viewing needs a network connection.
- **`R/dash.R`** holds the helpers that the dashboard and the check share.
- **`tests/check_build.R`** asks obus afresh for a sample of survey, quarter
  and species combinations, and requires the stored tables to equal the
  answers.

## Rules

- **Every number comes from an obus verb.** The dashboard filters the stored
  tables and adds up haul counts. It computes no statistic of its own, so
  obus's rules hold here unchanged: the zeros, `DataType` and the
  `SpeciesValidity` reduction. If a panel needs a statistic obus does not
  give, add it to obus.
- **The rectangle tables keep only the rectangles where the species was
  caught.** A rectangle and year with hauls but no row caught none, and
  `cells_for()` restores those zeros from `cells_hauls`, and the static page's
  `cells` does the same in JavaScript. Filled with zeros, the tables would be
  about forty times larger.
- **Which hauls count:** `HaulValidity` V, plus N, which only BITS uses. This
  is ICES's BITS index rule (`Indices_Calculation_Steps_BITS`, Annex 2), and
  the user chose to keep it on 2026-12-16. An N station is a zero catch entered
  where the bottom water had no oxygen, and often it was not towed: many have
  no positive `HaulDuration`, and almost none have a catch record. A zero in
  water with no oxygen is a real zero. Dropping these stations would make
  spreading anoxia read as higher catch rates. In exchange, they count as hauls
  in the haul counts and in the denominator of the probability of capture, and
  the sidebar says so. The rule is set in `build.R`, and the sidebar text
  follows from `data/meta.rds`.
- **Safeguards on the Trends page** (obus Principle 9): the hauls per year by
  gear, and the species the survey recorded each year, sit beside the trend.
  The panel titles say which route each number comes from: the submitted
  `TotalNumber` for catch per hour, the length measurements for lengths.

## Two obus internals it borrows

- `obus:::.dr_new_summary()`, in `as_summary()`. Parquet drops the class and
  attributes that `autoplot()` reads, and this puts them back.
- `obus:::DR_WEB`, in `build.R`, which records the tables release that was read.

Both fail loudly if obus changes them. Each one is a candidate for an export
from obus.

## The static page and Quarto's OJS

Three things Quarto's OJS (1.8) needs. Each fails silently or with a misleading
error, and the header of `static/index.qmd` repeats them:
- no `??`, which its parser rejects; use `||`;
- no cell of the form `x = ({...})`, which is left undefined, so that
  everything reading `x` fails with "x is not defined"; write a block;
- Quarto sizes a plot to its card only when the cell calls `Plot.plot({...})`
  with every option written out, with no `...spread`. So the helpers return
  plot options, and each card names the options it passes. The maps pass
  `height: undefined`, so that their aspect ratio sets the height; the tiles
  and the length panels set their own height from their number of rows. A
  card that should fill its card passes no `height` at all: an option that
  is present but undefined still overrides the card's height.

Quarto measures a card from its own output element, which is why the page
carries two CSS rules (in its YAML header):
- OJS keeps each cell's code on the page in a hidden block that still takes
  part of the card's height from the plot; the rule removes it from the card.
  `echo: false` does not.
- Below 576px Quarto stacks the cards and sizes each to its content, so a plot
  drawn at zero height keeps its card at zero. A minimum height there breaks
  that loop; wider, it must not apply, or the cards could not shrink to fit.

Plots on a page that is not showing are drawn at zero size and redrawn when
the page is opened. That fills the console with negative-size errors from
Plot, which do no harm.

Checked on 2026-12-16 against R for three survey, quarter and species
combinations: the rectangles restored by `cells`, and the catch per hour by
year, agree with `cells_for()` and the stored tables, to the four digits
written.

## Publishing on GitHub Pages

The page's data are not in git. `release_static.R` packs `static/data/` into
`release/static-data.tar.gz` (gitignored), writes the release's name to
`DATA_RELEASE`, and prints the `gh` commands that upload it; it uploads
nothing itself. `.github/workflows/pages.yml` downloads the release that
`DATA_RELEASE` names, renders `static/index.qmd` with Quarto pinned to the
version it was checked on, and deploys `static/`. It needs no R.

- **While the dashboard is developed, there is one release, `data-dev`,** and
  each build overwrites its archive (the user's choice, 2026-12-16). An upload
  does not start the workflow, so it is started by hand after one. The page
  stays honest about what it shows: the sidebar reads the build date, the obus
  version and the tables release from the data.
- **Later, a release named for its version is made once and never
  overwritten**, as obus's tables releases are; `DATA_RELEASE` then pins it,
  and a refresh is a new release and a commit.
- The steps were rehearsed locally on 2026-12-16: the archive unpacks to files
  identical to `static/data/`, and the page renders from it and draws. The
  workflow itself has not run on GitHub.

## Next

- Before the first publish: a settled name (it is the page's address), a
  public repository (Pages from a private one needs a paid plan), and Pages set
  to take its source from GitHub Actions. The page should also cite ICES
  DATRAS as the data source.
- Not yet ported to the static page: clicking a row of the species table to
  pick that species.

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
  they were built, which is recorded in `data/meta.rds` with the options the
  build passed. Rebuild them when obus
  moves to a new tables release. Two tables are per tow, for the one-year map:
  `tows` (each haul's year, shoot position and haul position) and `tow_catch` (each haul's
  numbers per hour from `dr_add_catch()`).
- **`dashboard.qmd`** is a Quarto dashboard with `server: shiny`, with the
  static page's pages and layout. It reads `data/` once at startup. After that,
  a change of survey, quarter or species is an in-memory filter and a redraw
  with the ggplot2 helpers in `R/draw.R`, the twins of the static page's.
  Clicking a row of the species table picks that species. Run it with
  `quarto serve dashboard.qmd`. That re-renders when the `.qmd` changes but
  reads `R/` only at startup, so restart it after editing `R/draw.R`. The
  plots draw °, ≥ and –, which R in a C locale (started with no `LANG`) draws
  as dots, so the setup sets a UTF-8 character locale when it has none.
- **`export_static.R`** cuts `data/` into small JSON files in `static/data/`
  (gitignored): one index, one coastline, one file per survey and quarter, and
  one per species within it; and in each survey and quarter's folder its tows
  (`tows.json`) and each species' catch in them (`tows/<n>.json`), which the
  page fetches only when the map shows the tows. It computes nothing. Measures
  are written to four significant digits, which is what a plot can show, and
  counts exactly; positions therefore to about 0.01°.
- **`static/index.qmd`** is the static dashboard, drawn in the browser with
  Observable Plot. Picking a survey and quarter fetches one file, and picking a
  species one more. Its pages: **Overview**, the page a link without a page
  opens (the user's call, 2026-12-17: catch per hour by year top left, the
  one-year map top right, the year-by-year lengths below; the same cards as on
  their own pages, drawn by the same functions, so they cannot drift apart;
  the map's year is the year picked, the latest by default), **Trends** (catch per hour and the share of
  hauls that caught it, by year), **Lengths** (numbers per hour at length, year
  by year, in a form chosen by how often the species is caught, and the year
  picked), **Maps** (by decade and for one year, either measure, as tiles or
  bubbles, and the tows), and **The survey** (hauls by gear and by country,
  species recorded per year, the species table). Every plot card has Copy, PNG
  and SVG buttons (on hover) that save the card as one picture: its title,
  subtitle, plots, and a caption citing DATRAS and obus. Render it with `quarto render` inside
  `static/`, and serve the `static/` folder over http, because a page opened
  from disk cannot fetch its data. Plot and d3 come from a CDN
  (cdn.jsdelivr.net), so viewing needs a network connection.
- **`R/dash.R`** holds the helpers that the Shiny dashboard and the check
  share; **`R/draw.R`** the Shiny dashboard's plots.
- **`tests/check_build.R`** asks obus afresh for a sample of survey, quarter
  and species combinations, and requires the stored tables to equal the
  answers.

## Rules

- **Two pages, one layout.** A change to what a page shows goes into both
  `static/index.qmd` and `dashboard.qmd` with `R/draw.R`. The static page is
  the one published, so it leads.
- **Every number comes from an obus verb.** The dashboard filters the stored
  tables and adds up haul counts. It computes no statistic of its own, so
  obus's rules hold here unchanged: the zeros, `DataType` and the
  `SpeciesValidity` reduction. If a panel needs a statistic obus does not
  give, add it to obus.
- **The rectangle tables keep only the rectangles where the species was
  caught,** by year (`cells`) and by decade (`cells_decade`). A rectangle with
  hauls but no row caught none, and `cells_for()` restores those zeros from
  `cells_hauls` (`cells_decade_hauls`); the static page's `restore()` does the
  same in JavaScript. Filled with zeros, the tables would be about forty times
  larger. Also kept are the rectangles where no haul had a known duration:
  obus decides whether a haul enters a mean by the haul, so their catch per
  hour is unknown even where nothing was caught, and a restored zero would be
  wrong there. **`tow_catch` is kept the same way**, per tow: only the tows that
  caught the species, or whose rate is not defined; `tows_for()` and the
  page's `towRows()` restore the zeros from `tows`.
- **The maps pool by decade** as well as showing single years: in one year a
  rectangle often holds one or two hauls, and a share of them says little.
  `build.R` groups by `Decade = Year - Year %% 10`, with obus's verbs as for a
  year.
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
- **The static page cites DATRAS** in its sidebar, in the form the DATRAS FAQ
  gives, for the survey, quarter and years on screen. opus records when its
  archive was built from the download, not when ICES was queried, so the
  citation names the raw archive and that date; `build.R` records both in
  `data/meta.rds`.
- **Trends draw a point and its interval per year**, with nothing drawn across
  a year the survey did not run; such years are grey columns (the user's call,
  2026-12-17: a line across them reads as a measurement, and a zero year is
  then also distinct from a gap). The interval is obus's: for numbers per hour
  the percentile bootstrap over the hauls (`interval = "bootstrap"`, since
  2026-12-17: the normal approximation is floored at 0 for about half of the
  species-years with a catch, nearly all of rarely caught species), for the
  share Wilson's. The maps show no interval and use the default.
- **Safeguards** (obus Principle 9). On Trends, where a species was first
  recorded after the survey's first year, a dashed rule marks that year and
  the panel says that an earlier zero may be the survey not recording it
  rather than not catching it (NIGFS Q1 records no cod before 2008). The
  survey-level panels, hauls by gear and species recorded per year, are on The
  survey page, not beside each species' trend (the user's call, 2026-12-16).
  Each panel says which route its numbers come from: the submitted totals for
  catch per hour, the length measurements for lengths.
- **Caught but not counted** (2026-12-17, from NS-IBTS Q3 *Neptunea antiqua*,
  recorded only as present). obus leaves a haul that caught the species but
  gave no number out of the mean, returns `n_unknown`, and where that is every
  haul that caught it, returns no catch per hour instead of a mean over the
  hauls that caught nothing. On Trends such a year is a pale column, not a
  point at 0, and a year whose mean leaves out a tenth or more of the hauls
  that caught it is an open point (its mean is too low; below a tenth it
  cannot show, as for BTS Q3 sole, where it is at most a few per cent, and
  only the tip gives the count). On the maps, numbers per hour, a rectangle
  where it was caught but not counted carries a ×. The year picked on Lengths
  says how many hauls that caught it have no measured lengths.
- **No split of catch per hour by gear** (the user's call, 2026-12-16): the
  build makes no table by gear, and neither page offers it. Hauls by gear stay
  on The survey page.

## Two obus internals it borrows

- `obus:::.dr_new_summary()`, in `as_summary()`. Parquet drops the class and
  attributes that `autoplot()` reads, and this puts them back.
- `obus:::DR_WEB`, in `build.R`, which records the tables release that was read.

Both fail loudly if obus changes them. Each one is a candidate for an export
from obus.

## The static page and Quarto's OJS

Two things Quarto's OJS (1.8) needs. Each fails silently or with a misleading
error, and the header of `static/index.qmd` repeats them:
- no `??`, which its parser rejects; use `||`;
- no cell of the form `x = ({...})`, which is left undefined, so that
  everything reading `x` fails with "x is not defined"; write a block.

**Every plot sizes itself, with `fit()`.** Quarto sizes a plot to its card only
for a cell that calls `Plot.plot({...})` with every option written out, and it
re-measures only on a window resize. `fit(draw, invalidation)` returns a box
laid over the cell's output element (absolutely positioned, so it never
pushes the card), watches that box with a ResizeObserver, and calls
`draw(w, h)` with its size; if the result comes out taller (a legend, a line
of text), it draws once more with the excess taken off. The box clips rather
than scrolls, because a scrollbar that came and went would change the width
and set off another draw. A card in a hidden tab has no size and is not drawn
until it is shown, so Plot's negative-size errors are gone. The page's CSS
(YAML header) makes the cell's output element the positioning box, removes
the hidden code block OJS keeps in each card, and below 576px, where Quarto
sizes stacked cards to their content, gives the cells a minimum height.

Toggling the sidebar logs `$ is not defined` from Quarto's own
`quarto-dashboard/components.js`, which calls jQuery, and a dashboard without
Shiny does not load it. The toggle works; the error is Quarto's (1.8.26),
locally and on Pages alike.

**Maps.** The frame of a survey and quarter is every rectangle it fished in any
year, one rectangle around, and at least 4° by 2°, so it is the same in every
year and decade and a survey of one rectangle still shows its coast. A degree
of longitude is drawn cos(latitude) of a degree of latitude, as obus's
`autoplot()` does with `coord_quickmap()`; the frame is widened in one
direction to fill the panel at that aspect. Within a card one colour scale
serves every panel: a share runs 0 to 1, numbers per hour run on a
square-root scale up to the 95th percentile of the rectangles drawn. A pale
rectangle was fished and caught none, no rectangle means not fished, and grey
means the catch per hour is unknown. The decade panels are laid out in the
number of columns that draws them largest.

Land is drawn over the rectangles. A rectangle fished where none was caught is
a cool grey, distinct from the land's warm grey; one whose catch per hour is
unknown is white with an outline, and carries a × where the species was caught
there but not counted. Numbers per hour is the measure shown first
(the user's call, 2026-12-17). Rectangles can be bubbles instead of tiles:
area proportional to the value with zero at zero, as ggplot2's
`scale_size_area()`, one scale for every panel of a card. The largest bubble
stands for the 95th percentile by default, so that one rectangle does not
shrink the rest, and a bubble above it is drawn full size with a dark ring; it
can stand for the largest value instead. The largest bubble fits its rectangle,
or spills over half transparent. The one-year map can show the tows: their
shoot positions, or each tow's numbers per hour as a bubble on the scale of
that year's tows, with + for a tow that caught none and o for one whose rate is
unknown; a tow with no shoot position is counted in the subtitle, not drawn.
Each tow also gets a line from where it was shot to where it was hauled, where
HH records both; about a fifth of hauls have no haul position, and the
subtitle counts them.

**Lengths.** The year-by-year card draws each year's length distribution as
bars hanging from the year's line, in the manner of `DATRAS::plotVBG()`: a bar
is the numbers per hour in one length class, its length on a square-root scale
with a key, the median year's peak 0.9 of a year long. A year with more fish
spills into the following ones. Years are filled in year order, each over the
spill of the one before, and every year's outline is then drawn in white over
all of them, so a spill shows as a white line across the years it reaches.
How it is drawn follows from how often the species is caught: in a typical
year (the median, over the years it was caught, of the hauls that caught it)
25 hauls or more gives bars of 1 cm classes, 5 to 24 bars of 5 cm classes (the
page adds the 1 cm classes up), fewer marks, one per year and class, area by
numbers per hour. The reader can pick any of these or the heatmap (years
across, length up, colour on a log scale). "Longest lengths" can trim the
axis at the length below which every year keeps all but 1% or 5% of its
numbers; nothing is dropped. The year picked is drawn on the same length axis.
obus's `dr_summarise_length()` merges classes finer than 1 cm into whole
centimetres. Kept as recorded, 5 cm classes draw a comb beside the 1 cm years
(NS-IBTS Q1 cod from the Netherlands, 1966–2001), so the build asks obus to
spread them evenly over their 1 cm classes (`coarse = "spread"`), and both
pages say in which years that was assumed (obus's `share_spread`).

**Export.** Copy, PNG and SVG build one SVG from the card. Copy writes a PNG to
the clipboard; where the browser refuses (the Claude app's browser pane does),
it saves the PNG instead. PNG and SVG were checked there; Copy not yet in an
ordinary browser. On the Shiny page the same buttons are download links: the
server draws the plot again with `ggsave()` at the size it is shown, with the
card's title and the same caption (PNG at twice the resolution, SVG through
svglite), and Copy puts that PNG on the clipboard.

**The link.** A page's address holds what it shows, so that a view can be
sent: always the survey, quarter and species
(`?survey=SP-PORC&quarter=3&species=Capros+aper`); the years, the one-year
views' year and each toolbar choice only where they are not the default
(`from`, `to`, `year`, `form`, `trim`, `show`, `rect`, `spill`, `scale`,
`tows`, the choices of several words by a short name); and the page in the
hash that Quarto keeps (`#lengths`). The address is read once, when the page
opens. A value a control does not offer is ignored, and the years apply to
the first survey shown only. Both pages read and write the same names, so a
link from either opens the same view on the other. On the Shiny page the
survey and quarter are set first and the controls that depend on them take
the link's values when those arrive. A link does not pin the data: it opens on
whatever release the page serves.

Checked on 2026-12-16 against R for three survey, quarter and species
combinations: the rectangles restored in the browser, and the catch per hour
by year, agree with `cells_for()` and the stored tables, to the four digits
written.

## Publishing on GitHub Pages

The repository is public at https://github.com/einarhjorleifsson/obusdash
(created 2026-12-16; the user chose the name obusdash then). The page's data
are not in git. `release_static.R` packs `static/data/` into
`release/static-data.tar.gz` and its notes into `release/NOTES` (both
gitignored), and writes the release's name to `DATA_RELEASE`.
`upload_release.R`, run by hand, attaches the archive to that release of this
repository and checks the upload against the sha256 digest GitHub reports.
`.github/workflows/pages.yml` downloads the release that `DATA_RELEASE`
names, renders `static/index.qmd` with Quarto pinned to the version it was
checked on, and deploys `static/`. It needs no R.

- **Uploads go through R's stored GitHub credential** (`gh::gh()`, and httr2
  to the release's `upload_url`), as the mimisbrunnur releases do. The gh
  command line is not signed in on this machine and is not used here; the
  workflow uses GitHub's own on the runner. `openssl::sha256(file(path))`
  does not give the file's sha256; hash its bytes (`readBin()`).

- **While the dashboard is developed, there is one release, `data-dev`,** and
  each build overwrites its archive (the user's choice, 2026-12-16). An upload
  does not start the workflow, so it is started by hand after one. The page
  stays honest about what it shows: the sidebar reads the build date, the obus
  version and the tables release from the data.
- **Later, a release named for its version is made once and never
  overwritten**, as obus's tables releases are; `DATA_RELEASE` then pins it,
  and a refresh is a new release and a commit.
- The steps were rehearsed locally on 2026-12-16: the archive unpacks to files
  identical to `static/data/`, and the page renders from it and draws.
  `data-dev` was first uploaded on 2026-12-16 and its digest matched. The
  first workflow run, started by the first push, failed at the download
  because the release did not exist yet. Pages was then set to deploy from
  GitHub Actions, and the page has been live at
  https://einarhjorleifsson.github.io/obusdash/ since 2026-12-16.
- Every push to `main` deploys the page again, from whatever release
  `DATA_RELEASE` names.

## Next

- Not yet ported to the static page: clicking a row of the species table to
  pick that species.
- Not decided: other forms for Trends (box plots over all hauls, or over the
  hauls that caught it on a log scale), which would read the tow files; and
  marking a latest year that is still being submitted (BITS Q4 2026 has a
  tenth of a year's hauls, from two countries).

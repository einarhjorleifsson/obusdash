# obusdash

An interactive dashboard of the ICES DATRAS trawl surveys, built on
[obus](https://github.com/einarhjorleifsson/obus). Pick a survey, a quarter and a
species, and see catch per hour and probability of capture by year, length
distributions, maps by ICES rectangle and by tow, and the survey's hauls. Each
plot can be copied or saved as a picture that cites its data. The page's
address holds what it shows, so a view can be sent as a link. The static
page leads; the Shiny version draws the same plots in R.

```bash
Rscript build.R            # pre-compute the tables into data/ (about 15 minutes)
Rscript tests/check_build.R
quarto serve dashboard.qmd # the version with a Shiny server
```

The static version needs no R to view. Build it from the same tables, then
serve the `static/` folder over http (a page opened from disk cannot fetch its
data):

```bash
Rscript export_static.R    # data/ to static/data/, as JSON
cd static && quarto render index.qmd && python3 -m http.server 8790
```

On GitHub, the static page is published by `.github/workflows/pages.yml`
from a data release, not from files in git. While the dashboard is being
developed, the release is `data-dev`, and each build overwrites it:

```bash
Rscript release_static.R                    # pack static/data/ into release/
LC_ALL=en_US.UTF-8 Rscript upload_release.R # attach it to the data-dev release
```

The upload goes through R's stored GitHub credential (`gh::gh()`), not the gh
command line. It does not start the workflow; `upload_release.R` prints the
line that does. In the repository's settings, Pages takes its source from
GitHub Actions.

Building needs R with obus, arrow, jsonlite, shiny, DT, maps and svglite, and Quarto 1.4
or later; the static page was checked on Quarto 1.8, which the workflow uses.
Viewing it needs a browser with a network connection, for Observable Plot and
d3.

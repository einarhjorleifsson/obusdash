# obusdash

An interactive dashboard of the ICES DATRAS trawl surveys, built on
[obus](https://github.com/einarhjorleifsson/obus). Pick a survey, a quarter and a
species, and see catch per hour and probability of capture by year, length
distributions, maps by ICES rectangle, and the survey's hauls.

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

Building needs R with obus, arrow, jsonlite, shiny, DT and maps, and Quarto 1.4
or later. Viewing the static page needs a browser with a network connection,
for Observable Plot and d3.

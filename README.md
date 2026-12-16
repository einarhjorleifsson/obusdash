# obusdash

An interactive dashboard of the ICES DATRAS trawl surveys, built on
[obus](https://github.com/einarhjorleifsson/obus). Pick a survey, a quarter and a
species, and see catch per hour and probability of capture by year, length
distributions, maps by ICES rectangle, and the survey's hauls.

```bash
Rscript build.R            # pre-compute the tables into data/ (about 15 minutes)
Rscript tests/check_build.R
quarto serve dashboard.qmd
```

Needs R with obus, arrow, shiny, DT and maps, and Quarto 1.4 or later.

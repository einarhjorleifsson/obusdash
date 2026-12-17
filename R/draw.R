# draw.R — the Shiny dashboard's plots, drawn as the static page draws them.
#
# The same pages as static/index.qmd, with ggplot2: the twin of the page's
# helpers (seriesPlot, tilePlot, the length forms, mapExtent, mapColor,
# mapPanel). They draw; they compute no statistic. Every number comes from the
# stored tables, which come from obus's verbs (build.R). renderPlot() draws at
# 72 dpi, so a pixel is a point here.

INK <- "#2f4b7c"   # the one colour of a single series

theme_dash <- function() {
  # axis text about 12px, as on the static page
  ggplot2::theme_bw(base_size = 15) +
    ggplot2::theme(panel.grid.minor = ggplot2::element_blank(),
                   plot.subtitle = ggplot2::element_text(colour = "grey30", size = 13),
                   # subtitle and key from the plot's left edge, not the
                   # panel's: a map's panel is narrower than its card, and
                   # text set from it runs off the card's right side
                   plot.title.position = "plot", legend.location = "plot",
                   legend.position = "top", legend.justification = "left",
                   legend.title.position = "top",
                   legend.title = ggplot2::element_text(size = 12),
                   legend.key.height = ggplot2::unit(0.35, "cm"),
                   plot.margin = ggplot2::margin(6, 16, 6, 6))
}

fmt <- function(v) {
  ifelse(is.na(v), "unknown",
         ifelse(v >= 100, format(round(v), big.mark = ",", trim = TRUE),
                format(signif(v, 3), drop0trailing = TRUE, trim = TRUE)))
}

# a subtitle wrapped to the width of the plot it sits on, in pixels
wrap <- function(text, px) {
  paste(strwrap(text, width = max(40, floor((px %||% 800) / 7))), collapse = "\n")
}

empty_plot <- function(text) {
  ggplot2::ggplot() +
    ggplot2::annotate("text", x = 0, y = 0, label = text, size = 5, colour = "grey30") +
    ggplot2::theme_void()
}

# a line or a point given in pixels, as ggplot2 sizes them (mm)
px_lw <- function(px) px / ggplot2::.pt
# shape 21's diameter is 0.75 of its size in points
px_size <- function(r) 2 * r / (0.75 * ggplot2::.pt)

year_breaks <- function(l) {
  b <- pretty(l)
  b[b == round(b)]
}

# --- trends ------------------------------------------------------------------
# Each year a point and its interval, standing on its own, so that nothing is
# drawn across a year the survey did not run (`gaps`, grey columns); a dashed
# rule where the species was first recorded, if that is after the survey's
# first year.
# `uncounted`: years it was caught only in hauls that gave no number, which
# have no value and get a pale column; `hollow`: the rows whose mean leaves
# out some hauls that caught it, drawn as an open point.
series_plot <- function(d, value, label, years, first, subtitle, gaps = integer(), px = 800,
                        uncounted = integer(), hollow = rep(FALSE, nrow(d))) {
  lw <- px_lw(max(2.5, min(5, 0.5 * (px %||% 800) / (diff(years) + 1))))
  p <- ggplot2::ggplot(d, ggplot2::aes(Year, .data[[value]]))
  if (length(gaps)) {
    p <- p + ggplot2::annotate("rect", xmin = gaps - 0.5, xmax = gaps + 0.5, ymin = -Inf, ymax = Inf,
                               fill = "grey93")
  }
  if (length(uncounted)) {
    p <- p + ggplot2::annotate("rect", xmin = uncounted - 0.5, xmax = uncounted + 0.5,
                               ymin = -Inf, ymax = Inf, fill = UNCOUNTED_FILL)
  }
  p <- p +
    ggplot2::geom_linerange(ggplot2::aes(ymin = lower, ymax = upper), colour = INK, alpha = 0.55,
                            linewidth = lw, na.rm = TRUE) +
    ggplot2::geom_point(data = d[!hollow, ], shape = 21, fill = INK, colour = "white", stroke = 0.4,
                        size = px_size(4.6), na.rm = TRUE) +
    ggplot2::geom_point(data = d[hollow, ], shape = 21, fill = "white", colour = INK, stroke = 1,
                        size = px_size(4.6), na.rm = TRUE) +
    ggplot2::scale_x_continuous(limits = years + c(-0.5, 0.5), expand = c(0, 0), breaks = year_breaks) +
    # where every value is zero the axis runs to 1, not around zero
    ggplot2::expand_limits(y = if (isTRUE(max(c(d$upper, d[[value]], 0), na.rm = TRUE) > 0)) 0 else c(0, 1)) +
    ggplot2::labs(x = NULL, y = label, subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(panel.grid.major.x = ggplot2::element_blank())
  if (!is.null(first)) {
    p <- p +
      ggplot2::geom_vline(xintercept = first, linetype = "dashed", colour = "grey40",
                          linewidth = 0.6) +
      ggplot2::annotate("text", x = first, y = Inf, label = paste(" first recorded", first),
                        hjust = 0, vjust = 1.4, colour = "grey30", size = 4.3)
  }
  p
}

# hauls per year in rows ordered by the first year they appear, earliest at
# the top
tile_plot <- function(d, by, subtitle = NULL) {
  first <- tapply(d$Year, d[[by]], min)
  d[[by]] <- factor(d[[by]], levels = rev(names(first)[order(first)]))
  ggplot2::ggplot(d, ggplot2::aes(Year, .data[[by]], fill = n_hauls)) +
    ggplot2::geom_tile(colour = "white", linewidth = 0.3, height = 0.85) +
    ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, name = "hauls") +
    ggplot2::labs(x = NULL, y = NULL, subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(panel.grid = ggplot2::element_blank(),
                   legend.key.width = ggplot2::unit(2, "cm"))
}

recorded_plot <- function(d, subtitle) {
  ggplot2::ggplot(d, ggplot2::aes(Year, n_species)) +
    ggplot2::geom_col(fill = "grey45", width = 0.9) +
    ggplot2::labs(x = NULL, y = "species recorded", subtitle = subtitle) +
    theme_dash()
}

# --- lengths, year by year ---------------------------------------------------
# Which drawing suits a species depends on how many fish there are: bars of
# 1 cm classes need many, below that 5 cm classes, and with only a few hauls a
# year the bars are single fish, so each class caught is a mark. "Typical" is
# the median, over the years it was caught, of the hauls that caught it.
LENGTH_FORMS <- c("Auto", "Bars, 1 cm classes", "Bars, 5 cm classes", "Marks", "Heatmap")

typical_hauls <- function(occ) {
  x <- occ$n_present[occ$n_present > 0]
  if (length(x)) stats::median(x) else 0
}

auto_form <- function(m) {
  if (m >= 25) "Bars, 1 cm classes" else if (m >= 5) "Bars, 5 cm classes" else "Marks"
}

# length classes pooled to `bin` cm; numbers per hour add across classes,
# since each is a mean over the same hauls
pool_lengths <- function(d, bin) {
  d <- as.data.frame(d)[, c("Year", "length_cm", "n_hour")]
  if (bin == 1 || !nrow(d)) return(d)
  d$length_cm <- floor(d$length_cm / bin) * bin
  stats::aggregate(n_hour ~ Year + length_cm, data = d, FUN = sum)
}

# the top of the length axis when the longest `pct` per cent are trimmed: in
# each year, the length below which all but pct% of its numbers lie; the
# highest of these, so that no year loses more than pct%
length_cut <- function(d, pct, bin) {
  if (!pct) return(NULL)
  max(vapply(split(d, d$Year), function(v) {
    v <- v[order(v$length_cm), ]
    c <- cumsum(v$n_hour)
    v$length_cm[which(c >= (1 - pct / 100) * c[length(c)] * (1 - 1e-12))[1]] + bin
  }, numeric(1)))
}

# Where obus spread classes wider than 1 cm evenly over their 1 cm classes
# (share_spread > 0), the plot says so: those years' 1 cm detail is assumed.
# The twin of the static page's spreadNote.
spread_note <- function(raw) {
  if (!"share_spread" %in% names(raw)) return("")
  ys <- sort(unique(raw$Year[raw$n_hour > 0 & raw$share_spread > 0]))
  if (!length(ys)) return("")
  paste0(" ", if (length(ys) == 1) paste0("In ", ys, ",") else
           sprintf("In %d years, %d–%d,", length(ys), ys[1], ys[length(ys)]),
         " some lengths were recorded in classes wider than 1 cm; they are spread evenly",
         " over their 1 cm classes.")
}

# what the Lengths page draws: the form, the classes, the length axis
length_view <- function(raw, occ, form, trim) {
  raw <- raw[raw$n_hour > 0, ]
  typical <- typical_hauls(occ)
  form <- if (form == "Auto") auto_form(typical) else form
  bin <- if (form == "Bars, 5 cm classes") 5 else 1
  data <- pool_lengths(raw, bin)
  v <- list(form = form, bin = bin, data = data, occ = occ, typical = typical)
  if (!nrow(data)) return(v)
  v$lo <- min(data$length_cm)
  v$hi <- max(data$length_cm) + bin
  cut <- length_cut(data, trim, bin)
  v$top <- if (!is.null(cut) && cut < v$hi) cut else v$hi
  v
}

# below each year, the hauls that caught it: grey 0, fished and none caught;
# left out when the years are too narrow for the numbers
hauls_fit <- function(occ, ppy) {
  ppy >= 6.5 * nchar(as.character(max(c(occ$n_present, 0)))) + 3
}

hauls_row <- function(occ, y) {
  ggplot2::annotate("text", x = occ$Year + 0.5, y = y, label = occ$n_present, vjust = -0.4,
                    size = 9 / ggplot2::.pt,
                    colour = ifelse(occ$n_present > 0, "#333333", "#bbbbbb"))
}

# years it was caught but never counted: a pale column on Trends
UNCOUNTED_FILL <- "#efe2c2"
SHADE <- c(`FALSE` = "#6f8fbe", `TRUE` = "#1f3a66")   # other years, the year picked

# Each year's distribution on its side, hanging from the year's line, its
# width on a square-root scale on which the median year's largest class is 0.9
# year wide: a year with more fish spills into the next ones. Each year is
# filled over the spill of the year before (polygons draw in year order), and
# every year's outline is drawn in white over all the fills: on the white
# ground it vanishes, and across later years it marks how far a spill reaches.
# Returns the plot, and whether it has the row of hauls.
bars_plot <- function(v, picked, years, subtitle, px_w = 800, px_h = 400) {
  d <- v$data; bin <- v$bin
  med <- stats::median(tapply(d$n_hour, d$Year, max))
  k <- 0.9 / sqrt(med)
  wd <- function(n) sqrt(n) * k
  pts <- do.call(rbind, lapply(split(d, d$Year), function(g) {
    Y <- g$Year[1]
    L <- seq(min(g$length_cm), max(g$length_cm), by = bin)
    n <- g$n_hour[match(L, g$length_cm)]
    n[is.na(n)] <- 0
    data.frame(Year = Y, x = c(Y, rep(Y + wd(n), each = 2), Y),
               y = c(L[1], as.vector(rbind(L, L + bin)), L[length(L)] + bin))
  }))
  x_max <- max(years[2] + 1, max(pts$x))
  ppy <- ((px_w %||% 800) - 66) / (x_max - years[1])
  pad <- if (hauls_fit(v$occ, ppy)) 16 else 0
  y_lo <- v$lo - (v$top - v$lo) * pad / max((px_h %||% 400) - 140 - pad, 40)
  key <- signif(med, 1)
  y_key <- v$top - (v$top - v$lo) * 0.04
  p <- ggplot2::ggplot() +
    ggplot2::geom_vline(xintercept = seq(years[1], years[2]), colour = "grey90", linewidth = 0.3) +
    ggplot2::geom_polygon(data = pts, ggplot2::aes(x, y, group = Year, fill = Year == picked),
                          colour = "white", linewidth = 0.2) +
    ggplot2::geom_path(data = pts, ggplot2::aes(x, y, group = Year),
                       colour = "white", linewidth = px_lw(0.8)) +
    ggplot2::scale_fill_manual(values = SHADE, guide = "none") +
    ggplot2::annotate("segment", x = years[1] + 0.4, xend = years[1] + 0.4 + wd(key),
                      y = y_key, yend = y_key, linewidth = px_lw(3), colour = "#222222") +
    ggplot2::annotate("text", x = years[1] + 0.4 + wd(key), y = y_key, hjust = -0.1, size = 4.3,
                      label = paste(fmt(key), "per hour"), colour = "#222222") +
    ggplot2::scale_x_continuous(breaks = year_breaks) +
    ggplot2::coord_cartesian(xlim = c(years[1], x_max), ylim = c(y_lo, v$top), expand = FALSE) +
    ggplot2::labs(x = NULL, y = "length (cm)", subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(panel.grid = ggplot2::element_blank())
  if (pad) p <- p + hauls_row(v$occ, y_lo)
  list(plot = p, hauls = pad > 0)
}

# One mark per year and length class caught, its area by numbers per hour.
marks_plot <- function(v, picked, years, subtitle, px_w = 800, px_h = 400) {
  d <- v$data; bin <- v$bin
  x_max <- years[2] + 1
  ppy <- ((px_w %||% 800) - 66) / (x_max - years[1])
  pad <- if (hauls_fit(v$occ, ppy)) 16 else 0
  y_lo <- v$lo - (v$top - v$lo) * pad / max((px_h %||% 400) - 140 - pad, 40) - bin
  r_max <- max(3, min(9, 0.55 * ppy))
  key <- signif(stats::median(d$n_hour), 1)
  y_key <- v$top - (v$top - v$lo) * 0.04
  p <- ggplot2::ggplot(d) +
    ggplot2::geom_vline(xintercept = seq(years[1], years[2]), colour = "grey92", linewidth = 0.3) +
    ggplot2::geom_point(ggplot2::aes(Year + 0.5, length_cm + bin / 2, size = n_hour, fill = Year == picked),
                        shape = 21, colour = "white", stroke = 0.3) +
    ggplot2::annotate("point", x = years[1] + 0.9, y = y_key, shape = 21, fill = SHADE[["FALSE"]],
                      colour = "white", size = px_size(r_max) * sqrt(key / max(d$n_hour))) +
    ggplot2::annotate("text", x = years[1] + 0.9, y = y_key, hjust = 0, size = 4.3, colour = "#222222",
                      label = paste0("      ", fmt(key), " per hour")) +
    ggplot2::scale_size_area(max_size = px_size(r_max), limits = c(0, max(d$n_hour)), guide = "none") +
    ggplot2::scale_fill_manual(values = SHADE, guide = "none") +
    ggplot2::scale_x_continuous(breaks = year_breaks) +
    ggplot2::coord_cartesian(xlim = c(years[1], x_max), ylim = c(y_lo, v$top + bin), expand = FALSE) +
    ggplot2::labs(x = NULL, y = "length (cm)", subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(panel.grid = ggplot2::element_blank())
  if (pad) p <- p + hauls_row(v$occ, y_lo)
  list(plot = p, hauls = pad > 0)
}

# Years across and length up, so that a year class is a band rising to the
# right; colour on a log scale; the year picked outlined.
length_heat <- function(v, year, years, subtitle) {
  d <- v$data
  ggplot2::ggplot(d) +
    ggplot2::geom_rect(ggplot2::aes(xmin = Year - 0.5, xmax = Year + 0.5,
                                    ymin = length_cm, ymax = length_cm + 1, fill = n_hour)) +
    ggplot2::annotate("rect", xmin = year - 0.5, xmax = year + 0.5, ymin = -Inf, ymax = Inf,
                      fill = NA, colour = "black", linewidth = 0.6) +
    ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, transform = "log10",
                                  name = "numbers per hour, log scale",
                                  labels = function(x) format(x, scientific = FALSE,
                                                              drop0trailing = TRUE, trim = TRUE)) +
    ggplot2::scale_x_continuous(breaks = year_breaks) +
    ggplot2::coord_cartesian(xlim = years + c(-0.5, 0.5), ylim = c(v$lo, v$top), expand = FALSE) +
    ggplot2::labs(x = NULL, y = "length (cm)", subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(legend.key.width = ggplot2::unit(1.6, "cm"), panel.grid = ggplot2::element_blank())
}

# One year alone, each bar a 1 cm class from its lower end, on the length axis
# of every year in the range: one year's own range can be a single fish.
length_hist <- function(d, lengths_axis, subtitle) {
  ggplot2::ggplot(d) +
    ggplot2::geom_rect(ggplot2::aes(xmin = length_cm, xmax = length_cm + 1, ymin = 0, ymax = n_hour),
                       fill = INK, colour = "white", linewidth = 0.1) +
    ggplot2::coord_cartesian(xlim = lengths_axis) +
    ggplot2::labs(x = "length (cm)", y = "numbers per hour", subtitle = subtitle) +
    theme_dash()
}

# --- maps --------------------------------------------------------------------
# The coastline around the DATRAS surveys, whole polygons (cutting them would
# draw false coasts), taken once.
WORLD <- local({
  w <- ggplot2::map_data("world")
  near <- tapply(w$long > -45 & w$long < 50 & w$lat > 20 & w$lat < 85, w$group, any)
  w[w$group %in% names(near)[near], ]
})

# The greys of a map: land, drawn over the rectangles; a rectangle fished
# where none was caught; a rectangle under a bubble.
LAND <- c(fill = "#e9e5dc", colour = "#a39e94")
ZERO_GREY <- "#c3c9d1"
UNDER_BUBBLE <- "#f2f2f2"

# The frame of a survey and quarter, the same in every year and decade: every
# rectangle it fished in any year, one rectangle around, and at least 4° by 2°,
# so that a survey of a single rectangle still shows its coast.
map_extent <- function(fished, dx = 1, dy = 0.5) {
  x <- range(fished$cell_lon) + c(-1.5, 1.5) * dx
  y <- range(fished$cell_lat) + c(-1.5, 1.5) * dy
  at_least <- function(r, m) if (diff(r) >= m) r else mean(r) + c(-m, m) / 2
  e <- list(x = at_least(x, 4), y = at_least(y, 2))
  e$k <- cos(mean(e$y) * pi / 180)
  e
}

# width over height of the frame, a degree of longitude being cos(latitude)
# of a degree of latitude (coord_quickmap())
map_aspect <- function(e) diff(e$x) * e$k / diff(e$y)

# n maps of aspect a in a w×h area: the number of columns that draws them
# largest, and the size of each
map_grid <- function(n, a, w, h) {
  best <- list(s = 0, cols = 1)
  for (c in seq_len(n)) {
    r <- ceiling(n / c)
    s <- min((w - 6 * (c - 1)) / c / a, (h - 26 * r) / r)
    if (s > best$s) best <- list(s = s, cols = c)
  }
  best$pw <- best$s * a
  best$ph <- best$s
  best
}

# the size of a rectangle in pixels on a panel of pw×ph showing the frame e
cell_px <- function(e, pw, ph, dx = 1, dy = 0.5) {
  a <- map_aspect(e)
  if (pw / ph > a) { h <- ph; w <- ph * a } else { w <- pw; h <- pw / a }
  min(dx * w / diff(e$x), dy * h / diff(e$y))
}

# One colour scale for every panel of a plot: a share runs 0 to 1; numbers per
# hour on a square-root scale up to the 95th percentile of the rectangles
# drawn, and everything above it in the darkest colour.
map_fill <- function(measure, d) {
  if (measure == "p") {
    return(ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, limits = c(0, 1),
                                         name = "share of hauls that caught it"))
  }
  top <- stats::quantile(d$cpue[!is.na(d$cpue) & d$cpue > 0], 0.95, names = FALSE)
  if (!is.finite(top) || top <= 0) top <- 1
  ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, transform = "sqrt",
                                limits = c(0, top), oob = scales::squish,
                                breaks = function(l) {
                                  b <- pretty(c(0, l[2]), 4)
                                  b[b <= l[2]]
                                },
                                labels = function(b) ifelse(b >= 1e4, paste0(b / 1e3, "k"),
                                                            format(b, big.mark = ",", trim = TRUE)),
                                name = sprintf("numbers per hour (darkest: %s or more)", fmt(top)))
}

# The value the largest bubble stands for: the largest value, as
# scale_size_area() has it, or the 95th percentile, as obus's maps cap their
# height scale, so that one extreme rectangle does not shrink the rest; above
# it a bubble is drawn at full size, with a dark ring.
bubble_top <- function(values, how) {
  pos <- values[!is.na(values) & values > 0]
  if (!length(pos)) return(1)
  top <- if (how == "largest") max(pos) else stats::quantile(pos, 0.95, names = FALSE)
  if (top > 0) top else 1
}

# Bubble area proportional to the value and zero at zero (scale_size_area());
# the key: a quarter, half and all of the largest value.
bubble_scale <- function(top, r_max, name, measure, capped) {
  b <- c(top / 4, top / 2, top)
  lab <- if (measure == "p") paste0(round(100 * b), "%") else paste(fmt(b), "per hour")
  if (isTRUE(capped)) lab[3] <- paste("≥", lab[3])
  ggplot2::scale_size_area(max_size = px_size(r_max), limits = c(0, top), oob = scales::squish,
                           breaks = b, labels = lab, name = name)
}

# One map. Rectangles as tiles coloured by the value, or as bubbles sized by
# it (opt$style); a rectangle fished where none was caught is grey, one whose
# catch per hour is unknown is white. Land is drawn over the rectangles. On
# the one-year map, the tows (opt$tow_mode): their positions, or each tow's
# catch as a bubble. Facets (by decade) without axes.
map_plot <- function(d, measure, e, fill, facet = NULL, subtitle = NULL, opt = list(),
                     dx = 1, dy = 0.5) {
  v <- d[[measure]]
  rect <- ggplot2::aes(xmin = cell_lon - dx / 2, xmax = cell_lon + dx / 2,
                       ymin = cell_lat - dy / 2, ymax = cell_lat + dy / 2)
  unknown <- d[is.na(v), ]
  # caught but not counted: a cross on the rectangle
  uncounted <- unknown[unknown$n_present > 0, ]
  zero <- d[!is.na(v) & v == 0, ]
  pos <- d[!is.na(v) & v > 0, ]
  tows <- opt$tows
  tow_bubbles <- identical(opt$tow_mode, "Catch per tow") && !is.null(tows)
  cell_bubbles <- identical(opt$style, "Bubbles") && !tow_bubbles
  label <- if (measure == "p") "share of hauls that caught it" else "numbers per hour"

  p <- ggplot2::ggplot() +
    ggplot2::geom_rect(data = unknown, rect, fill = "white", colour = "grey60", linewidth = 0.2) +
    ggplot2::geom_rect(data = zero, rect, fill = ZERO_GREY, colour = "white", linewidth = 0.15)
  if (cell_bubbles || tow_bubbles) {
    p <- p + ggplot2::geom_rect(data = pos, rect, fill = UNDER_BUBBLE, colour = "white", linewidth = 0.15)
  } else if (nrow(pos)) {
    # no colour key where nothing has a value to colour
    p <- p +
      ggplot2::geom_rect(data = pos, ggplot2::aes(xmin = cell_lon - dx / 2, xmax = cell_lon + dx / 2,
                                                  ymin = cell_lat - dy / 2, ymax = cell_lat + dy / 2,
                                                  fill = .data[[measure]]),
                         colour = "white", linewidth = 0.15) +
      fill
  }
  p <- p + ggplot2::geom_polygon(data = WORLD, ggplot2::aes(long, lat, group = group),
                                 fill = LAND[["fill"]], colour = LAND[["colour"]], linewidth = 0.2)
  if (nrow(uncounted) && !tow_bubbles) {
    p <- p + ggplot2::geom_point(data = uncounted, ggplot2::aes(cell_lon, cell_lat), shape = 4,
                                 size = px_size(3.2), stroke = 0.9, colour = INK)
  }
  # each tow as a line from where it was shot to where it was hauled
  if (!is.null(tows) && !is.null(tows$hlon)) {
    p <- p + ggplot2::geom_segment(data = tows[!is.na(tows$hlon) & !is.na(tows$hlat), ],
                                   ggplot2::aes(lon, lat, xend = hlon, yend = hlat),
                                   colour = "#555555", alpha = 0.7, linewidth = px_lw(1))
  }
  if (cell_bubbles) {
    pos <- pos[order(-pos[[measure]]), ]
    p <- p +
      ggplot2::geom_point(data = pos, ggplot2::aes(cell_lon, cell_lat, size = .data[[measure]]),
                          shape = 21, fill = INK, colour = "white", stroke = 0.3,
                          alpha = if (isTRUE(opt$spill)) 0.55 else 0.85) +
      ggplot2::geom_point(data = pos[pos[[measure]] > opt$top, ],
                          ggplot2::aes(cell_lon, cell_lat, size = .data[[measure]]),
                          shape = 21, fill = NA, colour = "#111111", stroke = 0.6, show.legend = FALSE) +
      bubble_scale(opt$top, opt$r_max, label, measure, opt$capped)
  }
  if (identical(opt$tow_mode, "Positions") && !is.null(tows)) {
    p <- p + ggplot2::geom_point(data = tows, ggplot2::aes(lon, lat), size = 0.6, colour = "#222222")
  }
  if (tow_bubbles) {
    p <- p +
      ggplot2::geom_point(data = tows[!is.na(tows$v) & tows$v == 0, ], ggplot2::aes(lon, lat),
                          shape = 3, size = 1.2, colour = "#7d838b") +
      ggplot2::geom_point(data = tows[is.na(tows$v), ], ggplot2::aes(lon, lat),
                          shape = 1, size = 1.2, colour = "#7d838b")
    caught <- tows[!is.na(tows$v) & tows$v > 0, ]
    caught <- caught[order(-caught$v), ]
    if (measure == "p") {
      p <- p + ggplot2::geom_point(data = caught, ggplot2::aes(lon, lat), shape = 21, fill = INK,
                                   colour = "white", stroke = 0.3, alpha = 0.6, size = px_size(3))
    } else {
      p <- p +
        ggplot2::geom_point(data = caught, ggplot2::aes(lon, lat, size = v), shape = 21, fill = INK,
                            colour = "white", stroke = 0.3, alpha = 0.6) +
        ggplot2::geom_point(data = caught[caught$v > opt$tow_top, ], ggplot2::aes(lon, lat, size = v),
                            shape = 21, fill = NA, colour = "#111111", stroke = 0.6, show.legend = FALSE) +
        bubble_scale(opt$tow_top, opt$tow_max, "numbers per hour in a tow", measure, opt$capped)
    }
  }
  p <- p +
    ggplot2::scale_x_continuous(labels = function(x) paste0(abs(x), "°", ifelse(x < 0, "W", "E"))) +
    ggplot2::scale_y_continuous(labels = function(y) paste0(y, "°N")) +
    ggplot2::coord_quickmap(xlim = e$x, ylim = e$y, expand = FALSE) +
    ggplot2::labs(x = NULL, y = NULL, subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(legend.key.width = ggplot2::unit(2, "cm"),
                   panel.grid = ggplot2::element_blank())
  if (cell_bubbles || tow_bubbles) {
    p <- p + ggplot2::theme(legend.key.width = ggplot2::unit(0.6, "cm"))
  }
  if (!is.null(facet)) {
    p <- p +
      ggplot2::facet_wrap(ggplot2::vars(.data[[facet]]), ncol = opt$ncol) +
      ggplot2::theme(axis.text = ggplot2::element_blank(), axis.ticks = ggplot2::element_blank(),
                     strip.background = ggplot2::element_blank(),
                     strip.text = ggplot2::element_text(hjust = 0, face = "bold"))
  }
  p
}

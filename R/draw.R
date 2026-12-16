# draw.R — the Shiny dashboard's plots, drawn as the static page draws them.
#
# The same pages as static/index.qmd, with ggplot2: the twin of the page's
# helpers (seriesPlot, tilePlot, mapExtent, mapColor, mapPanel and the length
# panels). They draw; they compute no statistic. Every number comes from the
# stored tables, which come from obus's verbs (build.R).

INK <- "#2f4b7c"   # the one colour of a single series

theme_dash <- function() {
  # axis text about 12px, as on the static page (renderPlot draws at 72 dpi)
  ggplot2::theme_bw(base_size = 15) +
    ggplot2::theme(panel.grid.minor = ggplot2::element_blank(),
                   plot.subtitle = ggplot2::element_text(colour = "grey30", size = 13),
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

# A yearly series with its interval, from zero; a dashed rule where the
# species was first recorded, if that is after the survey's first year.
series_plot <- function(d, value, label, years, first, subtitle) {
  p <- ggplot2::ggplot(d, ggplot2::aes(Year, .data[[value]])) +
    ggplot2::geom_ribbon(ggplot2::aes(ymin = lower, ymax = upper),
                         fill = INK, alpha = 0.15, na.rm = TRUE) +
    ggplot2::geom_line(colour = INK, linewidth = 0.7, na.rm = TRUE) +
    ggplot2::geom_point(colour = INK, size = 1.6, na.rm = TRUE) +
    ggplot2::scale_x_continuous(limits = years + c(-0.5, 0.5), expand = c(0, 0)) +
    ggplot2::expand_limits(y = 0) +
    ggplot2::labs(x = NULL, y = label, subtitle = subtitle) +
    theme_dash()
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

# --- lengths -----------------------------------------------------------------
# Years across and length up, so that a year class is a band rising to the
# right; colour on a log scale; the year picked outlined.
length_heat <- function(d, year, years, subtitle) {
  d <- d[d$n_hour > 0, ]
  ggplot2::ggplot(d) +
    ggplot2::geom_rect(ggplot2::aes(xmin = Year - 0.5, xmax = Year + 0.5,
                                    ymin = length_cm, ymax = length_cm + 1, fill = n_hour)) +
    ggplot2::annotate("rect", xmin = year - 0.5, xmax = year + 0.5, ymin = -Inf, ymax = Inf,
                      fill = NA, colour = "black", linewidth = 0.6) +
    ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, transform = "log10",
                                  name = "numbers per hour, log scale",
                                  labels = function(x) format(x, scientific = FALSE,
                                                              drop0trailing = TRUE, trim = TRUE)) +
    ggplot2::scale_x_continuous(limits = years + c(-0.5, 0.5), expand = c(0, 0)) +
    ggplot2::scale_y_continuous(expand = c(0, 0)) +
    ggplot2::labs(x = NULL, y = "length (cm)", subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(legend.key.width = ggplot2::unit(1.6, "cm"), panel.grid = ggplot2::element_blank())
}

# one year alone, on its own scale, each bar a 1 cm class from its lower end
length_hist <- function(d, subtitle) {
  ggplot2::ggplot(d) +
    ggplot2::geom_rect(ggplot2::aes(xmin = length_cm, xmax = length_cm + 1, ymin = 0, ymax = n_hour),
                       fill = INK, colour = "white", linewidth = 0.1) +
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

# The frame of a survey and quarter, the same in every year and decade: every
# rectangle it fished in any year, one rectangle around, and at least 4° by 2°,
# so that a survey of a single rectangle still shows its coast.
map_extent <- function(fished, dx = 1, dy = 0.5) {
  x <- range(fished$cell_lon) + c(-1.5, 1.5) * dx
  y <- range(fished$cell_lat) + c(-1.5, 1.5) * dy
  at_least <- function(r, m) if (diff(r) >= m) r else mean(r) + c(-m, m) / 2
  list(x = at_least(x, 4), y = at_least(y, 2))
}

# One colour scale for every panel of a plot: a share runs 0 to 1; numbers per
# hour on a square-root scale up to the 95th percentile of the rectangles
# drawn, and everything above it in the darkest colour. Grey: unknown.
map_fill <- function(measure, d) {
  if (measure == "p") {
    return(ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, limits = c(0, 1),
                                         na.value = "grey74",
                                         name = "share of hauls that caught it"))
  }
  top <- stats::quantile(d$cpue[!is.na(d$cpue) & d$cpue > 0], 0.95, names = FALSE)
  if (!is.finite(top) || top <= 0) top <- 1
  ggplot2::scale_fill_viridis_c(option = "magma", direction = -1, transform = "sqrt",
                                limits = c(0, top), oob = scales::squish, na.value = "grey74",
                                breaks = function(l) {
                                  b <- pretty(c(0, l[2]), 4)
                                  b[b <= l[2]]
                                },
                                name = sprintf("numbers per hour (darkest: %s or more)", fmt(top)))
}

# Land under the rectangles, the frame e at the coord_quickmap() aspect;
# facets (by decade) without axes.
map_plot <- function(d, measure, e, fill, facet = NULL, subtitle = NULL, dx = 1, dy = 0.5) {
  p <- ggplot2::ggplot() +
    ggplot2::geom_polygon(data = WORLD, ggplot2::aes(long, lat, group = group),
                          fill = "grey90", colour = "grey60", linewidth = 0.2) +
    ggplot2::geom_rect(data = d, ggplot2::aes(xmin = cell_lon - dx / 2, xmax = cell_lon + dx / 2,
                                              ymin = cell_lat - dy / 2, ymax = cell_lat + dy / 2,
                                              fill = .data[[measure]]),
                       colour = "white", linewidth = 0.15) +
    fill +
    ggplot2::scale_x_continuous(labels = function(x) paste0(abs(x), "°", ifelse(x < 0, "W", "E"))) +
    ggplot2::scale_y_continuous(labels = function(y) paste0(y, "°N")) +
    ggplot2::coord_quickmap(xlim = e$x, ylim = e$y, expand = FALSE) +
    ggplot2::labs(x = NULL, y = NULL, subtitle = subtitle) +
    theme_dash() +
    ggplot2::theme(legend.key.width = ggplot2::unit(2, "cm"),
                   panel.grid = ggplot2::element_blank())
  if (!is.null(facet)) {
    p <- p +
      ggplot2::facet_wrap(ggplot2::vars(.data[[facet]])) +
      ggplot2::theme(axis.text = ggplot2::element_blank(), axis.ticks = ggplot2::element_blank(),
                     strip.background = ggplot2::element_blank(),
                     strip.text = ggplot2::element_text(hjust = 0, face = "bold"))
  }
  p
}

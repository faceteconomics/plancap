#' Plot zones' building envelopes
#'
#' Draws the envelopes from [zone_envelopes()], one panel per zone (and per
#' change, where changes were given):
#'
#' * `"section"`: a cross-section through the middle of the site, from the
#'   road to the rear (`section = "depth"`) or from side to side
#'   (`"width"`), each storey drawn at its floor level over the part of the
#'   section its envelope covers. In a change's panel the base envelope is
#'   drawn in grey, so what the change adds shows in colour.
#' * `"axo"`: each storey's envelope footprint stacked at its height.
#' * `"bars"`: a measure by zone, one bar for each change.
#'
#' Sections and stacks show the envelope: the space every setback, plane and
#' height limit leaves. Site-wide caps such as coverage or a floor area ratio
#' limit the floor area within it without changing its shape; the panel
#' labels give the floor area after them.
#'
#' @param x A result of [zone_envelopes()].
#' @param view `"section"`, `"axo"` or `"bars"`.
#' @param section For a section, `"depth"` or `"width"`.
#' @param at For a section, where it is cut: the distance (m) from the side
#'   boundary for a depth section, from the road frontage for a width
#'   section. Default the middle of the site.
#' @param measure For bars: `"floor_area"`, `"dwellings"`, `"height"`,
#'   `"far"` or `"coverage"`.
#' @param mode `"light"` or `"dark"`.
#' @return A ggplot object.
#' @export
#' @examples
#' rb <- rulebook_example("exampleton")
#' env <- zone_envelopes(rb, zones = c("LDR", "MDR", "HDR"),
#'                       changes = list("Height +3 m" = change_height(3)))
#' plot_envelopes(env)
#' plot_envelopes(env, "axo")
#' plot_envelopes(env, "bars")
plot_envelopes <- function(x, view = c("section", "axo", "bars"), section = c("depth", "width"),
                           at = NULL, measure = "floor_area", mode = "light") {
  if (!inherits(x, "plancap_envelopes")) cli::cli_abort("{.arg x} must be a result of {.fn zone_envelopes}.")
  view <- rlang::arg_match(view)
  section <- rlang::arg_match(section)
  switch(view,
         section = plot_envelope_section(x, section, at, mode),
         axo = plot_envelope_axo(x, mode),
         bars = plot_envelope_bars(x, measure, mode))
}

envelope_title <- function(x) {
  where <- if (x$site_kind == "test" && !is.null(x$test_site)) {
    ts <- x$test_site
    paste0(ts$width, " m by ", ts$depth, " m test site")
  } else {
    paste("site", paste(unique(x$site$parent_id %||% x$site$site_id), collapse = ", "))
  }
  paste0("Building envelopes by zone, ", where)
}

envelope_panel_labels <- function(x) {
  s <- x$summary
  lab <- ifelse(!s$applies, "not applicable",
                paste0(label_area(s$floor_area), ", ", s$storeys, " storeys",
                       ifelse(s$change != "Base" & s$applies & !is.na(s$floor_area_change),
                              sprintf("\n%+.0f m\u00b2", s$floor_area_change), "")))
  data.frame(zone = s$zone, change = s$change, label = lab, stringsAsFactors = FALSE)
}

envelope_facets <- function(x) {
  if (length(x$changes) > 1) ggplot2::facet_grid(change ~ zone)
  else ggplot2::facet_wrap(~zone)
}

# The section axis: a unit vector into the site from its (longest) road
# frontage, or across it, and the origin at the frontage (or the left side).
section_axis <- function(site, segs, section, at = NULL) {
  geom <- sf::st_union(sf::st_geometry(site))
  cc <- sf::st_coordinates(sf::st_centroid(geom))[1, 1:2]
  road <- segs[segs$boundary_class %in% "road", ]
  b <- if (nrow(road)) road$outward_bearing[which.max(road$length)] else 180
  inward <- -c(sin(b * pi / 180), cos(b * pi / 180))
  # Across runs left to right as seen from the road.
  across <- c(inward[2], -inward[1])
  u <- if (section == "depth") inward else across
  xy <- sf::st_coordinates(geom)[, 1:2, drop = FALSE]
  # The line runs through the centre, or `at` m across from the side (or in
  # from the frontage).
  v <- if (section == "depth") across else inward
  tv <- (xy[, 1] - cc[1]) * v[1] + (xy[, 2] - cc[2]) * v[2]
  if (!is.null(at)) {
    check_number(at, lower = 0)
    cc <- cc + v * (min(tv) + at)
  }
  t <- (xy[, 1] - cc[1]) * u[1] + (xy[, 2] - cc[2]) * u[2]
  list(centre = cc, u = u, from = min(t), to = max(t), crs = sf::st_crs(site))
}

# Where a polygon crosses the section line, as intervals along the axis.
section_intervals <- function(g, ax) {
  L <- 10 * (ax$to - ax$from + 10)
  line <- sf::st_sfc(sf::st_linestring(rbind(ax$centre - L * ax$u, ax$centre + L * ax$u)), crs = ax$crs)
  hit <- suppressWarnings(sf::st_intersection(sf::st_make_valid(g), line))
  if (!length(hit) || all(sf::st_is_empty(hit))) return(NULL)
  parts <- sf::st_cast(sf::st_cast(hit, "MULTILINESTRING"), "LINESTRING")
  out <- lapply(seq_along(parts), function(i) {
    xy <- sf::st_coordinates(parts[i])[, 1:2, drop = FALSE]
    t <- (xy[, 1] - ax$centre[1]) * ax$u[1] + (xy[, 2] - ax$centre[2]) * ax$u[2] - ax$from
    c(min(t), max(t))
  })
  out <- do.call(rbind, out)
  out[out[, 2] - out[, 1] > 1e-6, , drop = FALSE]
}

plot_envelope_section <- function(x, section, at, mode) {
  g <- x$geometry
  if (is.null(g) || !nrow(g)) cli::cli_abort("No envelope was built for any zone.")
  ax <- section_axis(x$site, x$segments, section, at)
  rects <- do.call(rbind, lapply(seq_len(nrow(g)), function(i) {
    iv <- section_intervals(sf::st_geometry(g)[i], ax)
    if (is.null(iv) || !nrow(iv)) return(NULL)
    data.frame(zone = g$zone[i], change = g$change[i], storey = g$storey[i], x0 = iv[, 1], x1 = iv[, 2],
               y0 = g$floor_level[i], y1 = g$ceiling_level[i])
  }))
  if (is.null(rects)) cli::cli_abort("The section line crosses no envelope.")
  rects$zone <- factor(rects$zone, levels = x$zones)
  rects$change <- factor(rects$change, levels = x$changes)
  ink <- capacity_ink(mode)
  acc <- capacity_palette("categorical", 2, mode = mode)
  width <- ax$to - ax$from
  ground <- data.frame(x0 = 0, x1 = width)
  base <- rects[rects$change == "Base", ]
  p <- ggplot2::ggplot() +
    ggplot2::geom_hline(yintercept = 0, colour = ink$baseline, linewidth = 0.4) +
    ggplot2::geom_segment(data = ground, ggplot2::aes(x = .data$x0, xend = .data$x1, y = 0, yend = 0),
                          colour = ink$primary, linewidth = 1)
  if (length(x$changes) > 1) {
    # Base under every change panel, in grey; the change on top, in colour.
    ghost <- do.call(rbind, lapply(x$changes, function(ch) {
      if (!nrow(base)) return(NULL)
      b <- base
      b$change <- factor(ch, levels = x$changes)
      b
    }))
    chg <- rects[rects$change != "Base", ]
    p <- p +
      ggplot2::geom_rect(data = chg, ggplot2::aes(xmin = .data$x0, xmax = .data$x1, ymin = .data$y0,
                                                  ymax = .data$y1), fill = acc[2], colour = ink$surface,
                         linewidth = 0.3) +
      ggplot2::geom_rect(data = ghost, ggplot2::aes(xmin = .data$x0, xmax = .data$x1, ymin = .data$y0,
                                                    ymax = .data$y1),
                         fill = ifelse(ghost$change == "Base", acc[1], ink$reference),
                         colour = ink$surface, linewidth = 0.3) +
      # The change outlined on top, so what it takes away shows too.
      ggplot2::geom_rect(data = chg, ggplot2::aes(xmin = .data$x0, xmax = .data$x1, ymin = .data$y0,
                                                  ymax = .data$y1), fill = NA, colour = acc[2], linewidth = 0.35)
  } else {
    p <- p + ggplot2::geom_rect(data = rects, ggplot2::aes(xmin = .data$x0, xmax = .data$x1, ymin = .data$y0,
                                                           ymax = .data$y1),
                                fill = acc[1], colour = ink$surface, linewidth = 0.3)
  }
  lab <- envelope_panel_labels(x)
  lab$zone <- factor(lab$zone, levels = x$zones)
  lab$change <- factor(lab$change, levels = x$changes)
  top <- max(rects$y1)
  p <- p + ggplot2::geom_text(data = lab, ggplot2::aes(x = 0, y = top * 1.3, label = .data$label),
                              hjust = 0, vjust = 1, size = 2.8, colour = ink$secondary)
  from <- if (section == "depth") "road frontage" else "side boundary"
  where <- if (is.null(at)) "the middle of the site" else paste0("the site ", at, " m from the ",
                                                                  if (section == "depth") "side" else "road")
  sub <- paste0("Section through ", where, ", ", if (section == "depth") "road (left) to rear"
                else "side to side", "; storeys at their floor levels",
                if (length(x$changes) > 1) "; grey is the base envelope, colour what each change adds (outlined, so what it removes shows too)" else "",
                ". Labels give floor area after site-wide caps such as coverage.")
  p + envelope_facets(x) +
    ggplot2::scale_x_continuous(paste("Distance from the", from, "(m)"), expand = ggplot2::expansion(c(0.02, 0.02))) +
    ggplot2::scale_y_continuous("Height (m)", expand = ggplot2::expansion(c(0, 0.04))) +
    ggplot2::coord_cartesian(ylim = c(0, top * 1.32)) +
    ggplot2::labs(title = envelope_title(x), subtitle = wrap_text(sub, 100),
                  caption = wrap_text(plot_caption(x$conversion), 110)) +
    theme_capacity(mode = mode, grid = "y")
}

plot_envelope_axo <- function(x, mode) {
  g <- x$geometry
  if (is.null(g) || !nrow(g)) cli::cli_abort("No envelope was built for any zone.")
  cc <- sf::st_coordinates(sf::st_centroid(sf::st_union(sf::st_geometry(x$site))))[1, 1:2]
  proj <- function(geom, z) {
    xy <- sf::st_coordinates(geom)
    id <- interaction(as.data.frame(xy[, setdiff(colnames(xy), c("X", "Y")), drop = FALSE]), drop = TRUE)
    data.frame(x = (xy[, "X"] - cc[1]) - (xy[, "Y"] - cc[2]),
               y = ((xy[, "X"] - cc[1]) + (xy[, "Y"] - cc[2])) / 2 + z, id = as.character(id))
  }
  site <- proj(sf::st_geometry(x$site), 0)
  ground <- do.call(rbind, lapply(seq_along(x$zones), function(i) do.call(rbind, lapply(x$changes, function(ch) {
    s <- site
    s$zone <- x$zones[i]
    s$change <- ch
    s
  }))))
  plates <- do.call(rbind, lapply(seq_len(nrow(g)), function(i) {
    q <- proj(sf::st_geometry(g)[i], g$floor_level[i])
    q$storey <- g$storey[i]
    q$zone <- as.character(g$zone[i])
    q$change <- as.character(g$change[i])
    q$id <- paste(i, q$id)
    q
  }))
  for (d in c("ground", "plates")) {
    v <- get(d)
    v$zone <- factor(v$zone, levels = x$zones)
    v$change <- factor(v$change, levels = x$changes)
    assign(d, v)
  }
  ink <- capacity_ink(mode)
  n <- max(plates$storey, 2)
  shades <- capacity_palette("sequential", n, mode = mode)
  plates$storey_f <- factor(plates$storey, levels = seq_len(n))
  p <- ggplot2::ggplot() +
    ggplot2::geom_polygon(data = ground, ggplot2::aes(.data$x, .data$y, group = interaction(.data$id, .data$zone,
                                                                                            .data$change)),
                          fill = ink$neutral, colour = ink$baseline, linewidth = 0.3)
  for (k in sort(unique(plates$storey))) {
    p <- p + ggplot2::geom_polygon(data = plates[plates$storey == k, ],
                                   ggplot2::aes(.data$x, .data$y, group = .data$id, fill = .data$storey_f),
                                   colour = ink$surface, linewidth = 0.3)
  }
  lab <- envelope_panel_labels(x)
  lab$zone <- factor(lab$zone, levels = x$zones)
  lab$change <- factor(lab$change, levels = x$changes)
  ry <- range(c(ground$y, plates$y))
  rx <- range(c(ground$x, plates$x))
  p + ggplot2::geom_text(data = lab, ggplot2::aes(x = rx[1], y = ry[2] + 0.08 * diff(ry), label = .data$label),
                         hjust = 0, vjust = 1, size = 2.8, colour = ink$secondary) +
    ggplot2::scale_fill_manual(values = stats::setNames(shades, seq_len(n)), name = "Storey", drop = TRUE) +
    envelope_facets(x) +
    ggplot2::coord_equal(xlim = rx, ylim = c(ry[1], ry[2] + 0.1 * diff(ry))) +
    ggplot2::labs(title = envelope_title(x), x = NULL, y = NULL,
                  subtitle = wrap_text(paste("Axonometric: each storey's envelope at its floor level, heights to scale.",
                                             "Labels give floor area after site-wide caps such as coverage."), 100),
                  caption = wrap_text(plot_caption(x$conversion), 110)) +
    theme_capacity(mode = mode, grid = "none") +
    ggplot2::theme(axis.text = ggplot2::element_blank())
}

plot_envelope_bars <- function(x, measure, mode) {
  check_choice(measure, c("floor_area", "dwellings", "height", "far", "coverage"), null_ok = FALSE)
  s <- x$summary
  # Changes that do not apply keep their slot, empty.
  s$value <- ifelse(s$applies, s[[measure]], NA)
  fmt <- switch(measure, floor_area = label_area, dwellings = label_count,
                height = function(v) sprintf("%.1f m", v), far = function(v) sprintf("%.2f", v),
                coverage = function(v) sprintf("%.0f%%", 100 * v))
  ink <- capacity_ink(mode)
  nm <- c(floor_area = "Floor area", dwellings = "Dwellings", height = "Height", far = "Floor area ratio",
          coverage = "Coverage")[[measure]]
  dodge <- ggplot2::position_dodge(width = 0.8)
  ggplot2::ggplot(s, ggplot2::aes(.data$zone, .data$value, fill = .data$change)) +
    ggplot2::geom_col(position = dodge, width = 0.75, na.rm = TRUE) +
    ggplot2::geom_text(ggplot2::aes(label = ifelse(is.na(.data$value), "", fmt(.data$value))), position = dodge,
                       vjust = -0.4, size = 2.3, na.rm = TRUE,
                       colour = ink$secondary) +
    scale_fill_capacity_d(name = NULL, mode = mode) +
    ggplot2::scale_y_continuous(nm, labels = fmt, expand = ggplot2::expansion(c(0, 0.1))) +
    ggplot2::labs(title = paste0(nm, " by zone, ", sub("^Building envelopes by zone, ", "", envelope_title(x))),
                  x = NULL, caption = wrap_text(plot_caption(x$conversion), 110)) +
    theme_capacity(mode = mode, grid = "y") +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 30, hjust = 1))
}

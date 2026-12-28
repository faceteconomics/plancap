# Envelopes zone by zone: the building envelope each zone's rules allow on
# one site (a standard test lot or a real site), and what marginal changes
# to those rules do to it. Built with the same engine and rulebook as a
# region-wide run, so the envelope here is the one the region total counts.

#' A standard test site
#'
#' A rectangular lot fronting a road, with lots of the same size on either
#' side and one lot behind, so its boundaries classify as one road frontage,
#' two sides and a rear. Use it with [zone_envelopes()] to compare zones on
#' like terms. The lot is drawn about the origin with the road to the south,
#' so the rear boundary faces north (which matters only for rules that
#' depend on orientation).
#'
#' @param width Frontage width (m).
#' @param depth Depth from the road (m).
#' @param road_width Width of the road in front (m).
#' @param corner If `TRUE`, a second road runs along the west side, making a
#'   corner site.
#' @param crs A projected coordinate reference system in metres. The default
#'   (`EPSG:3857`) is true to scale at the origin.
#' @return A list of class `plancap_test_site`: `parcels` (the lot, with id
#'   `"SITE"`, and its neighbours), `roads`, and the dimensions.
#' @export
#' @examples
#' test_site(15, 40)
#' test_site(20, 30, corner = TRUE)
test_site <- function(width = 15, depth = 40, road_width = 20, corner = FALSE, crs = "EPSG:3857") {
  check_number(width, lower = 1)
  check_number(depth, lower = 1)
  check_number(road_width, lower = 1)
  check_flag(corner)
  w <- width
  d <- depth
  ids <- c("SITE", if (!corner) "WEST", "EAST", "REAR")
  geoms <- list(box(0, 0, w, d), if (!corner) box(-w, 0, 0, d), box(w, 0, 2 * w, d),
                box(if (corner) 0 else -w, d, 2 * w, 2 * d))
  parcels <- sf::st_sf(parcel_id = ids, geometry = sf::st_sfc(compact(geoms), crs = crs))
  span <- 4 * w + 2 * d
  rg <- list(box(-span, -road_width, span, 0))
  if (corner) rg[[2]] <- box(-road_width, 0, 0, span)
  roads <- sf::st_sf(road_id = paste0("R", seq_along(rg)), geometry = sf::st_sfc(rg, crs = crs))
  structure(list(parcels = parcels, roads = roads, site_id = "SITE", width = width, depth = depth,
                 road_width = road_width, corner = corner),
            class = "plancap_test_site")
}

#' @export
print.plancap_test_site <- function(x, ...) {
  cli::cli_text("{.strong plancap test site}: {x$width} m by {x$depth} m ({x$width * x$depth} m\u00b2), ",
                "{x$road_width} m road{if (x$corner) ', corner site' else ''}")
  invisible(x)
}

box <- function(x0, y0, x1, y1) {
  sf::st_polygon(list(matrix(c(x0, y0, x1, y0, x1, y1, x0, y1, x0, y0), ncol = 2, byrow = TRUE)))
}

#' Marginal changes to a zone's rules
#'
#' Changes for [zone_envelopes()] to apply to each zone it compares, such as
#' 3 m more height or a smaller side yard. Each is applied to the zone's own
#' rules only; a zone the change cannot apply to (no such rule, or a height
#' that comes from an overlay) is reported as not applicable.
#'
#' * `change_height()` raises (or lowers) the height limit by `by` metres:
#'   the total and the occupiable height together, the roof allowance as it
#'   is. A zone that states a storey count keeps its storey height
#'   (`storeys = "round"`: the new occupiable height divided into as many
#'   storeys of the old height as fit, rounded), keeps the count
#'   (`"keep"`: taller storeys) or drops it (`"drop"`: storeys of the default
#'   height).
#' * `change_rule()` sets or shifts any value in the zone by its path within
#'   the zone, as for [set_rule()]: `"ratios.coverage_max.value"`,
#'   `"density.site_area_per_dwelling"`, `"setbacks[2].distance"`.
#' * `change_setback()` changes setbacks chosen by name (as a yard's
#'   `name`) or by kind and boundaries, such as every plane on side and rear
#'   boundaries: `field` is `"distance"` for yards, `"start_height"` or
#'   `"angle_deg"` for planes.
#' * A function of the zone's rules (a list) returning the changed rules
#'   may be given in place of any of these.
#'
#' @param by Amount to add (negative to subtract).
#' @param to Value to set, in place of `by`.
#' @param storeys How a stated storey count follows a height change:
#'   `"round"`, `"keep"` or `"drop"`.
#' @param path Path of the value within the zone.
#' @param name Setback name(s), such as `"side"`.
#' @param kind Setback kind: `"yard"`, `"plane"`, `"upper_level"` or
#'   `"proportional"`.
#' @param boundaries Boundary classes the setback must apply to (any of).
#' @param field The setback field to change.
#' @param label Label for the change; a default is made from the arguments.
#' @return An object of class `plancap_rule_change`.
#' @name rule_changes
#' @examples
#' change_height(3)
#' change_rule("ratios.coverage_max.value", to = 0.6)
#' change_setback(name = "side", to = 0)
#' change_setback(kind = "plane", boundaries = "side", field = "start_height", by = 1)
NULL

#' @rdname rule_changes
#' @export
change_height <- function(by, storeys = c("round", "keep", "drop"), label = NULL) {
  check_number(by)
  storeys <- rlang::arg_match(storeys)
  fn <- function(z) {
    h <- z$height
    if (is.null(h) || !is.numeric(h$value) || length(h$value) != 1) return(NULL)
    occ_old <- h$occupiable %||% (h$value - (h$roof_allowance %||% 0))
    h$value <- h$value + by
    if (!is.null(h$occupiable)) h$occupiable <- h$occupiable + by
    occ_new <- occ_old + by
    if (occ_new <= 0 || h$value <= 0) return(NULL)
    if (!is.null(h$storeys)) {
      if (storeys == "round") {
        h$storeys <- max(1, round(occ_new / (occ_old / h$storeys)))
      } else if (storeys == "drop") {
        h$storeys <- NULL
      }
    }
    z$height <- h
    z
  }
  new_rule_change(fn, label %||% sprintf("Height %+g m", by))
}

#' @rdname rule_changes
#' @export
change_rule <- function(path, by = NULL, to = NULL, label = NULL) {
  check_string(path, null_ok = FALSE)
  check_by_to(by, to)
  keys <- parse_rule_path(path)
  fn <- function(z) {
    old <- get_in(z, keys)
    if (is.null(old) && is.null(to)) return(NULL)
    if (!is.null(by) && (!is.numeric(old) || length(old) != 1)) return(NULL)
    set_in(z, keys, if (!is.null(to)) to else old + by, path)
  }
  new_rule_change(fn, label %||% paste(path, change_text(by, to)))
}

#' @rdname rule_changes
#' @export
change_setback <- function(name = NULL, kind = NULL, boundaries = NULL, field = "distance", by = NULL,
                           to = NULL, label = NULL) {
  if (is.null(name) && is.null(kind)) cli::cli_abort("Give {.arg name} or {.arg kind}.")
  check_string(field, null_ok = FALSE)
  check_by_to(by, to)
  fn <- function(z) {
    sb <- z$setbacks
    if (!length(sb)) return(NULL)
    hit <- vapply(sb, function(s) {
      (is.null(name) || isTRUE(s$name %in% name)) &&
        (is.null(kind) || identical(s$kind, kind)) &&
        (is.null(boundaries) || any(unlist(s$boundaries) %in% boundaries))
    }, TRUE)
    hit <- hit & vapply(sb, function(s) is.numeric(s[[field]]) && length(s[[field]]) == 1 || !is.null(to), TRUE)
    if (!any(hit)) return(NULL)
    for (i in which(hit)) {
      v <- if (!is.null(to)) to else sb[[i]][[field]] + by
      sb[[i]][[field]] <- if (field == "distance") max(v, 0) else v
    }
    z$setbacks <- sb
    z
  }
  what <- paste(c(name, kind, if (length(boundaries)) paste0("(", paste(boundaries, collapse = ", "), ")")),
                collapse = " ")
  new_rule_change(fn, label %||% paste(what, field, change_text(by, to)))
}

new_rule_change <- function(fn, label) structure(list(fn = fn, label = label), class = "plancap_rule_change")

#' @export
print.plancap_rule_change <- function(x, ...) {
  cli::cli_text("{.strong plancap rule change}: {x$label}")
  invisible(x)
}

check_by_to <- function(by, to, call = rlang::caller_env()) {
  if (is.null(by) == is.null(to)) cli::cli_abort("Give one of {.arg by} or {.arg to}.", call = call)
  if (!is.null(by)) check_number(by, call = call)
}

change_text <- function(by, to) if (!is.null(to)) paste("=", format(to)) else sprintf("%+g", by)

get_in <- function(x, keys) {
  for (k in keys) {
    if (is.null(x)) return(NULL)
    if (is.numeric(k)) {
      if (k > length(x)) return(NULL)
      x <- x[[k]]
    } else {
      x <- x[[k]]
    }
  }
  x
}

as_rule_change <- function(x, nm, call = rlang::caller_env()) {
  if (inherits(x, "plancap_rule_change")) {
    if (nzchar(nm)) x$label <- nm
    return(x)
  }
  if (is.function(x)) {
    if (!nzchar(nm)) cli::cli_abort("A change given as a function needs a name in {.arg changes}.", call = call)
    return(new_rule_change(x, nm))
  }
  cli::cli_abort("Each change must be a {.fn change_height}, {.fn change_rule}, {.fn change_setback} or a function.",
                 call = call)
}

#' Compare zones' building envelopes, and what rule changes do to them
#'
#' Builds the envelope each zone's rules allow on one site, with the same
#' engine and rulebook as a region-wide run, so zones can be compared on like
#' terms and the effect of a marginal change (3 m more height, a smaller
#' yard, a steeper plane) read storey by storey.
#'
#' The site is either a standard lot from [test_site()], with its neighbours
#' in the same zone (or in `neighbour_zone`, to see the rules that apply next
#' to another zone), or a real site of a [scenario()], rezoned in turn to
#' each zone with its real neighbours, roads, overlays and terrain around it
#' (overlays still apply there, so a zone change may not show where an
#' overlay's height governs).
#'
#' @param x A rulebook (with a test site) or a [scenario()] (with
#'   `site_id`).
#' @param zones Zone keys to compare. Default: for a rulebook, every zone
#'   that builds (not method `"none"`); for a scenario, the site's own zone.
#' @param site A [test_site()], for a rulebook.
#' @param site_id For a scenario, the site to use.
#' @param changes A named list of rule changes ([change_height()],
#'   [change_rule()], [change_setback()] or functions of the zone's rules),
#'   each applied to every zone in turn. The rules as they stand are always
#'   included first, as `"Base"`.
#' @param neighbour_zone For a test site: the zone of the lots around it.
#'   Default the same zone as the site.
#' @param layers For a test site: overlay layers, by the layer names the
#'   rulebook's overlays read. Each is an sf layer, or a list of attribute
#'   values for a layer covering the whole test area, such as
#'   `list(height_variation_control = list(TYPE = "8"))` for a zone whose
#'   height comes from a height control map. A zone whose height comes from
#'   an overlay with no layer given builds nothing, and is flagged.
#'   Layers here apply to every zone compared.
#' @param zone_layers For a test site: layers for particular zones only, as
#'   a list by zone key of lists like `layers`, such as
#'   `list(BUS_TOWN_CENTRE = list(height_variation_control = list(TYPE = "8")))`,
#'   so a height map given for one zone does not apply to the others.
#' @param context For a scenario: the distance (m) around the site within
#'   which other parcels and roads are kept.
#' @param ... Passed to [estimate_capacity()], such as `variant_choice`,
#'   or `alternatives = TRUE` to report the figures with alternative
#'   standards beside them.
#' @return An object of class `plancap_envelopes`: `summary` (a row per zone
#'   and change: height, storeys, floor area, ground footprint, coverage,
#'   floor area ratio, dwellings, what limits the envelope, and the change
#'   from `"Base"`), `stack` (a row per storey), `geometry` (each storey's
#'   envelope footprint, before site-wide caps such as coverage), and `site`
#'   and `segments` (the site and its classified boundaries).
#' @seealso [plot_envelopes()]
#' @export
#' @examples
#' rb <- rulebook_example("exampleton")
#' env <- zone_envelopes(rb, site = test_site(15, 40),
#'                       changes = list("Height +3 m" = change_height(3)))
#' env
#' plot_envelopes(env)
zone_envelopes <- function(x, zones = NULL, site = test_site(), site_id = NULL, changes = list(),
                           neighbour_zone = NULL, layers = list(), zone_layers = list(), context = 150, ...) {
  if (!is.list(changes) || (length(changes) && inherits(changes, "plancap_rule_change"))) {
    changes <- list(changes)
  }
  nms <- names(changes) %||% rep("", length(changes))
  changes <- Map(as_rule_change, changes, nms)
  labels <- c("Base", vapply(changes, `[[`, "", "label"))
  if (anyDuplicated(labels)) cli::cli_abort("Each change needs a different label (and none may be {.val Base}).")

  if (inherits(x, "plancap_scenario")) {
    setup <- envelope_setup_real(x, site_id, context)
  } else {
    check_rulebook(x)
    if (!inherits(site, "plancap_test_site")) cli::cli_abort("{.arg site} must be a {.fn test_site}.")
    setup <- list(rulebook = x, parcels = site$parcels, roads = site$roads, ids = site$site_id,
                  site_zone = NULL, scenario = NULL, site = site)
    setup$layers <- test_site_layers(layers, setup)
    setup$zone_layers <- lapply(zone_layers, test_site_layers, setup = setup)
    bad <- setdiff(names(setup$zone_layers), names(x$zones))
    if (length(bad)) cli::cli_abort("{.arg zone_layers} names no zone{?s} {.val {bad}}.")
  }
  rb <- setup$rulebook
  all_zones <- names(rb$zones)
  if (is.null(zones)) {
    zones <- if (!is.null(setup$site_zone)) setup$site_zone
             else all_zones[vapply(rb$zones, function(z) !identical(z$method, "none"), TRUE)]
  }
  bad <- setdiff(c(zones, neighbour_zone), all_zones)
  if (length(bad)) cli::cli_abort("No zone{?s} {.val {bad}} in the rulebook.")
  if (!length(zones)) cli::cli_abort("No zones to compare.")

  rows <- list()
  stacks <- list()
  geoms <- list()
  site_geom <- NULL
  segs <- NULL
  for (zk in zones) {
    for (j in seq_along(labels)) {
      z <- rb$zones[[zk]]
      applies <- TRUE
      if (j > 1) {
        z2 <- changes[[j - 1]]$fn(unclass(z))
        if (is.null(z2)) applies <- FALSE else z <- structure(z2, class = class(rb$zones[[zk]]))
      }
      if (!applies) {
        rows[[length(rows) + 1]] <- data.frame(zone = zk, change = labels[j], applies = FALSE,
                                               stringsAsFactors = FALSE)
        next
      }
      rbj <- rb
      rbj$zones[[zk]] <- z
      setup_z <- setup
      setup_z$layers <- utils::modifyList(setup$layers %||% list(), setup$zone_layers[[zk]] %||% list())
      sc <- envelope_scenario(setup_z, rbj, zk, neighbour_zone %||% zk)
      cap <- estimate_capacity(sc, keep_geometry = TRUE, ...)
      out <- envelope_result(cap, setup$ids, zk, labels[j])
      fo <- z$height$from_overlay
      lay <- if (!is.null(fo)) rb$overlays[[fo]]$layer %||% fo
      out$summary$note <- if (!is.null(fo) && is.null(setup$scenario) && !lay %in% names(setup_z$layers))
        paste0("height comes from overlay '", fo, "': give layer '", lay, "' in `layers`") else NA_character_
      rows[[length(rows) + 1]] <- out$summary
      stacks[[length(stacks) + 1]] <- out$stack
      if (!is.null(out$geometry)) geoms[[length(geoms) + 1]] <- out$geometry
      if (is.null(site_geom)) {
        prep <- prepare_sites(sc)
        site_geom <- prep$sites[envelope_ids(prep$sites, setup$ids), ]
        segs <- prep$segments[prep$segments$site_id %in% site_geom$site_id, ]
      }
    }
  }
  summary <- bind_fill(rows)
  summary$zone_label <- vapply(summary$zone, function(k) rb$zones[[k]]$label %||% k, "")
  summary <- envelope_changes_vs_base(summary)
  summary$change <- factor(summary$change, levels = labels)
  summary$zone <- factor(summary$zone, levels = zones)
  summary <- summary[order(summary$zone, summary$change), c("zone", "zone_label", "change",
                                                            setdiff(names(summary), c("zone", "zone_label", "change")))]
  rownames(summary) <- NULL
  stack <- bind_fill(stacks)
  if (!is.null(stack)) {
    stack$change <- factor(stack$change, levels = labels)
    stack$zone <- factor(stack$zone, levels = zones)
  }
  geometry <- if (length(geoms)) do.call(rbind, geoms)
  if (!is.null(geometry)) {
    geometry$change <- factor(geometry$change, levels = labels)
    geometry$zone <- factor(geometry$zone, levels = zones)
  }
  structure(list(summary = summary, stack = stack, geometry = geometry, site = site_geom, segments = segs,
                 changes = labels, zones = zones, rulebook = rb$plan$name %||% NA_character_,
                 site_kind = if (is.null(setup$scenario)) "test" else "real",
                 test_site = setup$site, conversion = rb$conversion),
            class = "plancap_envelopes")
}

# A real site's context: the parcels and roads within `context` m, and the
# zone code each zone key maps from.
envelope_setup_real <- function(x, site_id, context) {
  check_string(site_id, null_ok = FALSE)
  check_number(context, lower = 0)
  prep <- prepare_sites(x)
  k <- envelope_ids(prep$sites, site_id)
  if (!length(k)) cli::cli_abort("No site {.val {site_id}} in the scenario.")
  geom <- sf::st_union(sf::st_geometry(prep$sites)[k])
  near <- sf::st_buffer(geom, context)
  keep <- lengths(sf::st_intersects(x$parcels, near)) > 0
  roads <- x$roads
  if (!is.null(roads)) roads <- roads[lengths(sf::st_intersects(roads, near)) > 0, ]
  zk <- prep$sites$zone_key[k]
  zk <- names(sort(table(zk), decreasing = TRUE))[1]
  list(rulebook = x$rulebook, parcels = x$parcels[keep, ], roads = roads, ids = site_id,
       site_zone = if (length(zk)) zk, scenario = x, site_geom = geom, site = NULL)
}

# Layers for a test site: sf layers as given, attribute lists as one polygon
# over the whole test area.
test_site_layers <- function(layers, setup, call = rlang::caller_env()) {
  if (!length(layers)) return(list())
  if (!is.list(layers) || is.null(names(layers)) || any(!nzchar(names(layers)))) {
    cli::cli_abort("{.arg layers} must be a named list.", call = call)
  }
  p <- setup$parcels
  bb <- sf::st_bbox(rbind(p[, "geometry"], setup$roads[, "geometry"]))
  whole <- sf::st_sfc(box(bb[["xmin"]] - 50, bb[["ymin"]] - 50, bb[["xmax"]] + 50, bb[["ymax"]] + 50),
                      crs = sf::st_crs(p))
  defs <- c(setup$rulebook$overlays, setup$rulebook$areas)
  out <- lapply(names(layers), function(nm) {
    l <- layers[[nm]]
    if (inherits(l, "sf")) return(sf::st_transform(l, sf::st_crs(p)))
    if (!is.list(l)) cli::cli_abort("Each layer must be an sf layer or a list of attribute values.", call = call)
    # Attributes not given that an overlay reading this layer filters on take
    # the filter's value, so the layer passes it.
    for (d in defs) {
      if (!identical(d$layer, nm)) next
      for (f in setdiff(names(d$filter), names(l))) l[[f]] <- d$filter[[f]][[1]]
    }
    sf::st_sf(as.data.frame(l, stringsAsFactors = FALSE), geometry = whole)
  })
  stats::setNames(out, names(layers))
}

# Sites that are the site asked for, or pieces of it.
envelope_ids <- function(sites, ids) {
  which(sites$site_id %in% ids | (!is.null(sites$parent_id) & sites$parent_id %in% ids))
}

# The scenario for one zone: zoning that puts the site (and, for a test site,
# its neighbours) in the zone, with each zone key mapped to itself.
envelope_scenario <- function(setup, rb, zone_key, neighbour_key) {
  zmap <- rb$zone_map %||% list()
  code_of <- function(k) {
    hit <- names(zmap)[vapply(zmap, function(v) identical(as.character(v), k), TRUE)]
    if (length(hit)) hit[1] else k
  }
  for (k in c(zone_key, neighbour_key)) if (identical(code_of(k), k) && length(zmap)) rb$zone_map[[k]] <- k
  if (is.null(setup$scenario)) {
    p <- setup$parcels
    bb <- sf::st_bbox(rbind(p[, "geometry"], setup$roads[, "geometry"]))
    pad <- 50
    whole <- sf::st_sfc(box(bb[["xmin"]] - pad, bb[["ymin"]] - pad, bb[["xmax"]] + pad, bb[["ymax"]] + pad),
                        crs = sf::st_crs(p))
    site <- sf::st_geometry(p)[p$parcel_id %in% setup$ids]
    rest <- sf::st_difference(whole, sf::st_union(site))
    zoning <- sf::st_sf(zone = c(code_of(zone_key), code_of(neighbour_key)),
                        geometry = c(sf::st_union(site), rest))
    return(scenario(paste("Envelope:", zone_key), rb, parcels = p, roads = setup$roads, zoning = zoning,
                    layers = setup$layers %||% list()))
  }
  x <- setup$scenario
  zf <- x$zone_field
  z <- x$zoning
  others <- suppressWarnings(sf::st_difference(z, setup$site_geom))
  others <- others[!sf::st_is_empty(others), ]
  add <- others[1, ]
  sf::st_geometry(add) <- sf::st_sfc(setup$site_geom, crs = sf::st_crs(z))
  add[[zf]] <- code_of(zone_key)
  zoning <- rbind(others, add)
  scenario_change(x, paste("Envelope:", zone_key), rulebook = rb, parcels = setup$parcels, roads = setup$roads,
                  zoning = zoning)
}

envelope_result <- function(cap, ids, zone, change) {
  s <- sf::st_drop_geometry(cap$sites)
  k <- envelope_ids(s, ids)
  s <- s[k, , drop = FALSE]
  # Storeys with floor area: a floor area ratio ends the stack below the
  # envelope's top.
  st <- cap$stack[cap$stack$site_id %in% s$site_id & cap$stack$enabled_area > 0, , drop = FALSE]
  area <- sum(s$area)
  fp <- sum(st$enabled_area[st$storey == 1])
  mode_of <- function(x) {
    x <- x[!is.na(x)]
    if (!length(x)) NA_character_ else names(sort(table(x), decreasing = TRUE))[1]
  }
  summary <- data.frame(
    zone = zone, change = change, applies = TRUE, site_area = area,
    height = if (nrow(st)) max(st$ceiling_level) else 0,
    storeys = if (nrow(st)) max(st$storey) else 0L,
    floor_area = sum(s$floor_area), footprint = fp,
    coverage = if (area > 0) fp / area else NA_real_,
    far = if (area > 0) sum(s$floor_area) / area else NA_real_,
    dwellings = sum(s$dwellings), dwellings_with_bonus = sum(s$dwellings_with_bonus),
    variant = mode_of(s$variant), envelope_binding = mode_of(s$envelope_binding),
    dwelling_binding = mode_of(s$dwelling_binding), flag = mode_of(s$flag),
    stringsAsFactors = FALSE)
  for (m in c("floor_area_with_alternatives", "dwellings_with_alternatives")) {
    if (!is.null(s[[m]])) summary[[m]] <- sum(s[[m]])
  }
  stack <- if (nrow(st)) data.frame(zone = zone, change = change, site_id = st$site_id, storey = st$storey,
                                    floor_level = st$floor_level, ceiling_level = st$ceiling_level,
                                    envelope_area = st$clipped_area, floor_area = st$enabled_area,
                                    binding = st$binding, row.names = NULL, stringsAsFactors = FALSE)
  g <- cap$envelope$geometry
  geometry <- NULL
  if (!is.null(g) && nrow(st)) {
    g <- g[g$site_id %in% s$site_id, ]
    m <- match(paste(g$site_id, g$storey), paste(st$site_id, st$storey))
    g <- g[!is.na(m), ]
    m <- m[!is.na(m)]
    if (nrow(g)) {
      g$floor_level <- st$floor_level[m]
      g$ceiling_level <- st$ceiling_level[m]
      g$zone <- zone
      g$change <- change
      geometry <- g[, c("zone", "change", "site_id", "storey", "floor_level", "ceiling_level")]
    }
  }
  list(summary = summary, stack = stack, geometry = geometry)
}

envelope_changes_vs_base <- function(d) {
  base <- d[d$change == "Base", , drop = FALSE]
  i <- match(d$zone, base$zone)
  for (m in c("height", "storeys", "floor_area", "dwellings")) {
    if (!is.null(d[[m]])) d[[paste0(m, "_change")]] <- ifelse(d$applies, d[[m]] - base[[m]][i], NA)
  }
  d
}

bind_fill <- function(rows) {
  rows <- rows[!vapply(rows, is.null, TRUE)]
  if (!length(rows)) return(NULL)
  cols <- unique(unlist(lapply(rows, names)))
  do.call(rbind, lapply(rows, function(r) {
    for (cc in setdiff(cols, names(r))) r[[cc]] <- NA
    r[cols]
  }))
}

#' @export
print.plancap_envelopes <- function(x, ...) {
  s <- x$summary
  where <- if (x$site_kind == "test" && !is.null(x$test_site)) {
    ts <- x$test_site
    paste0("a ", ts$width, " m by ", ts$depth, " m test site (", ts$width * ts$depth, " m\u00b2)")
  } else {
    paste0("site ", paste(unique(x$site$parent_id %||% x$site$site_id), collapse = ", "))
  }
  cli::cli_text("{.strong plancap envelopes}: {length(x$zones)} zone{?s} on {where}",
                if (length(x$changes) > 1) paste0("; changes: ", paste(x$changes[-1], collapse = ", ")) else "")
  show <- data.frame(zone = as.character(s$zone), change = as.character(s$change),
                     height = ifelse(s$applies, sprintf("%.1f m", s$height), "n/a"),
                     storeys = ifelse(s$applies, s$storeys, NA),
                     floor_area = ifelse(s$applies, label_area(s$floor_area), "n/a"),
                     coverage = ifelse(s$applies, sprintf("%.0f%%", 100 * s$coverage), ""),
                     far = ifelse(s$applies, sprintf("%.2f", s$far), ""),
                     dwellings = ifelse(s$applies, s$dwellings, NA),
                     limited_by = ifelse(s$applies, s$envelope_binding %|NA|% "", "not applicable"),
                     stringsAsFactors = FALSE)
  if (length(x$changes) > 1) {
    show$floor_area_change <- ifelse(s$change == "Base" | !s$applies, "",
                                     sprintf("%+.0f m\u00b2", s$floor_area_change))
  }
  if (!is.null(s$floor_area_with_alternatives)) {
    show$with_alternatives <- ifelse(s$applies, paste0(label_area(s$floor_area_with_alternatives), ", ",
                                                       s$dwellings_with_alternatives, " dw"), "")
  }
  print(show, row.names = FALSE, right = FALSE)
  notes <- unique(s[!is.na(s$note %||% NA), c("zone", "note")])
  for (i in seq_len(nrow(notes))) cli::cli_alert_info("{notes$zone[i]}: {notes$note[i]}")
  invisible(x)
}

#' Estimate plan-enabled capacity
#'
#' Turns each site's building envelope into floor area (residential and
#' business) and dwellings, by the path its zone's method sets:
#'
#' * **volumetric**: floor area from the envelope, split between residential
#'   and business by the zone's `use`, and residential floor area converted to
#'   dwellings by the rulebook's [conversion()];
#' * **density**: dwellings straight from the density rule (dwellings per
#'   hectare, land per dwelling, or the vacant-site minimum), at least one on
#'   an existing lot;
#' * **hybrid**: both, the lesser counts;
#' * **large sites** (at least `defaults$large_site$threshold`): dwellings by
#'   the land less the infrastructure deduction over a land area per dwelling,
#'   where the rulebook gives one (`large_site$method = "divisor"`, or any
#'   density zone); envelope sites over the threshold take the deduction on
#'   their envelope's dwellings.
#'
#' Then, in this order: floor area ratio and maximum site floorspace (capping
#' the stack from the ground up), no dwellings on a site whose envelope holds
#' no floor (unless a water yard emptied it) or whose land overlays removed,
#' maximum dwellings per site, the access width cap, minor dwellings (their
#' own column), area totals (a precinct's dwelling cap), and entitlements (a
#' minimum guaranteed by law, applied as a floor). Bonuses are reported apart,
#' in `*_with_bonus` columns.
#'
#' @section Alternative standards:
#' Some plans offer an alternative to a permitted standard, often by a
#' different consent route (Auckland's alternative height in relation to
#' boundary is a restricted discretionary activity). The rulebook's
#' `variant_choice` (see [set_variant_choice()]) says which the headline
#' figures use. With `alternatives = TRUE` the result also carries
#' `floor_area_with_alternatives` and `dwellings_with_alternatives`: the
#' same rules with each site taking whichever standard holds the most floor
#' area. The two are answers to different questions, not the ends of an
#' uncertainty range. Only sites with a choice are built again. A shared cap,
#' such as a precinct's dwelling total, is shared out afresh, so a single
#' site's dwellings can fall. Bonuses are not added to these figures.
#'
#' Results are **plan-enabled, gross, blank-slate**: what the rules allow if no
#' buildings existed, before feasibility or take-up.
#'
#' @param x A [scenario()].
#' @param envelope Optional envelope from [build_envelopes()] for `x`, to
#'   avoid rebuilding it.
#' @param baseline Optional earlier `plancap_capacity`: sites whose inputs are
#'   unchanged are copied (see [build_envelopes()]).
#' @param conversion Optional [conversion()] overriding the rulebook's.
#' @param alternatives Whether to report capacity with the alternative
#'   standards as well (see the section).
#' @param ... Passed to [build_envelopes()].
#' @param .height_bonus Internal: whether to evaluate height bonuses (the
#'   second, bonus run sets this to `FALSE`).
#' @return A `plancap_capacity` object: `sites` (`sf`, one row per site, every
#'   site kept, with floor area, dwellings, the path and binding constraints
#'   and flags), `stack` (per storey, with the residential and business
#'   split), the `envelope`, the `rulebook`, the `conversion` used and a
#'   `report`.
#' @export
#' @examples
#' town <- exampleton()
#' sc <- scenario("Operative", rulebook_example("exampleton"),
#'   parcels = town$parcels[town$parcels$parcel_type == "land", ][1:80, ],
#'   roads = town$parcels[town$parcels$parcel_type == "road", ],
#'   zoning = town$zoning, layers = town[c("height_areas", "transit")])
#' cap <- estimate_capacity(sc)
#' cap
estimate_capacity <- function(x, envelope = NULL, baseline = NULL, conversion = NULL,
                              alternatives = FALSE, ..., .height_bonus = TRUE) {
  check_flag(alternatives, null_ok = FALSE)
  if (!inherits(x, "plancap_scenario")) cli::cli_abort("{.arg x} must be a {.fn scenario}.")
  rb <- x$rulebook
  conv <- if (!is.null(conversion)) unclass(conversion) else rb$conversion
  if (is.null(conv)) {
    cli::cli_abort(c("The rulebook has no floor area to dwellings conversion.",
                     "i" = "Add one with {.fn set_conversion}, or pass {.arg conversion}."))
  }
  prep <- prepare_sites(x)
  if (is.null(envelope)) {
    envelope <- build_envelopes(x, include_density = TRUE,
                                baseline = if (!is.null(baseline)) baseline$envelope, ...)
  }
  dflt <- utils::modifyList(rulebook_defaults(), rb$defaults %||% list())
  res <- resolve_sites(prep, rb)
  s <- sf::st_drop_geometry(prep$sites)
  ev <- envelope$sites[match(s$site_id, envelope$sites$site_id), ]
  params <- res$params
  pz <- lapply(res$param_id, function(p) if (is.na(p)) NULL else params[[p]])
  method <- vapply(pz, function(z) z$method %||% NA_character_, "")
  report <- list()
  # The land a floor area ratio and a density are measured on: the whole site
  # (as capacityengine), or the net site area, without access legs.
  morph <- prep$morphology %||% morphology_defaults()
  net_area <- s$net_area %||% s$area
  net_area[is.na(net_area)] <- s$area[is.na(net_area)]
  far_land <- if (identical(morph$far_area, "net")) net_area else s$area

  # ---- Floor area: caps on the whole stack, then the use split ---------------
  st <- envelope$stack
  st <- cap_stack_total(st, s, pz, envelope, far_land)
  st <- split_use(st, s, pz)
  f <- factor(st$site_id, levels = s$site_id)
  sum_by <- function(v) {
    out <- as.vector(tapply(v, f, sum))
    out[is.na(out)] <- 0
    out
  }
  floor_area <- sum_by(st$enabled_area)
  res_area <- sum_by(st$residential_area)
  bus_area <- sum_by(st$business_area)

  # ---- Dwellings by path --------------------------------------------------------
  area <- s$area
  removed <- ev$removed_area %||% rep(0, nrow(s))
  removed[is.na(removed)] <- 0
  # Excluded land is measured after access legs come off, so it comes off
  # either basis.
  land <- pmax(0, (if (identical(morph$density_area, "net")) net_area else area) - removed)
  ls_d <- dflt$large_site
  threshold <- ls_d$threshold %||% Inf
  deduction <- ls_d$deduction %||% 0
  by_divisor <- identical(ls_d$method, "divisor")
  ls_div <- vapply(pz, function(z) z$density$large_site$area_per_dwelling %||% NA_real_, 0)
  over <- !is.na(area) & area >= threshold & !is.na(ls_div)
  vol_zone <- method %in% c("volumetric", "hybrid")
  is_large <- over & (!vol_zone | by_divisor)
  is_density <- method %in% "density" & !is_large
  is_vol <- !is.na(method) & method != "none" & !is_large & !is_density

  path <- ifelse(is_large, "large_site", ifelse(is_density, "density",
                 ifelse(is_vol, "volumetric", NA_character_)))
  binding <- rep(NA_character_, nrow(s))
  dwell <- rep(0, nrow(s))

  d_den <- density_dwellings(pz, land)
  if (any(is_density)) {
    dwell[is_density] <- d_den$n[is_density]
    binding[is_density] <- d_den$binding[is_density]
  }
  if (any(is_large)) {
    dwell[is_large] <- floor(land[is_large] * (1 - deduction) / ls_div[is_large])
    binding[is_large] <- "large_site_subdivision"
  }
  min_size <- vapply(pz, function(z) z$density$min_dwelling_size %||% NA_real_, 0)
  d_vol <- floor_to_dwellings(res_area, conv, min_size)
  if (any(is_vol)) {
    dwell[is_vol] <- d_vol[is_vol]
    binding[is_vol] <- "floor_area"
  }
  hybrid <- method %in% "hybrid" & is_vol
  take <- hybrid & !is.na(d_den$n) & d_den$n < dwell
  dwell[take] <- d_den$n[take]
  binding[take] <- d_den$binding[take]
  path[take] <- "hybrid_density"
  # A large envelope site counts dwellings after the same allowance for roads
  # and reserves the divisor makes; floor area keeps the whole envelope.
  env_large <- over & !is_large & path %in% "volumetric"
  if (deduction > 0 && any(env_large)) dwell[env_large] <- floor(dwell[env_large] * (1 - deduction))

  # The site shape factor: a site creating vacant sites must hold the zone's
  # rectangle clear of its yards; one that cannot keeps one dwelling, and none
  # creates more sites than its developable area holds rectangles.
  shape_fits <- rep(NA, nrow(s))
  sub_path <- path %in% c("density", "hybrid_density", "large_site")
  if (any(sub_path) && !identical(dflt$site_shape_factor, FALSE)) {
    excl <- exclusion_layers(rb, x$layers, sf::st_crs(prep$sites))
    sh <- shape_factor_core(prep, res, excl)
    k <- match(s$site_id, sh$site_id)
    on <- sub_path & !is.na(k) & !is.na(sh$fits[k])
    shape_fits[on] <- sh$fits[k[on]]
    cap <- ifelse(sh$fits[k], pmax(1L, sh$max_lots[k]), 1L)
    cut <- on & cap < dwell
    dwell[cut] <- cap[cut]
    binding[cut] <- "site_shape_factor"
    report$site_shape_tested <- nrow(sh)
    report$site_shape_binding <- sum(cut)
  }

  # No buildable envelope: no dwelling, unless a water yard emptied the lot.
  no_env <- sub_path & ev$floor_area %in% 0 & !(ev$water_yard_share %||% rep(0, nrow(s)) >= 0.5)
  dwell[no_env] <- 0
  binding[no_env] <- "no_buildable_envelope"
  gone <- sub_path & removed > 0 & land < dflt$min_floorplate
  dwell[gone] <- 0
  binding[gone] <- "overlay_exclusion"

  # Dwellings per site, access width.
  mx <- vapply(pz, function(z) z$density$max_dwellings_per_site %||% NA_real_, 0)
  cut <- !is.na(mx) & dwell > mx
  dwell[cut] <- mx[cut]
  binding[cut] <- "max_dwellings_per_site"
  acc <- access_width_cap(pz, s)
  cut <- !is.na(acc) & dwell > acc
  dwell[cut] <- acc[cut]
  binding[cut] <- "access_width"

  minor <- vapply(pz, function(z) z$density$minor_dwellings_per_site %||% 0, 0)
  minor <- ifelse(path %in% c("density", "hybrid_density") & dwell > 0, minor * dwell, 0)

  # Area totals: a precinct's (or sub-area group's) dwelling cap, shared in
  # proportion.
  tot <- area_totals(dwell, s, prep, rb)
  dwell <- tot$dwellings
  binding[tot$capped] <- "area_total"
  report$area_totals_applied <- tot$applied

  # Entitlements: a minimum guaranteed whatever the local rules say, on sites
  # that can build at all.
  ent <- entitlements(dwell, s, rb, prep, can_build = floor_area > 0 | sub_path)
  binding[ent$raised] <- "entitlement"
  dwell <- ent$dwellings

  # Bonuses, reported apart. A height bonus needs the envelope again with the
  # extra height, built incrementally (only the sites that qualify change);
  # the other bonuses then apply on top.
  b_fa <- floor_area
  b_dw <- dwell
  b_res <- res_area
  hb <- height_bonus_add(s, rb, prep)
  if (.height_bonus && length(hb)) {
    env_b <- build_envelopes(x, include_density = TRUE, baseline = envelope, height_add = hb, ...)
    cb <- estimate_capacity(x, envelope = env_b, conversion = conversion, .height_bonus = FALSE)
    m <- match(s$site_id, cb$sites$site_id)
    b_fa <- cb$sites$floor_area[m]
    b_dw <- cb$sites$dwellings[m]
    b_res <- cb$sites$residential_floor_area[m]
    report$height_bonus_sites <- length(hb)
  }
  bon <- bonuses(b_dw, b_fa, b_res, s, pz, rb, prep, conv, min_size)

  out <- prep$sites[, "site_id"]
  out$parent_id <- s$parent_id
  out$zone_key <- s$zone_key
  out$zone_code <- s$zone_code
  out$area <- area
  out$net_area <- s$net_area
  out$method <- method
  out$path <- path
  out$variant <- ev$variant
  out$storeys <- ev$storeys
  out$storeys_allowed <- ev$storeys_allowed %||% rep(NA_integer_, nrow(s))
  out$height <- ev$height
  out$footprint <- ev$footprint
  out$floor_area <- floor_area
  out$residential_floor_area <- res_area
  out$business_floor_area <- bus_area
  out$dwellings <- as.integer(dwell)
  out$minor_dwellings <- as.integer(minor)
  out$floor_area_with_bonus <- bon$floor_area
  out$dwellings_with_bonus <- as.integer(bon$dwellings)
  out$envelope_binding <- ev$binding
  out$dwelling_binding <- binding
  out$removed_area <- removed
  out$site_shape_fits <- shape_fits
  has_aw <- vapply(pz, function(z) !is.null(z$density$access_width), logical(1))
  aw <- if (!is.null(s$access_width)) s$access_width else ifelse(s$frontage > 0, s$frontage, NA)
  out$access_width <- aw
  out$access_method <- s$access_method %||% ifelse(is.na(aw), "none", "frontage")
  out$access_unmeasured <- has_aw & is.na(aw) & dwell > 0
  out$flag <- ifelse(is.na(s$zone_key), "no_zone",
              ifelse(is.na(method), "no_rules",
              ifelse(method %in% "none", "no_capacity_zone",
              ifelse(floor_area == 0 & dwell == 0, "no_capacity", "ok"))))
  if (alternatives) {
    if (identical(envelope$settings$choice, "max")) {
      cli::cli_inform(c("i" = "The headline figures already take the most enabling standard on each site, so the figures with alternatives are the same.",
                        "i" = "Set the headline with {.fn set_variant_choice} or {.arg variant_choice}."))
      out$floor_area_with_alternatives <- out$floor_area
      out$dwellings_with_alternatives <- out$dwellings
    } else {
      args <- list(...)
      args <- args[setdiff(names(args), c("variant_choice", "keep_geometry", "keep_setbacks"))]
      env_a <- do.call(build_envelopes, c(list(x, include_density = TRUE, variant_choice = "max",
                                               baseline = envelope), args))
      ca <- estimate_capacity(x, envelope = env_a, conversion = conversion, .height_bonus = FALSE)
      m <- match(s$site_id, ca$sites$site_id)
      out$floor_area_with_alternatives <- ca$sites$floor_area[m]
      out$dwellings_with_alternatives <- ca$sites$dwellings[m]
      report$alternatives_rebuilt <- nrow(s) - env_a$report$copied_from_baseline
    }
  }
  report$envelope <- envelope$report
  structure(list(sites = out, stack = st, envelope = envelope, rulebook = rb,
                 conversion = conv, scenario = x$name, report = report,
                 inputs = x, options = list(...)),
            class = "plancap_capacity")
}

# Floor area ratio and maximum site floorspace cap the stack's total from the
# ground up: lower storeys keep their area, the top ones give it up.
cap_stack_total <- function(st, s, pz, envelope, land = s$area) {
  if (!nrow(st)) return(st)
  st <- st[order(st$site_id, st$storey), , drop = FALSE]
  i <- match(st$site_id, s$site_id)
  far <- vapply(pz, function(z) {
    r <- z$ratios$far_max
    if (is.null(r)) NA_real_ else if (is.numeric(r)) r else if (is.numeric(r$value)) r$value else NA_real_
  }, 0)
  msf <- vapply(pz, function(z) z$form$max_site_floorspace %||% NA_real_, 0)
  cap <- pmin(far * land, msf, na.rm = TRUE)
  cum_before <- stats::ave(st$enabled_area, st$site_id, FUN = function(v) c(0, utils::head(cumsum(v), -1)))
  allowed <- pmax(0, cap[i] - cum_before)
  bind <- !is.na(allowed) & allowed < st$enabled_area - 1e-9
  st$binding[bind] <- ifelse(!is.na(far[i][bind]) & far[i][bind] * land[i][bind] <= msf[i][bind] %|NA|% Inf,
                             "far", "max_site_floorspace")
  st$enabled_area[bind] <- allowed[bind]
  st[st$enabled_area > 0 | !bind, , drop = FALSE]
}

# Residential and business floor area per storey, from the zone's use and
# residential share (a number or bands by storey); floor area over land where
# an overlay keeps dwellings out is business where the zone allows it.
split_use <- function(st, s, pz) {
  st$residential_area <- rep(0, nrow(st))
  st$business_area <- rep(0, nrow(st))
  if (!nrow(st)) return(st)
  i <- match(st$site_id, s$site_id)
  for (k in unique(i)) {
    rows <- which(i == k)
    z <- pz[[k]]
    u <- z$use %||% list()
    res_ok <- !isFALSE(u$residential)
    bus_ok <- isTRUE(u$business)
    share <- u$residential_share
    sh <- if (is.null(share)) (if (res_ok && !bus_ok) 1 else if (!res_ok) 0 else 1)
          else resolve_ratio(share, list(storey = st$storey[rows]))
    sh <- rep_len(sh, length(rows))
    if (!res_ok) sh[] <- 0
    ea <- st$enabled_area[rows]
    ra <- ea * sh
    ba <- if (bus_ok) ea * (1 - sh) else rep(0, length(rows))
    rex <- st$residential_excluded[rows] %||% 0
    frac <- ifelse(st$clipped_area[rows] > 0, pmin(1, rex / st$clipped_area[rows]), 0)
    moved <- ra * frac
    ra <- ra - moved
    if (bus_ok) ba <- ba + moved else st$enabled_area[rows] <- ea - moved
    st$residential_area[rows] <- ra
    st$business_area[rows] <- ba
  }
  st
}

# Dwellings from a density rule: dwellings per hectare (or land per dwelling),
# else the vacant-site minimum with at least one dwelling on an existing lot.
density_dwellings <- function(pz, land) {
  n <- rep(NA_real_, length(pz))
  binding <- rep("no_density_rule", length(pz))
  for (k in seq_along(pz)) {
    d <- pz[[k]]$density
    if (is.null(d)) next
    dph <- d$dwellings_per_ha %||% (if (!is.null(d$site_area_per_dwelling) && d$site_area_per_dwelling > 0)
      10000 / d$site_area_per_dwelling)
    if (!is.null(dph) && dph > 0) {
      n[k] <- floor(land[k] / 10000 * dph + 1e-9)
      binding[k] <- "density"
    } else {
      mn <- d$vacant_site_min_area %||% d$min_site_area
      if (!is.null(mn) && mn > 0) {
        n[k] <- max(1, floor(land[k] / mn))
        binding[k] <- "vacant_site_minimum"
      }
    }
  }
  list(n = n, binding = binding)
}

# Residential floor area to dwellings: floor area times efficiency over the
# dwelling size (or the unit mix's average size); a site with at least the
# minimum floor area counts one.
floor_to_dwellings <- function(res_area, conv, min_size = NA) {
  size <- conv$dwelling_size %||%
    sum(vapply(conv$unit_mix, function(u) u$size * u$share, 0))
  eff <- conv$efficiency %||% 1
  n <- floor(res_area * eff / size + 1e-9)
  if (isTRUE(conv$min_one_dwelling)) {
    floor1 <- conv$min_one_dwelling_floor %||% min_size
    floor1 <- rep_len(floor1, length(n))
    one <- n < 1 & !is.na(floor1) & res_area >= floor1 & res_area > 0
    n[one] <- 1
  }
  n
}

# The access width table: the measured access width (frontage, or a rear
# site's entrance strip, easements and access lots; find_access_widths()) to
# the most dwellings it may serve. A site with no measurable access is
# unknown, not zero, so the cap does not apply and the site is flagged
# (capacityengine item 260).
access_width_cap <- function(pz, s) {
  out <- rep(NA_real_, length(pz))
  for (k in seq_along(pz)) {
    tab <- pz[[k]]$density$access_width
    if (is.null(tab)) next
    f <- if (!is.null(s$access_width)) s$access_width[k] else s$frontage[k]
    if (is.na(f) || f <= 0) next
    for (b in tab) {
      if (f >= (b[["min"]] %||% 0) && f < (b[["max"]] %||% Inf)) {
        out[k] <- b$max_dwellings %||% NA_real_
        break
      }
    }
  }
  out
}

area_totals <- function(dwell, s, prep, rb) {
  capped <- rep(FALSE, length(dwell))
  applied <- 0L
  ar <- prep$areas
  ar <- ar[ar$share >= 0.5, , drop = FALSE]
  groups <- list()
  for (a in names(rb$areas)) {
    def <- rb$areas[[a]]
    rows <- ar[ar$area == a, , drop = FALSE]
    if (!nrow(rows)) next
    if (!is.null(def$totals$max_dwellings)) {
      groups[[length(groups) + 1]] <- list(sites = unique(rows$site_id), cap = def$totals$max_dwellings)
    }
    for (sk in names(def$sub_areas)) {
      sa <- def$sub_areas[[sk]]
      mxd <- sa$totals$max_dwellings
      if (is.null(mxd)) next
      members <- if (!is.null(sa$total_group)) {
        subs <- names(Filter(function(x) identical(x$total_group, sa$total_group), def$sub_areas))
        unique(rows$site_id[toupper(rows$sub_area) %in% toupper(subs)])
      } else unique(rows$site_id[toupper(rows$sub_area) == toupper(sk)])
      groups[[length(groups) + 1]] <- list(sites = members, cap = mxd)
    }
  }
  for (g in unique(groups)) {
    i <- match(g$sites, s$site_id)
    i <- i[!is.na(i)]
    if (!length(i)) next
    tot <- sum(dwell[i], na.rm = TRUE)
    if (tot > g$cap && tot > 0) {
      # Shares of the total, in whole dwellings that add up to it (largest
      # remainder): rounding each site down would leave a precinct of
      # one-dwelling sites far under its total.
      share <- dwell[i] * g$cap / tot
      share[is.na(share)] <- 0
      whole <- floor(share)
      left <- round(g$cap - sum(whole))
      if (left > 0) {
        o <- order(-(share - whole))[seq_len(min(left, length(share)))]
        whole[o] <- whole[o] + 1
      }
      dwell[i] <- ifelse(is.na(dwell[i]), dwell[i], whole)
      capped[i] <- TRUE
      applied <- applied + 1L
    }
  }
  list(dwellings = dwell, capped = capped, applied = applied)
}

site_meets <- function(when, s, prep) {
  if (is.null(when)) return(rep(TRUE, nrow(s)))
  ok <- rep(TRUE, nrow(s))
  if (!is.null(when$distance_to)) {
    d <- prep$distances[prep$distances$layer == when$distance_to, ]
    dd <- d$distance[match(s$site_id, d$site_id)]
    if (!is.null(when$max_distance)) ok <- ok & !is.na(dd) & dd <= when$max_distance
    if (!is.null(when$min_distance)) ok <- ok & !is.na(dd) & dd >= when$min_distance
  }
  if (!is.null(when$min_site_area)) ok <- ok & s$area >= when$min_site_area
  if (!is.null(when$max_site_area)) ok <- ok & s$area < when$max_site_area
  ok
}

entitlements <- function(dwell, s, rb, prep, can_build) {
  raised <- rep(FALSE, length(dwell))
  for (e in rb$entitlements) {
    if (!identical(e$quantity, "dwellings")) next
    hit <- (is.null(e$applies_to_zones) | s$zone_key %in% e$applies_to_zones) &
      site_meets(e$when, s, prep) & can_build & dwell < e$value
    dwell[hit] <- e$value
    raised[hit] <- TRUE
  }
  list(dwellings = dwell, raised = raised)
}

# Floor area ratio, floor area and dwelling bonuses, on top of the (height
# bonus) results, reported in separate columns.
bonuses <- function(dwell, floor_area, res_area, s, pz, rb, prep, conv, min_size) {
  fa <- floor_area
  dw <- dwell
  for (b in rb$bonuses) {
    hit <- (is.null(b$applies_to_zones) | s$zone_key %in% b$applies_to_zones) & site_meets(b$when, s, prep)
    if (!any(hit) || !is.numeric(b$value)) next
    if (b$quantity %in% c("far", "floor_area")) {
      add <- if (b$quantity == "far") b$value * s$area else b$value
      new <- if (b$combine == "multiply") fa * b$value else fa + add
      if (!is.null(b$cap)) new <- pmin(new, b$cap * (if (b$quantity == "far") s$area else 1))
      # Extra floor area counts only up to what the envelope can hold above the
      # ratio cap; without the uncapped envelope this is an upper bound.
      share <- ifelse(floor_area > 0, res_area / floor_area, 0)
      fa[hit] <- new[hit]
      dw[hit] <- floor_to_dwellings(fa[hit] * share[hit], conv, min_size[hit])
    } else if (b$quantity == "dwellings") {
      new <- if (b$combine == "multiply") floor(dw * b$value) else dw + b$value
      dw[hit] <- new[hit]
    }
  }
  list(floor_area = fa, dwellings = dw)
}

# Metres of extra height each site's height bonuses give.
height_bonus_add <- function(s, rb, prep) {
  add <- rep(0, nrow(s))
  for (b in rb$bonuses) {
    if (!identical(b$quantity, "height") || !is.numeric(b$value) || identical(b$combine, "multiply")) next
    hit <- (is.null(b$applies_to_zones) | s$zone_key %in% b$applies_to_zones) & site_meets(b$when, s, prep)
    add[hit] <- add[hit] + b$value
  }
  stats::setNames(add[add > 0], s$site_id[add > 0])
}

#' @export
print.plancap_capacity <- function(x, ...) {
  s <- x$sites
  cli::cli_text("{.strong <plancap capacity>} {x$scenario}: {nrow(s)} sites, \\
                 {format(round(sum(s$floor_area)), big.mark = ',')} m2 floor area \\
                 ({format(round(sum(s$residential_floor_area)), big.mark = ',')} m2 residential), \\
                 {format(sum(s$dwellings), big.mark = ',')} dwellings \\
                 (+{format(sum(s$minor_dwellings), big.mark = ',')} minor).")
  conv <- x$conversion
  size <- conv$dwelling_size %||% round(sum(vapply(conv$unit_mix, function(u) u$size * u$share, 0)))
  cli::cli_text("{.emph Plan-enabled, gross, blank-slate capacity; dwellings at {size} m2 \\
                 and {round(100 * (conv$efficiency %||% 1))}% efficiency.}")
  p <- table(s$path, useNA = "no")
  if (length(p)) cli::cli_text("Paths: {paste(names(p), p, collapse = ', ')}.")
  bonus <- sum(s$dwellings_with_bonus) - sum(s$dwellings)
  if (bonus > 0) cli::cli_text("With bonuses: +{format(bonus, big.mark = ',')} dwellings.")
  if (!is.null(s$floor_area_with_alternatives)) {
    cli::cli_text("With alternative standards: \\
                   {format(round(sum(s$floor_area_with_alternatives)), big.mark = ',')} m2 floor area, \\
                   {format(sum(s$dwellings_with_alternatives), big.mark = ',')} dwellings.")
  }
  invisible(x)
}

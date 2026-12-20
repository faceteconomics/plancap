# Zone envelopes on the fixture rulebook: zone A is 8 m, B 11 m, no setbacks,
# default 3 m storeys, so a 15 m by 40 m lot (600 m2) builds two storeys in A
# (1,200 m2) and three in B (1,800 m2).

env_rb <- function() {
  set_conversion(fixture_rulebook(), conversion(dwelling_size = 100, efficiency = 1))
}

test_that("a test site is a lot with a road in front, two sides and a rear", {
  ts <- test_site(15, 40)
  expect_s3_class(ts, "plancap_test_site")
  site <- ts$parcels[ts$parcels$parcel_id == "SITE", ]
  expect_equal(as.numeric(sf::st_area(site)), 600)
  sc <- scenario("t", env_rb(), parcels = ts$parcels, roads = ts$roads,
                 zoning = sf::st_sf(zone = "A", geometry = sf::st_as_sfc(sf::st_bbox(sf::st_buffer(ts$roads, 50)))))
  seg <- prepare_sites(sc)$segments
  expect_setequal(seg$boundary_class[seg$site_id == "SITE"], c("road", "side", "side", "rear"))
  cn <- test_site(15, 40, corner = TRUE)
  expect_false("WEST" %in% cn$parcels$parcel_id)
  expect_identical(nrow(cn$roads), 2L)
})

test_that("zones are compared on the same lot, and changes against the base", {
  env <- zone_envelopes(env_rb(), site = test_site(15, 40), changes = list("Up 3 m" = change_height(3)))
  expect_s3_class(env, "plancap_envelopes")
  s <- env$summary
  expect_identical(levels(s$zone), c("A", "B"))
  base <- s[s$change == "Base", ]
  expect_equal(base$floor_area, c(1200, 1800))
  expect_equal(base$storeys, c(2, 3))
  expect_equal(base$coverage, c(1, 1))
  up <- s[s$change == "Up 3 m", ]
  expect_equal(up$height, c(11, 14))
  expect_equal(up$floor_area_change, c(600, 600))
  expect_true(all(c("floor_level", "ceiling_level") %in% names(env$geometry)))
  expect_output(print(env), "Up 3 m")
})

test_that("a change that cannot apply is reported, not run", {
  env <- zone_envelopes(env_rb(), zones = "A", site = test_site(15, 40),
                        changes = list(change_rule("ratios.coverage_max.value", by = 0.1),
                                       change_setback(name = "side", to = 0),
                                       "Coverage 50%" = change_rule("ratios.coverage_max.value", to = 0.5)))
  s <- env$summary
  expect_identical(s$applies, c(TRUE, FALSE, FALSE, TRUE))
  expect_equal(s$floor_area[4], 600)
  expect_error(zone_envelopes(env_rb(), zones = "Z"), "No zone")
  expect_error(zone_envelopes(env_rb(), changes = list(function(z) z)), "needs a name")
})

test_that("height changes keep the storey height, or the count, or drop it", {
  z <- list(height = list(value = 12, occupiable = 11, roof_allowance = 1, storeys = 3))
  r <- change_height(3)$fn(z)$height
  expect_equal(c(r$value, r$occupiable, r$storeys), c(15, 14, 4))
  expect_equal(change_height(3, storeys = "keep")$fn(z)$height$storeys, 3)
  expect_null(change_height(3, storeys = "drop")$fn(z)$height$storeys)
  expect_null(change_height(3)$fn(list(height = list(from_overlay = "map"))))
  sb <- list(setbacks = list(list(kind = "yard", name = "side", distance = 1, boundaries = "side"),
                             list(kind = "plane", angle_deg = 45, start_height = 3, boundaries = c("side", "rear"))))
  out <- change_setback(kind = "plane", boundaries = "rear", field = "start_height", by = 1)$fn(sb)
  expect_equal(out$setbacks[[2]]$start_height, 4)
  expect_equal(change_setback(name = "side", by = -2)$fn(sb)$setbacks[[1]]$distance, 0)
})

test_that("neighbours in another zone bring in the rules for that boundary", {
  rb <- set_rule(env_rb(), "zones.B.setbacks",
                 list(yard(5, boundaries = "side", name = "next_to_A", when = conditions(adjacent_zones = "A"),
                           source = "s")))
  same <- zone_envelopes(rb, zones = "B", site = test_site(15, 40))
  next_a <- zone_envelopes(rb, zones = "B", site = test_site(15, 40), neighbour_zone = "A")
  expect_equal(same$summary$floor_area, 1800)
  expect_equal(next_a$summary$floor_area, 5 * 40 * 3)
})

test_that("a real site rezoned to its own zone reproduces the region run", {
  town <- exampleton()
  p <- town$parcels
  sc <- scenario("Operative", rulebook_example("exampleton"), parcels = p[p$parcel_type == "land", ],
                 roads = p[p$parcel_type == "road", ], zoning = town$zoning,
                 layers = town[c("height_areas", "transit")])
  cap <- estimate_capacity(sc)
  s <- sf::st_drop_geometry(cap$sites)
  env <- zone_envelopes(sc, site_id = "P00003", zones = c("LDR", "MDR"))
  own <- s$zone_key[s$site_id == "P00003"]
  got <- env$summary[env$summary$zone == own & env$summary$change == "Base", ]
  expect_equal(got$floor_area, s$floor_area[s$site_id == "P00003"])
  expect_equal(got$dwellings, s$dwellings[s$site_id == "P00003"])
  # A height map given for one zone only.
  ml <- zone_envelopes(rulebook_example("exampleton"), zones = c("MU", "HDR"), site = test_site(18, 35),
                       zone_layers = list(MU = list(height_areas = list(max_height_m = 18))))
  expect_gt(ml$summary$floor_area[ml$summary$zone == "MU"], 0)
  expect_true(all(is.na(ml$summary$note)))
  none <- zone_envelopes(rulebook_example("exampleton"), zones = "MU", site = test_site(18, 35))
  expect_match(none$summary$note, "height_areas")
})

test_that("envelopes plot as sections, stacks and bars", {
  env <- zone_envelopes(env_rb(), site = test_site(15, 40), changes = list("Up 3 m" = change_height(3)))
  for (v in c("section", "axo", "bars")) expect_s3_class(plot_envelopes(env, v), "ggplot")
  expect_s3_class(plot_envelopes(env, section = "width", at = 10), "ggplot")
  p <- plot_envelopes(env)
  r <- ggplot2::layer_data(p, 3)
  expect_equal(range(c(r$xmin, r$xmax)), c(0, 40))
})

test_that("Auckland's alternative plane gives way to the standard beyond 20 m", {
  # capacityengine item 392, on its own fixture lot (20 m by 30 m, MHS): the
  # alternative plane within 20 m of the road, the standard plane behind it.
  env <- zone_envelopes(rulebook_example("auckland"), zones = "RES_MHS", site = test_site(20, 30),
                        variant_choice = "alternative_hirb")
  side <- 1 + (8 - 3.6) / tan(73.3 * pi / 180)
  std <- 8 - 2.5
  st <- env$stack
  expect_equal(st$envelope_area[st$storey == 2], (20 - 2 * side) * (20 - 3) + (20 - 2 * std) * (30 - std - 20),
               tolerance = 1e-6)
})

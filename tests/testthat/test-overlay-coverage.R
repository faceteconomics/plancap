# How a site partly under an overlay is treated: by the majority of it (the
# default), or as capacityengine (every overlay covering a square metre, the
# most restrictive feature). And a height surface limited by its extent.
# Fixture: P2 is zone B (11 m, three 3 m storeys, 600 m2).

cov_rb <- function() set_conversion(fixture_rulebook(), conversion(dwelling_size = 100, efficiency = 1))
cov_cap <- function(rb, layers) {
  estimate_capacity(scenario("C", rb, parcels = fixture_parcels(), roads = fixture_road(),
                             zoning = fixture_zoning(), layers = layers))
}
cov_site <- function(cap, id) sf::st_drop_geometry(cap$sites)[cap$sites$site_id == id, ]

test_that("a height overlay over part of a site: majority, or any with the lowest value", {
  hc <- sf::st_sf(h = c(11, 5), geometry = sf::st_sfc(rect(40, 0, 58, 30), rect(58, 0, 60, 30), crs = NZTM))
  rb <- add_overlay(cov_rb(), overlay("hc", "height", layer = "hc", value_field = "h", combine = "replace",
                                      source = "h"))
  expect_equal(cov_site(cov_cap(rb, list(hc = hc)), "P2")$floor_area, 1800)   # 90% at 11 m
  rb$defaults$overlay_coverage <- "any"
  expect_true(validate_rulebook(rb)$valid)
  expect_equal(cov_site(cov_cap(rb, list(hc = hc)), "P2")$floor_area, 600)    # the 5 m sliver wins
  # Less than the least area does not count.
  rb$defaults$overlay_min_area <- 100
  expect_equal(cov_site(cov_cap(rb, list(hc = hc)), "P2")$floor_area, 1800)
  rb$defaults$overlay_coverage <- "some"
  expect_false(validate_rulebook(rb)$valid)
})

test_that("a height surface applies only where its extent covers a site", {
  skip_if_not_installed("terra")
  r <- terra::rast(xmin = -10, xmax = 110, ymin = -10, ymax = 80, resolution = 5, crs = "EPSG:2193", vals = 4)
  ext <- sf::st_sf(geometry = sf::st_sfc(rect(40, 0, 60, 30), crs = NZTM))
  rb <- add_overlay(cov_rb(), overlay("vs", "height_surface", layer = "vs", surface_datum = "ground",
                                      source = "v"))
  everywhere <- cov_cap(rb, list(vs = r))
  expect_equal(cov_site(everywhere, "P1")$floor_area, 600)                    # one 3 m storey under 4 m
  expect_equal(cov_site(everywhere, "P2")$floor_area, 600)
  rb$overlays$vs$extent <- "vs_extent"
  expect_true(validate_rulebook(rb)$valid)
  within <- cov_cap(rb, list(vs = r, vs_extent = ext))
  expect_equal(cov_site(within, "P1")$floor_area, 1200)                       # zone A, two storeys
  expect_equal(cov_site(within, "P2")$floor_area, 600)
  # An empty extent layer: the surface applies nowhere.
  none <- cov_cap(rb, list(vs = r, vs_extent = ext[0, ]))
  expect_equal(cov_site(none, "P2")$floor_area, 1800)
  # Sampled over the cells touched, as capacityengine, the answer is the same here.
  rb$defaults$surface_sample <- "touched"
  expect_equal(cov_site(cov_cap(rb, list(vs = r, vs_extent = ext)), "P2")$floor_area, 600)
})

test_that("a stated storey count sets the storey height, ahead of the zone's", {
  # Zone B: 15 m in three storeys, with a stated 6 m storey height: 5 m storeys
  # (as capacityengine), so three storeys fit, not two.
  rb <- set_rule(cov_rb(), "zones.B.height", list(value = 15, storeys = 3, source = "h"))
  rb$zones$B$storey_height <- 6
  p2 <- cov_site(cov_cap(rb, list()), "P2")
  expect_identical(as.integer(p2$storeys), 3L)
  expect_equal(p2$height, 15)
})

test_that("a mapped water setback area comes off as drawn", {
  # A setback polygon over the back half of P2, no yard rule needed.
  w <- sf::st_sf(type = "setback", geometry = sf::st_sfc(rect(40, 15, 60, 30), crs = NZTM))
  cap <- estimate_capacity(scenario("W", cov_rb(), parcels = fixture_parcels(), roads = fixture_road(),
                                    zoning = fixture_zoning(), water = w))
  p2 <- cov_site(cap, "P2")
  expect_equal(p2$floor_area, 900)                    # half the site, three storeys
  expect_equal(cov_site(cap, "P4")$floor_area, 1800)
})

test_that("a precinct clears a zone rule without replacing it", {
  rb <- set_rule(cov_rb(), "zones.B.ratios.coverage_max", list(value = 0.5, source = "c"))
  ar <- sf::st_sf(name = "p", precinct_key = "p", geometry = sf::st_sfc(rect(40, 0, 60, 30), crs = NZTM))
  rb$areas$p <- list(layer = "precincts", combine = "replace", filter = list(precinct_key = "p"), source = "P",
                     parameters = list(clears = "ratios.coverage_max"))
  expect_true(validate_rulebook(rb)$valid)
  cap <- cov_cap(rb, list(precincts = ar))
  expect_equal(cov_site(cap, "P2")$floor_area, 1800)   # no coverage in the precinct
  expect_equal(cov_site(cap, "P4")$floor_area, 900)    # 50% of 600 m2, three storeys
  ch <- zone_changes(clears = "form.max_floorplate")
  expect_identical(unclass(ch)$clears, "form.max_floorplate")
  # The Excel template carries it.
  skip_if_not_installed("openxlsx2")
  f <- withr::local_tempfile(fileext = ".xlsx")
  write_rulebook(rb, f)
  expect_identical(read_rulebook(f)$areas$p$parameters$clears, "ratios.coverage_max")
})

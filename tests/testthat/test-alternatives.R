
# Alternatives beside the headline ------------------------------------------------

alt_rb <- function(choice = "strict") {
  rulebook("V") |>
    add_zone(zone("A", method = "volumetric", height = height_limit(8, source = "a"),
                  variants = list(strict = list(label = "Strict"), loose = list(label = "Loose")),
                  setbacks = list(yard(5, boundaries = "side", variant = "strict", source = "s"),
                                  yard(1, boundaries = "side", variant = "loose", source = "l"))),
             zone("B", method = "volumetric", height = height_limit(11, source = "b"))) |>
    set_conversion(conversion(dwelling_size = 100, efficiency = 1)) |>
    set_variant_choice(choice)
}
alt_sc <- function(choice = "strict") {
  scenario("V", alt_rb(choice), parcels = fixture_parcels(), roads = fixture_road(),
           zoning = fixture_zoning()[1:2, ])
}

test_that("alternatives are reported beside the headline, rebuilding only sites with a choice", {
  cap <- estimate_capacity(alt_sc(), alternatives = TRUE)
  s <- sf::st_drop_geometry(cap$sites)
  p1 <- s[s$site_id == "P1", ]
  # 20 m by 30 m, two storeys: 5 m side yards leave 10 m, 1 m yards 18 m.
  expect_equal(p1$floor_area, 2 * 10 * 30)
  expect_equal(p1$floor_area_with_alternatives, 2 * 18 * 30)
  expect_identical(c(p1$dwellings, p1$dwellings_with_alternatives), c(6L, 10L))
  # The headline is untouched, and the second figure is that of a full run.
  expect_equal(s$floor_area, estimate_capacity(alt_sc())$sites$floor_area)
  mx <- estimate_capacity(alt_sc(), variant_choice = "max")$sites
  expect_equal(s$floor_area_with_alternatives, mx$floor_area)
  expect_identical(s$dwellings_with_alternatives, mx$dwellings)
  expect_identical(cap$report$alternatives_rebuilt, sum(s$zone_key == "A"))
  b <- s[s$zone_key == "B", ]
  expect_equal(b$floor_area, b$floor_area_with_alternatives)
  expect_message(print(cap), "With alternative standards")
  z <- summarise_capacity(cap, "zone", c("floor_area", "floor_area_with_alternatives"))
  expect_equal(sum(z$floor_area_with_alternatives), sum(mx$floor_area))
})

test_that("asking for alternatives says so when there is nothing to add or none were run", {
  expect_message(cap <- estimate_capacity(alt_sc("max"), alternatives = TRUE), "most enabling")
  expect_equal(cap$sites$floor_area, cap$sites$floor_area_with_alternatives)
  expect_error(summarise_capacity(estimate_capacity(alt_sc()), measures = "dwellings_with_alternatives"),
               "alternatives = TRUE")
})

test_that("Auckland reports standard planes, with its alternatives beside them", {
  rb <- rulebook_example("auckland")
  expect_identical(rb$variant_choice, "standard")
  env <- zone_envelopes(rb, zones = "RES_THAB", site = test_site(20, 30), alternatives = TRUE)
  expect_identical(env$summary$variant, "standard")
  expect_gt(env$summary$floor_area_with_alternatives, env$summary$floor_area)
  # capacityengine item 393: storey 5 of the alternative, 60 degrees from 8 m
  # at the boundary within 20 m of the road and 2 m in from it behind.
  alt <- zone_envelopes(rb, zones = "RES_THAB", site = test_site(20, 30), variant_choice = "alternative_hirb")
  front <- 8 / tan(pi / 3)
  back <- 2 + front
  expect_equal(alt$stack$envelope_area[alt$stack$storey == 5],
               (20 - 2 * front) * (20 - 1.5) + (20 - 2 * back) * (30 - back - 20), tolerance = 1e-6)
})

# A standard test site

A rectangular lot fronting a road, with lots of the same size on either
side and one lot behind, so its boundaries classify as one road
frontage, two sides and a rear. Use it with
[`zone_envelopes()`](https://faceteconomics.github.io/plancap/reference/zone_envelopes.md)
to compare zones on like terms. The lot is drawn about the origin with
the road to the south, so the rear boundary faces north (which matters
only for rules that depend on orientation).

## Usage

``` r
test_site(
  width = 15,
  depth = 40,
  road_width = 20,
  corner = FALSE,
  crs = "EPSG:3857"
)
```

## Arguments

- width:

  Frontage width (m).

- depth:

  Depth from the road (m).

- road_width:

  Width of the road in front (m).

- corner:

  If `TRUE`, a second road runs along the west side, making a corner
  site.

- crs:

  A projected coordinate reference system in metres. The default
  (`EPSG:3857`) is true to scale at the origin.

## Value

A list of class `plancap_test_site`: `parcels` (the lot, with id
`"SITE"`, and its neighbours), `roads`, and the dimensions.

## Examples

``` r
test_site(15, 40)
#> plancap test site: 15 m by 40 m (600 m²), 20 m road
test_site(20, 30, corner = TRUE)
#> plancap test site: 20 m by 30 m (600 m²), 20 m road, corner site
```

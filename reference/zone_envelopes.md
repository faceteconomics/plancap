# Compare zones' building envelopes, and what rule changes do to them

Builds the envelope each zone's rules allow on one site, with the same
engine and rulebook as a region-wide run, so zones can be compared on
like terms and the effect of a marginal change (3 m more height, a
smaller yard, a steeper plane) read storey by storey.

## Usage

``` r
zone_envelopes(
  x,
  zones = NULL,
  site = test_site(),
  site_id = NULL,
  changes = list(),
  neighbour_zone = NULL,
  layers = list(),
  zone_layers = list(),
  context = 150,
  ...
)
```

## Arguments

- x:

  A rulebook (with a test site) or a
  [`scenario()`](https://faceteconomics.github.io/plancap/reference/scenario.md)
  (with `site_id`).

- zones:

  Zone keys to compare. Default: for a rulebook, every zone that builds
  (not method `"none"`); for a scenario, the site's own zone.

- site:

  A
  [`test_site()`](https://faceteconomics.github.io/plancap/reference/test_site.md),
  for a rulebook.

- site_id:

  For a scenario, the site to use.

- changes:

  A named list of rule changes
  ([`change_height()`](https://faceteconomics.github.io/plancap/reference/rule_changes.md),
  [`change_rule()`](https://faceteconomics.github.io/plancap/reference/rule_changes.md),
  [`change_setback()`](https://faceteconomics.github.io/plancap/reference/rule_changes.md)
  or functions of the zone's rules), each applied to every zone in turn.
  The rules as they stand are always included first, as `"Base"`.

- neighbour_zone:

  For a test site: the zone of the lots around it. Default the same zone
  as the site.

- layers:

  For a test site: overlay layers, by the layer names the rulebook's
  overlays read. Each is an sf layer, or a list of attribute values for
  a layer covering the whole test area, such as
  `list(height_variation_control = list(TYPE = "8"))` for a zone whose
  height comes from a height control map. A zone whose height comes from
  an overlay with no layer given builds nothing, and is flagged. Layers
  here apply to every zone compared.

- zone_layers:

  For a test site: layers for particular zones only, as a list by zone
  key of lists like `layers`, such as
  `list(BUS_TOWN_CENTRE = list(height_variation_control = list(TYPE = "8")))`,
  so a height map given for one zone does not apply to the others.

- context:

  For a scenario: the distance (m) around the site within which other
  parcels and roads are kept.

- ...:

  Passed to
  [`estimate_capacity()`](https://faceteconomics.github.io/plancap/reference/estimate_capacity.md),
  such as `variant_choice`, or `alternatives = TRUE` to report the
  figures with alternative standards beside them.

## Value

An object of class `plancap_envelopes`: `summary` (a row per zone and
change: height, storeys, floor area, ground footprint, coverage, floor
area ratio, dwellings, what limits the envelope, and the change from
`"Base"`), `stack` (a row per storey), `geometry` (each storey's
envelope footprint, before site-wide caps such as coverage), and `site`
and `segments` (the site and its classified boundaries).

## Details

The site is either a standard lot from
[`test_site()`](https://faceteconomics.github.io/plancap/reference/test_site.md),
with its neighbours in the same zone (or in `neighbour_zone`, to see the
rules that apply next to another zone), or a real site of a
[`scenario()`](https://faceteconomics.github.io/plancap/reference/scenario.md),
rezoned in turn to each zone with its real neighbours, roads, overlays
and terrain around it (overlays still apply there, so a zone change may
not show where an overlay's height governs).

## See also

[`plot_envelopes()`](https://faceteconomics.github.io/plancap/reference/plot_envelopes.md)

## Examples

``` r
rb <- rulebook_example("exampleton")
env <- zone_envelopes(rb, site = test_site(15, 40),
                      changes = list("Height +3 m" = change_height(3)))
env
#> plancap envelopes: 6 zones on a 15 m by 40 m test site (600 m²); changes:
#> Height +3 m
#>  zone change      height storeys floor_area coverage far  dwellings
#>  LDR  Base        8.0 m   2      332 m²     35%      0.55  1       
#>  LDR  Height +3 m 7.3 m   2      376 m²     35%      0.63  1       
#>  MDR  Base        11.0 m  3      900 m²     50%      1.50  9       
#>  MDR  Height +3 m 14.0 m  4      1,177 m²   50%      1.96 12       
#>  HDR  Base        18.3 m  5      1,340 m²   60%      2.23 14       
#>  HDR  Height +3 m 17.9 m  5      1,377 m²   60%      2.29 14       
#>  MU   Base        0.0 m   0      0 m²       0%       0.00  0       
#>  MU   Height +3 m n/a    NA      n/a                      NA       
#>  TC   Base        0.0 m   0      0 m²       0%       0.00  0       
#>  TC   Height +3 m n/a    NA      n/a                      NA       
#>  IND  Base        15.0 m  3      1,440 m²   80%      2.40  0       
#>  IND  Height +3 m 18.0 m  4      1,920 m²   80%      3.20  0       
#>  limited_by     floor_area_change
#>  coverage                        
#>  coverage       +44 m²           
#>  coverage                        
#>  coverage       +277 m²          
#>  geometry                        
#>  geometry       +37 m²           
#>                                  
#>  not applicable                  
#>                                  
#>  not applicable                  
#>  coverage                        
#>  coverage       +480 m²          
#> ℹ MU: height comes from overlay 'centre_heights': give layer 'height_areas' in `layers`
#> ℹ TC: height comes from overlay 'centre_heights': give layer 'height_areas' in `layers`
plot_envelopes(env)
```

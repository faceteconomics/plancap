# Comparing zones' building envelopes

A region total says how much capacity a plan enables. It does not show
what a zone lets someone build on one lot, or what happens to that
building if a rule moves a little.
[`zone_envelopes()`](https://faceteconomics.github.io/plancap/reference/zone_envelopes.md)
answers both. It builds the envelope each zone’s rules allow on one
site, with the same engine and rulebook as a region-wide run, and
applies marginal changes such as 3 m more height or a smaller yard to
each zone in turn.

``` r

library(plancap)
#> 
#> Attaching package: 'plancap'
#> The following object is masked from 'package:stats':
#> 
#>     density
rb <- rulebook_example("exampleton")
```

## Zones on a standard lot

[`test_site()`](https://faceteconomics.github.io/plancap/reference/test_site.md)
is a rectangular lot fronting a road, with lots of the same size beside
and behind it, so every zone is compared on the same land:

``` r

lot <- test_site(width = 18, depth = 35)
env <- zone_envelopes(rb, zones = c("LDR", "MDR", "HDR"), site = lot)
env
#> plancap envelopes: 3 zones on a 18 m by 35 m test site (630 m²)
#>  zone change height storeys floor_area coverage far  dwellings limited_by
#>  LDR  Base   8.0 m  2       399 m²     35%      0.63  1        coverage  
#>  MDR  Base   11.0 m 3       945 m²     50%      1.50 10        coverage  
#>  HDR  Base   22.0 m 6       1,629 m²   60%      2.59 17        coverage
```

The table gives each zone’s height, storeys, floor area (after site-wide
caps such as coverage), coverage, floor area ratio, dwellings, and the
rule that limits the envelope most often. A section through the middle
of the lot, from the road to the rear, shows the shape:

``` r

plot_envelopes(env)
```

![](zone-envelopes_files/figure-html/unnamed-chunk-3-1.png)

A section across the lot shows the side yards and planes. `at` moves the
cut, here to 5 m from the road:

``` r

plot_envelopes(env, section = "width", at = 5)
```

![](zone-envelopes_files/figure-html/unnamed-chunk-4-1.png)

The surrounding lots are in the same zone. `neighbour_zone` puts them in
another one, to show the rules that apply next to a different zone (such
as a recession plane that applies only next to a lower-density zone).

## Marginal changes

`changes` takes a named list of rule changes, each applied to every
zone:

- [`change_height()`](https://faceteconomics.github.io/plancap/reference/rule_changes.md)
  moves the height limit (the total and the occupiable height together;
  a stated storey count keeps its storey height);
- [`change_rule()`](https://faceteconomics.github.io/plancap/reference/rule_changes.md)
  sets or shifts any value by its path in the zone;
- [`change_setback()`](https://faceteconomics.github.io/plancap/reference/rule_changes.md)
  changes yards or planes chosen by name, kind or boundary.

``` r

env2 <- zone_envelopes(rb, zones = c("LDR", "MDR", "HDR"), site = lot,
                       changes = list("Height +3 m" = change_height(3),
                                      "Side yards 0 m" = change_setback(kind = "yard", boundaries = "side", to = 0),
                                      "Coverage 60%" = change_rule("ratios.coverage_max.value", to = 0.6)))
env2$summary[, c("zone", "change", "height", "storeys", "floor_area", "floor_area_change",
                 "envelope_binding")]
#>    zone         change    height storeys floor_area floor_area_change
#> 1   LDR           Base  8.000000       2   399.0000           0.00000
#> 2   LDR    Height +3 m  7.333333       2   438.5556          39.55556
#> 3   LDR Side yards 0 m  8.000000       2   399.0000           0.00000
#> 4   LDR   Coverage 60%  8.000000       2   556.5000         157.50000
#> 5   MDR           Base 11.000000       3   945.0000           0.00000
#> 6   MDR    Height +3 m 14.000000       4  1260.0000         315.00000
#> 7   MDR Side yards 0 m 11.000000       3   945.0000           0.00000
#> 8   MDR   Coverage 60% 11.000000       3  1134.0000         189.00000
#> 9   HDR           Base 22.000000       6  1629.4525           0.00000
#> 10  HDR    Height +3 m 21.428571       6  1674.7277          45.27523
#> 11  HDR Side yards 0 m        NA      NA         NA                NA
#> 12  HDR   Coverage 60% 22.000000       6  1629.4525           0.00000
#>    envelope_binding
#> 1          coverage
#> 2          coverage
#> 3          coverage
#> 4          coverage
#> 5          coverage
#> 6          coverage
#> 7          coverage
#> 8          coverage
#> 9          coverage
#> 10         coverage
#> 11             <NA>
#> 12         coverage
```

In each change’s panel the base envelope is grey and the change is in
colour, so what it adds shows at once. A change can add height that the
planes then take away, or none at all where coverage already limits the
floor area:

``` r

plot_envelopes(env2)
```

![](zone-envelopes_files/figure-html/unnamed-chunk-6-1.png)

``` r

plot_envelopes(env2, "bars")
```

![](zone-envelopes_files/figure-html/unnamed-chunk-6-2.png)

## Zones that take their height from a map

Exampleton’s centre zones take their height from the centre height map,
so a test lot needs that map too. `zone_layers` gives a layer to one
zone only (a list of attribute values covers the whole test area), so
the map does not change the other zones:

``` r

env3 <- zone_envelopes(rb, zones = c("HDR", "MU", "TC"), site = lot,
                       zone_layers = list(MU = list(height_areas = list(max_height_m = 18)),
                                          TC = list(height_areas = list(max_height_m = 27))))
env3
#> plancap envelopes: 3 zones on a 18 m by 35 m test site (630 m²)
#>  zone change height storeys floor_area coverage far  dwellings limited_by
#>  HDR  Base   22.0 m 6       1,629 m²   60%      2.59 17        coverage  
#>  MU   Base   11.5 m 3       1,890 m²   100%     3.00 10        geometry  
#>  TC   Base   15.0 m 4       2,520 m²   100%     4.00 13        geometry
```

``` r

plot_envelopes(env3, "axo")
```

![](zone-envelopes_files/figure-html/unnamed-chunk-8-1.png)

## A real site

Given a scenario and a site, the site is rezoned to each zone in turn,
with its real neighbours, roads, overlays and terrain around it. The
site’s own zone reproduces the region run exactly:

``` r

town <- exampleton()
p <- town$parcels
sc <- scenario("Operative", rb, parcels = p[p$parcel_type == "land", ],
               roads = p[p$parcel_type == "road", ], zoning = town$zoning,
               layers = town[c("height_areas", "transit")])
real <- zone_envelopes(sc, site_id = "P00003", zones = c("LDR", "MDR", "HDR"),
                       changes = list("Height +3 m" = change_height(3)))
real
#> plancap envelopes: 3 zones on site P00003; changes: Height +3 m
#>  zone change      height storeys floor_area coverage far  dwellings limited_by
#>  LDR  Base        8.0 m  2       457 m²     35%      0.59  1        coverage  
#>  LDR  Height +3 m 7.3 m  2       515 m²     35%      0.66  1        coverage  
#>  MDR  Base        11.0 m 3       1,167 m²   50%      1.50 12        coverage  
#>  MDR  Height +3 m 14.0 m 4       1,502 m²   50%      1.93 16        coverage  
#>  HDR  Base        14.7 m 4       1,316 m²   60%      1.69 14        coverage  
#>  HDR  Height +3 m 14.3 m 4       1,374 m²   60%      1.77 14        coverage  
#>  floor_area_change
#>                   
#>  +58 m²           
#>                   
#>  +335 m²          
#>                   
#>  +57 m²
```

``` r

plot_envelopes(real, at = 4)
```

![](zone-envelopes_files/figure-html/unnamed-chunk-10-1.png)

Overlays still apply on a real site, so a zone’s height change shows
only where the zone’s own height governs.

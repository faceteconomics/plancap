# Plot zones' building envelopes

Draws the envelopes from
[`zone_envelopes()`](https://faceteconomics.github.io/plancap/reference/zone_envelopes.md),
one panel per zone (and per change, where changes were given):

## Usage

``` r
plot_envelopes(
  x,
  view = c("section", "axo", "bars"),
  section = c("depth", "width"),
  at = NULL,
  measure = "floor_area",
  mode = "light"
)
```

## Arguments

- x:

  A result of
  [`zone_envelopes()`](https://faceteconomics.github.io/plancap/reference/zone_envelopes.md).

- view:

  `"section"`, `"axo"` or `"bars"`.

- section:

  For a section, `"depth"` or `"width"`.

- at:

  For a section, where it is cut: the distance (m) from the side
  boundary for a depth section, from the road frontage for a width
  section. Default the middle of the site.

- measure:

  For bars: `"floor_area"`, `"dwellings"`, `"height"`, `"far"` or
  `"coverage"`.

- mode:

  `"light"` or `"dark"`.

## Value

A ggplot object.

## Details

- `"section"`: a cross-section through the middle of the site, from the
  road to the rear (`section = "depth"`) or from side to side
  (`"width"`), each storey drawn at its floor level over the part of the
  section its envelope covers. In a change's panel the base envelope is
  drawn in grey, so what the change adds shows in colour.

- `"axo"`: each storey's envelope footprint stacked at its height.

- `"bars"`: a measure by zone, one bar for each change.

Sections and stacks show the envelope: the space every setback, plane
and height limit leaves. Site-wide caps such as coverage or a floor area
ratio limit the floor area within it without changing its shape; the
panel labels give the floor area after them.

## Examples

``` r
rb <- rulebook_example("exampleton")
env <- zone_envelopes(rb, zones = c("LDR", "MDR", "HDR"),
                      changes = list("Height +3 m" = change_height(3)))
plot_envelopes(env)

plot_envelopes(env, "axo")

plot_envelopes(env, "bars")
```

# Marginal changes to a zone's rules

Changes for
[`zone_envelopes()`](https://faceteconomics.github.io/plancap/reference/zone_envelopes.md)
to apply to each zone it compares, such as 3 m more height or a smaller
side yard. Each is applied to the zone's own rules only; a zone the
change cannot apply to (no such rule, or a height that comes from an
overlay) is reported as not applicable.

## Usage

``` r
change_height(by, storeys = c("round", "keep", "drop"), label = NULL)

change_rule(path, by = NULL, to = NULL, label = NULL)

change_setback(
  name = NULL,
  kind = NULL,
  boundaries = NULL,
  field = "distance",
  by = NULL,
  to = NULL,
  label = NULL
)
```

## Arguments

- by:

  Amount to add (negative to subtract).

- storeys:

  How a stated storey count follows a height change: `"round"`, `"keep"`
  or `"drop"`.

- label:

  Label for the change; a default is made from the arguments.

- path:

  Path of the value within the zone.

- to:

  Value to set, in place of `by`.

- name:

  Setback name(s), such as `"side"`.

- kind:

  Setback kind: `"yard"`, `"plane"`, `"upper_level"` or
  `"proportional"`.

- boundaries:

  Boundary classes the setback must apply to (any of).

- field:

  The setback field to change.

## Value

An object of class `plancap_rule_change`.

## Details

- `change_height()` raises (or lowers) the height limit by `by` metres:
  the total and the occupiable height together, the roof allowance as it
  is. A zone that states a storey count keeps its storey height
  (`storeys = "round"`: the new occupiable height divided into as many
  storeys of the old height as fit, rounded), keeps the count (`"keep"`:
  taller storeys) or drops it (`"drop"`: storeys of the default height).

- `change_rule()` sets or shifts any value in the zone by its path
  within the zone, as for
  [`set_rule()`](https://faceteconomics.github.io/plancap/reference/set_rule.md):
  `"ratios.coverage_max.value"`, `"density.site_area_per_dwelling"`,
  `"setbacks[2].distance"`.

- `change_setback()` changes setbacks chosen by name (as a yard's
  `name`) or by kind and boundaries, such as every plane on side and
  rear boundaries: `field` is `"distance"` for yards, `"start_height"`
  or `"angle_deg"` for planes.

- A function of the zone's rules (a list) returning the changed rules
  may be given in place of any of these.

## Examples

``` r
change_height(3)
#> plancap rule change: Height +3 m
change_rule("ratios.coverage_max.value", to = 0.6)
#> plancap rule change: ratios.coverage_max.value = 0.6
change_setback(name = "side", to = 0)
#> plancap rule change: side distance = 0
change_setback(kind = "plane", boundaries = "side", field = "start_height", by = 1)
#> plancap rule change: plane (side) start_height +1
```

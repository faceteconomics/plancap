# Stage 4 gate: plancap against capacityengine on one Auckland tile

Tile `t_011_011` of capacityengine's operative region run: 2,680 sites, nine
zones (Single House, MHS, MHU, THAB, Neighbourhood, Local and Town Centre,
Mixed Use, Light Industry), the Devonport Peninsula precinct, the Height
Variation Control, height and building sensitive areas, special character,
coastal water. Run 21 November 2026.

## How

1. `export_ce_tile.R` (run in the capacityengine folder) saves the tile's own
   sites (with each zone-split piece's parent), road parcels, zoning,
   overlay layers, precincts, water, ground levels and height surface
   rasters; the context capacityengine reads within 150 m (easement areas,
   the other primary parcels, building outlines, named road sections, and
   the region's sites as the front yard's neighbours); and capacityengine's
   results for the tile in four runs (below), plus the published rows.
2. `compare_tile.R [tile] [mode]` (run in plancap) runs `estimate_capacity()`
   on those inputs with the converted Auckland rulebook and compares site by
   site.
3. `debug_sites_ce.R` and `debug_sites_pc.R` print one site's storeys and
   setbacks in each engine (`TERRAIN=1` for terrain).

## Result: exact in every mode

| mode | capacityengine run | floor area | dwellings | sites exact (floor area, dwellings) |
|---|---|---|---|---|
| `nofront` | flat ground, no measured front yard | 1,670,543 m2 | 6,221 | 2,680, 2,680 |
| `flat` | flat ground, measured front yard | 1,654,391 m2 | 6,214 | 2,680, 2,680 |
| `terrain` | stepped terrain and height surfaces, no measured front yard | 1,661,340 m2 | 6,185 | 2,680, 2,680 |
| `full` | terrain, surfaces and the measured front yard (the published settings) | 1,645,691 m2 | 6,178 | 2,680, 2,680 |

plancap's totals equal capacityengine's in each mode, and every site matches
floor area to 0.01 m2 and dwellings exactly. A run takes 36 s flat and 50 s
with terrain and surfaces.

## Stage 6: operative against PC120

`export_ce_pc120.R` (in capacityengine) writes capacityengine's PC120
residential bundle with its `extends:` merged, and the tile under PC120's
zone map with capacityengine's result; `convert_capacityengine.R
../capacityengine pc120` converts the bundle into `data-raw/cache` (test
only, not shipped); `compare_pc120.R` runs both scenarios with
`run_scenarios()` and `compare_scenarios()` (terrain, surfaces and the
measured front yard on) and checks the change landholding by landholding.

| | capacityengine | plancap |
|---|---|---|
| Floor area, operative to PC120 | 1,645,691 to 1,720,783 m2 (+75,092) | the same |
| Dwellings | 6,178 to 6,565 (+387) | the same |
| Landholdings whose change matches | | 2,668 of 2,668 |

Drivers (sequential): rules +65,061 m2, zoning +10,383 m2, parcels -352 m2
(capacityengine's zone-split pieces differ between the two maps). Every view
of the comparison reconciles (`check_comparison()`).

Found and fixed on the way: a side or rear boundary is cut where it crosses
a frontage-distance trigger, so PC120's planes within and beyond 21.5 m (and
MHU's within and beyond 20 m) each take their part (capacityengine item
321), for the standards being built only; the converter now carries
`applies_to_rear_sites: true` as "rear sites only" (it had applied PC120's
rear-site plane to every site); zone transitions divide by the overlaps
where a site's overlaps exceed its area.

## Whole councils (27 November 2026)

Every tile of the three councils, against capacityengine's published region
runs (18 November 2026; a fresh run of five tiles reproduced them exactly):

1. `export_ce_region.R <council>` (in capacityengine) saves each tile's
   inputs and published rows to `data-raw/cache/region/<council>/`;
2. `run_region.ps1 -Council <council> -Workers 3 -Run <name>` runs
   `run_region.R` in several workers (each waits while free memory is under
   `-MinFreeGB`; three or four workers on 32 GB) and `summarise_region.R`;
3. `region_report.R auckland=run5 christchurch=run4 wellington=run3` puts
   them side by side.

| | Auckland | Christchurch | Wellington |
|---|---|---|---|
| Sites | 399,892 | 154,202 | 59,038 |
| Sites matching floor area to 0.01 m2 | 99.83% | 99.44% | 99.94% |
| Floor area | -0.024% | -0.351% (+0.008% like-for-like) | +0.000% |
| Dwellings (after precinct totals) | -0.047% | -0.435% (+0.016% like-for-like) | -0.000% |
| plancap compute | 118 min | 37 min | 17 min |

What remains:

- **Christchurch City Centre**: capacityengine does not read
  `max_tower_floorplate_m2` (CDP 15.11.2.16, 1,200 m2 a floor), so it builds
  full floorplates to 68 m; plancap applies it. Without it ("like-for-like")
  the two agree.
- **Auckland minor dwellings** (-7,481): on large Single House sites
  capacityengine counts a minor dwelling per potential lot even where the
  access width limits the dwellings (0 to 5 dwellings, 10 to 16 minor
  dwellings); plancap counts one per dwelling.
- **Precinct totals across tiles**: plancap applies a precinct's dwelling
  total within each tile; Omaha South crosses two.

Found and fixed on the way (plancap): incremental signatures held row
positions; overlays over part of a site (`overlay_coverage = "any"`);
surfaces sampled over touched cells and only within their extent
(Wellington's viewshafts share one raster); GEOS memory on large polygons;
mapped water setback areas; storey height from a stated storey count;
precinct `clears` (capacityengine's null overrides); ground for zone-split
pieces; precinct totals in whole dwellings.

## What the gate found and fixed in plancap

Stage 4, part 3 (flat ground):

1. A zone's storey height where it states no storey count: occupiable height
   divided into as many default-height storeys as fit (20 m: six of 3.33 m).
2. Zone families conditional on the contiguous area of the land across the
   boundary (`zone_family(min_area, max_area)`): capacityengine's
   `OPEN_SPACE_UNDER_2000` and `OPEN_SPACE_OVER_2000_WIDE`.
3. A site with no measurable access is not capped by the access width table,
   and is flagged (capacityengine item 260).
4. Large sites count by the CfGS divisor where the region run does.
5. Precinct names carry their sub-precinct; a site under a precinct and its
   sub-precinct counts once.

Part 4 (terrain): stepped terrain, boundary runs and ground planes; ground
levels supplied as tables; height surfaces need ground levels because they
are absolute elevations (a maunga viewshaft at 18.5 m over ground at 28.2 m
leaves only its 9 m floor height).

Part 5:

6. The 17 irregular special character lots that differed were not a
   classification difference: capacityengine gives a rear site's side
   boundaries the rear yard (AUP J1, item 319: 1.2 m side against 3 m rear in
   Special Character). Now the morphology setting `rear_site_sides_as_rear`,
   on in the converted rulebooks; boundary runs and the shape factor still
   read those boundaries as sides, as capacityengine does.
7. The measured front yard needs capacityengine's neighbours: its region
   sites, not every primary parcel. With all parcels a reserve or school
   whose building stands 350 m back became a "dwelling on an adjacent site"
   (`scenario(neighbours = )`).
8. Access width: measured from easements and access lots (item 259), and
   shared by the pieces of one landholding (`scenario(landholding = )`).
9. The shape factor measured water yards from the boundary as well as from
   the water; now from the water only, as the envelope does.
10. Ground tables are matched by segment midpoint: a zone-split piece's
    boundary starts at a different vertex in the two engines.
11. Height surface banding for all partly covered sites in one pass: the
    terrain run fell from 158 s to 50 s.

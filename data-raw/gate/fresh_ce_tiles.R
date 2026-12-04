# Region comparison: re-run capacityengine's current code on some tiles and
# compare with its published rows, to tell plancap's differences from a stale
# published run. Run FROM THE capacityengine FOLDER:
#   Rscript ../plancap/data-raw/gate/fresh_ce_tiles.R <council> <tile> [tile ...]
# Writes ../plancap/data-raw/cache/region/<council>/ce_fresh_<tile>.csv.
suppressPackageStartupMessages(devtools::load_all(quiet = TRUE))
a <- commandArgs(trailingOnly = TRUE)
council <- a[1]
scen <- scenario_config("operative", council = council)
ctx <- region_context(scen)
pub <- as.data.frame(arrow::read_parquet(file.path(scen$outputs %||% "outputs", "region_sites.parquet")))
for (tile in a[-1]) {
  r <- suppressWarnings(run_region_tile(tile, ctx))$sites
  p <- pub[pub$tile_id == tile, ]
  m <- merge(data.frame(site_id = r$site_id, fresh_floor = r$floorspace_m2, fresh_dw = r$dwellings,
                        fresh_height = r$height_total_m),
             data.frame(site_id = p$site_id, pub_floor = p$floorspace_m2, pub_dw = p$dwellings,
                        pub_height = p$height_total_m), by = "site_id", all = TRUE)
  utils::write.csv(m, file.path("../plancap/data-raw/cache/region", council, paste0("ce_fresh_", tile, ".csv")),
                   row.names = FALSE)
  d <- abs(m$fresh_floor - m$pub_floor) > 0.01
  cat(sprintf("%s: %d sites, fresh %.0f vs published %.0f m2; %d sites differ\n", tile, nrow(m),
              sum(m$fresh_floor, na.rm = TRUE), sum(m$pub_floor, na.rm = TRUE), sum(d, na.rm = TRUE)))
}

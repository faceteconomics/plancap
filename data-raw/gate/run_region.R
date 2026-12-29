# Region comparison, plancap side: run plancap on every exported tile of a
# council (export_ce_region.R) with the converted rulebook, and compare site
# by site with capacityengine's published region run (terrain, height
# surfaces and the measured front yard on, as published).
#
# Run from the plancap folder:
#   Rscript data-raw/gate/run_region.R <council> [worker] [workers]
#
# Tiles are dealt to workers round robin by size, so several processes can
# share a council: worker 1 of 6, 2 of 6, ... Each tile writes
# data-raw/cache/region/<council>/pc_<tile>.csv (one row per capacityengine
# site) and is skipped if that file exists. summarise_region.R reads them.

suppressPackageStartupMessages(devtools::load_all(quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
council <- if (length(args)) args[1] else "auckland"
worker <- if (length(args) > 1) as.integer(args[2]) else 1L
workers <- if (length(args) > 2) as.integer(args[3]) else 1L
dir <- file.path("data-raw/cache/region", council)
# Results go to a run folder (PLANCAP_RUN, default "run"), so a re-run after
# an engine change starts clean.
res_dir <- file.path(dir, Sys.getenv("PLANCAP_RUN", "run"))
dir.create(res_dir, showWarnings = FALSE)
# The rulebook is the council's, unless PLANCAP_RULEBOOK names another (for a
# test folder holding a copy of some tiles).
rb_name <- Sys.getenv("PLANCAP_RULEBOOK", council)
rb <- if (file.exists(rb_name)) read_rulebook(rb_name) else rulebook_example(rb_name)
# Wait while memory is short, so workers sharing the machine do not run it
# out (a tile can take several GB).
free_gb <- function() {
  x <- tryCatch(system2("powershell", c("-NoProfile", "-Command",
    shQuote("(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory")), stdout = TRUE), error = function(e) NA)
  as.numeric(x[length(x)]) / 1024^2
}
# PLANCAP_ALTERNATIVES=1 also reports capacity with the alternative standards
# (Auckland's alternative recession planes), as alt_floor and alt_dw.
alternatives <- identical(Sys.getenv("PLANCAP_ALTERNATIVES"), "1")
min_free <- as.numeric(Sys.getenv("PLANCAP_MIN_FREE_GB", "6"))

files <- list.files(dir, "^t_[0-9_]+\\.rds$", full.names = TRUE)
files <- files[order(-file.size(files))]
mine <- files[(seq_along(files) - 1) %% workers + 1 == worker]

for (f in mine) {
  tile <- sub("\\.rds$", "", basename(f))
  out <- file.path(res_dir, paste0("pc_", tile, ".csv"))
  if (file.exists(out)) next
  while (isTRUE(free_gb() < min_free)) Sys.sleep(30)
  g <- readRDS(f)
  ce <- g$ce_published
  parcels <- g$sites
  names(parcels)[names(parcels) == "site_id"] <- "parcel_id"
  for (nm in names(g$surface_files)) g$layers[[nm]] <- terra::rast(file.path(dir, g$surface_files[[nm]]))
  parcels$landholding <- parcels$site_id_parent %||% parcels$parcel_id
  t0 <- Sys.time()
  res <- tryCatch({
    sc <- scenario(paste(council, tile), rb, parcels = parcels[, c("parcel_id", "landholding")], roads = g$roads,
                   zoning = g$zoning, layers = g$layers, water = g$water, ground = g$ground,
                   easements = g$easements, other_parcels = g$other_parcels, buildings = g$buildings,
                   streets = g$streets, street_field = "full_road_name", neighbours = g$neighbours,
                   landholding = "landholding")
    cap <- suppressWarnings(estimate_capacity(sc, variant_choice = "standard",
                                              alternatives = alternatives))
    chk <- check_capacity(cap)
    list(cap = cap, chk = chk)
  }, error = function(e) e)
  secs <- as.numeric(Sys.time() - t0, units = "secs")
  if (inherits(res, "error")) {
    writeLines(conditionMessage(res), file.path(res_dir, paste0("err_", tile, ".txt")))
    cat(sprintf("%s ERROR %s\n", tile, conditionMessage(res)))
    next
  }
  # A tile that failed on an earlier pass and now runs loses its error file.
  unlink(file.path(res_dir, paste0("err_", tile, ".txt")))
  pc <- sf::st_drop_geometry(res$cap$sites)
  pc$ce_id <- pc$parent_id
  agg <- stats::aggregate(cbind(floor_area, residential_floor_area, dwellings, minor_dwellings) ~ ce_id,
                          data = pc, FUN = sum)
  if (alternatives) {
    alt <- stats::aggregate(cbind(alt_floor = floor_area_with_alternatives, alt_dw = dwellings_with_alternatives) ~ ce_id,
                            data = pc, FUN = sum)
    agg <- merge(agg, alt, by = "ce_id", all.x = TRUE)
  }
  info <- pc[!duplicated(pc$ce_id), c("ce_id", "path", "storeys", "envelope_binding", "dwelling_binding", "flag")]
  m <- merge(data.frame(site_id = ce$site_id, zone_key = ce$zone_key, area = ce$site_area_m2,
                        ce_floor = ce$floorspace_m2, ce_res = ce$residential_m2, ce_dw = ce$dwellings,
                        ce_minor = ce$minor_dwellings, ce_path = ce$yield_path, ce_storeys = ce$storeys_effective,
                        ce_precinct = ce$precinct, stringsAsFactors = FALSE),
             agg, by.x = "site_id", by.y = "ce_id", all = TRUE)
  m <- merge(m, info, by.x = "site_id", by.y = "ce_id", all.x = TRUE)
  m$tile <- tile
  m$secs <- secs
  m$checks_failing <- sum(res$chk$status %in% "fail")
  m$checks_failed <- paste(res$chk$check[res$chk$status %in% "fail"], collapse = "; ")
  utils::write.csv(m, out, row.names = FALSE)
  cat(sprintf("%s %d sites %.0f s; floor %+.3f%%, dwellings %+d\n", tile, nrow(ce), secs,
              100 * (sum(m$floor_area, na.rm = TRUE) / max(1, sum(m$ce_floor, na.rm = TRUE)) - 1),
              sum(m$dwellings, na.rm = TRUE) - sum(m$ce_dw, na.rm = TRUE)))
}

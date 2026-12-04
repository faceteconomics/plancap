# Region comparison, capacityengine side: export every tile's inputs and the
# published region run's rows for it, so plancap can be run over a whole
# council on identical inputs (export_ce_tile.R does one tile and also re-runs
# capacityengine four ways; this exports inputs only).
#
# Run FROM THE capacityengine FOLDER (its renv library):
#   Rscript ../plancap/data-raw/gate/export_ce_region.R <council> [tile_id ...]
#
# council: auckland, christchurch or wellington. Writes
# ../plancap/data-raw/cache/region/<council>/<tile>.rds and the tile's height
# surface rasters beside it (git-ignored: LINZ and council data). Tiles
# already exported are skipped.

suppressPackageStartupMessages(devtools::load_all(quiet = TRUE))
args <- commandArgs(trailingOnly = TRUE)
council <- if (length(args)) args[1] else "auckland"
scen <- scenario_config("operative", council = council)
ctx <- region_context(scen)
cache <- scen$overlay_cache %||% "data/cache/region"
out_dir <- file.path("../plancap/data-raw/cache/region", council)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

pub_file <- file.path(scen$outputs %||% "outputs", "region_sites.parquet")
published <- as.data.frame(arrow::read_parquet(pub_file))
cli::cli_inform("{council}: published {pub_file} ({format(file.mtime(pub_file))}), {nrow(published)} rows")
tiles <- if (length(args) > 1) args[-1] else sort(unique(published$tile_id))

zf <- scen$zoning
zoning_all <- load_council_layer(zf$path, layer = zf$layer, key = zf$cache_key, cache_dir = cache,
                                 version_field = zf$version_field %||% "VERSIONSTATUS",
                                 version_keep = unlist(zf$version_keep %||% 4)) |>
  apply_alias_map(ctx$bundle, label_field = zf$label_field %||% "ZONE")
zoning_all <- zoning_all[, c("zone_label", "zone_key")]
names(zoning_all)[1] <- "zone"

norm <- function(x) gsub("^_|_$", "", gsub("[^a-z0-9]+", "_", tolower(x)))
pr_all <- NULL
if (!is.null(ctx$precincts)) {
  pr_all <- ctx$precincts
  if ("VERSIONSTATUS" %in% names(pr_all)) pr_all <- pr_all[as.character(pr_all$VERSIONSTATUS) %in% "4", ]
  nm <- sub("[\r\n].*$", "", as.character(pr_all$PRECINCT_NAME))
  nm <- trimws(gsub("\\s*\\[[^]]*\\]", "", nm, perl = TRUE))
  is_sub <- grepl("sub[- ]precinct", nm, ignore.case = TRUE)
  base <- trimws(sub("(?i)\\s+sub[- ]precinct\\s+.*$", "", nm, perl = TRUE))
  pr_all$precinct_key <- norm(base)
  pr_all$sub_precinct <- ifelse(is_sub, toupper(trimws(sub("(?i)^.*sub[- ]precinct\\s+", "", nm, perl = TRUE))),
                                NA_character_)
}
type_of <- c(coastal = "coast", riparian = "river", lakeside = "lake", setback = "setback")
water_all <- NULL
if (!is.null(ctx$water)) {
  water_all <- do.call(rbind, lapply(names(ctx$water), function(k) {
    g <- sf::st_as_sfc(ctx$water[[k]]$geom)
    sf::st_crs(g) <- sf::st_crs(zoning_all)
    sf::st_sf(type = type_of[[k]], geometry = g)
  }))
}
has <- function(f) file.exists(file.path(cache, f))
idx <- ctx$idx

# A height surface's extent polygons, under their own layer name where the
# raster has another (the converted rulebook's `extent`).
extent_layers <- function(clip) {
  out <- list()
  for (id in names(ctx$layers)) {
    def <- ctx$bundle$overlays[[id]]
    if (identical(def$type, "height_surface") && !is.null(def$surface_raster) &&
        !identical(def$source_layer, def$surface_raster)) {
      out[[def$source_layer]] <- clip(ctx$layers[[id]], 50)
    }
  }
  out
}

for (tile in tiles) {
  f <- file.path(out_dir, paste0(tile, ".rds"))
  if (file.exists(f)) {
    # Exported before extents were: add them.
    old <- readRDS(f)
    if (isTRUE(old$extents)) next
    bb <- sf::st_bbox(old$sites)
    clip_old <- function(x, pad) {
      if (is.null(x) || !inherits(x, "sf") || !nrow(x)) return(x)
      bx <- sf::st_as_sfc(sf::st_bbox(c(xmin = bb[["xmin"]] - pad, ymin = bb[["ymin"]] - pad,
                                        xmax = bb[["xmax"]] + pad, ymax = bb[["ymax"]] + pad), crs = sf::st_crs(old$sites)))
      x[lengths(sf::st_intersects(x, sf::st_transform(bx, sf::st_crs(x)))) > 0, ]
    }
    old$layers <- c(old$layers, extent_layers(clip_old))
    old$extents <- TRUE
    saveRDS(old, f)
    next
  }
  t0 <- Sys.time()
  sites <- read_region_tile(tile, "sites", cache_dir = scen$precomputed)
  sites <- sites[!is.na(sites$zone_key), ]
  if (!nrow(sites)) next
  bb <- sf::st_bbox(sites)
  box <- function(pad) sf::st_as_sfc(sf::st_bbox(c(xmin = bb[["xmin"]] - pad, ymin = bb[["ymin"]] - pad,
                                                  xmax = bb[["xmax"]] + pad, ymax = bb[["ymax"]] + pad),
                                                crs = sf::st_crs(sites)))
  clip <- function(x, pad) {
    if (is.null(x) || !inherits(x, "sf") || !nrow(x)) return(x)
    x[lengths(sf::st_intersects(x, sf::st_transform(box(pad), sf::st_crs(x)))) > 0, ]
  }
  wkt <- function(pad) sf::st_as_text(box(pad))
  rd <- function(fn, pad) sf::st_read(file.path(cache, fn), wkt_filter = wkt(pad), quiet = TRUE)

  roads <- rd("linz_road_parcels.gpkg", 80)
  layers <- list()
  for (id in names(ctx$layers)) {
    def <- ctx$bundle$overlays[[id]]
    nm <- def$surface_raster %||% def$source_layer
    layers[[nm]] <- clip(ctx$layers[[id]], 50)
  }
  layers <- c(layers, extent_layers(clip))
  if (!is.null(pr_all)) layers[["precincts"]] <- clip(pr_all, 50)
  water <- clip(water_all, 150)

  segs <- read_region_tile(tile, "segments", cache_dir = scen$precomputed, site_ids = sites$site_id)
  mid <- sf::st_coordinates(sf::st_line_sample(sf::st_cast(sf::st_geometry(segs), "LINESTRING"), sample = 0.5))
  ground <- list(
    sites = data.frame(site_id = sites$site_id, ground_mean = sites$ground_mean_m),
    segments = data.frame(site_id = segs$site_id, seq = as.integer(sub("^.*-s", "", segs$segment_id)),
                          x = mid[, 1], y = mid[, 2], ground = segs$ground_mean_m))
  ease <- rd("linz_non_primary_parcels.gpkg", 150)
  ease <- ease[ease$parcel_intent == "Easement", 0]
  prim <- rd("linz_primary_parcels.gpkg", 150)
  prim <- prim[!prim$parcel_intent %in% c("Road", "Railway", "Hydro"), 0]
  buildings <- if (has("linz_building_outlines.gpkg")) rd("linz_building_outlines.gpkg", 150)[, 0]
  streets <- if (has("linz_road_sections.gpkg")) rd("linz_road_sections.gpkg", 150)[, "full_road_name"]
  tb <- idx[idx$tile_id == tile, , drop = FALSE]
  near <- idx$tile_id[idx$xmax >= tb$xmin - 150 & idx$xmin <= tb$xmax + 150 &
                        idx$ymax >= tb$ymin - 150 & idx$ymin <= tb$ymax + 150]
  nb <- do.call(rbind, lapply(setdiff(near, tile), function(t)
    read_region_tile(t, "sites", cache_dir = scen$precomputed)[, "site_id"]))
  nb <- if (is.null(nb)) NULL else nb[lengths(sf::st_intersects(nb, box(150))) > 0, 0]

  surface_files <- character()
  for (nm in names(ctx$surfaces)) {
    r <- ctx$surfaces[[nm]]
    bx <- sf::st_transform(box(100), terra::crs(r))
    rc <- tryCatch(terra::crop(r, terra::ext(terra::vect(bx))), error = function(e) NULL)
    if (is.null(rc) || all(is.na(terra::values(rc)))) next
    sf_path <- file.path(out_dir, paste0(tile, "_surface_", nm, ".tif"))
    terra::writeRaster(rc, sf_path, overwrite = TRUE)
    surface_files[[ctx$bundle$overlays[[nm]]$surface_raster %||% nm]] <- basename(sf_path)
  }
  out <- list(council = council, tile = tile,
              sites = sites[, intersect(c("site_id", "zone_key", "site_id_parent"), names(sites))],
              neighbours = nb, ground = ground, roads = roads[, 0], zoning = clip(zoning_all, 500),
              easements = ease, other_parcels = prim, buildings = buildings, streets = streets,
              layers = layers, water = water, surface_files = surface_files,
              ce_published = published[published$tile_id == tile, ], extents = TRUE, exported = Sys.time())
  saveRDS(out, f)
  cli::cli_inform("{tile}: {nrow(sites)} sites, {round(as.numeric(Sys.time() - t0, units = 'secs'))} s")
}
cli::cli_inform("done: {length(list.files(out_dir, '^t_.*\\\\.rds$'))} tiles in {out_dir}")

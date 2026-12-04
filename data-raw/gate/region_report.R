# The three councils side by side: plancap against capacityengine's published
# region runs, from run folders that run_region.R wrote.
#   Rscript data-raw/gate/region_report.R auckland=run5 christchurch=run4 wellington=run3
# A council's run can be patched by tiles re-run in another folder:
#   auckland=run5+akl_caps/run (the second folder's tiles replace the first's).
# Dwellings are compared after capacityengine's precinct dwelling totals
# (dwellings_after_precinct_total), which it applies across the region; plancap
# applies them within each tile, so a precinct crossing tiles differs.
args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) args <- c("auckland=run", "christchurch=run", "wellington=run")
root <- "data-raw/cache/region"
pub <- c(auckland = "../capacityengine/outputs/region_sites.parquet",
         christchurch = "../capacity-christchurch/outputs/region_sites.parquet",
         wellington = "../capacity-wellington/outputs/region_sites.parquet")
read_run <- function(council, spec) {
  parts <- strsplit(spec, "+", fixed = TRUE)[[1]]
  out <- NULL
  for (p in parts) {
    d <- if (grepl("/", p)) file.path(root, p) else file.path(root, council, p)
    fs <- list.files(d, "^pc_t_.*\\.csv$", full.names = TRUE)
    x <- do.call(rbind, lapply(fs, utils::read.csv, stringsAsFactors = FALSE))
    out <- if (is.null(out)) x else rbind(out[!out$tile %in% x$tile, ], x[names(out)])
  }
  out
}
rows <- list()
for (a in args) {
  kv <- strsplit(a, "=", fixed = TRUE)[[1]]
  council <- kv[1]
  m <- read_run(council, kv[2])
  p <- as.data.frame(arrow::read_parquet(pub[[council]], col_select = c("site_id", "dwellings_after_precinct_total")))
  m$ce_dw_after <- p$dwellings_after_precinct_total[match(m$site_id, p$site_id)]
  ok_f <- !is.na(m$floor_area) & abs(m$floor_area - m$ce_floor) < 0.01
  ok_d <- !is.na(m$dwellings) & m$dwellings == m$ce_dw
  rows[[council]] <- data.frame(
    council = council, tiles = length(unique(m$tile)), sites = nrow(m),
    sites_floor_exact = sprintf("%.2f%%", 100 * mean(ok_f)), sites_dwellings_exact = sprintf("%.2f%%", 100 * mean(ok_d)),
    ce_floor_m2 = round(sum(m$ce_floor, na.rm = TRUE)), plancap_floor_m2 = round(sum(m$floor_area, na.rm = TRUE)),
    floor_diff = sprintf("%+.3f%%", 100 * (sum(m$floor_area, na.rm = TRUE) / sum(m$ce_floor, na.rm = TRUE) - 1)),
    ce_dwellings = round(sum(m$ce_dw_after, na.rm = TRUE)), plancap_dwellings = sum(m$dwellings, na.rm = TRUE),
    dwellings_diff = sprintf("%+.3f%%", 100 * (sum(m$dwellings, na.rm = TRUE) / sum(m$ce_dw_after, na.rm = TRUE) - 1)),
    ce_minor = sum(m$ce_minor, na.rm = TRUE), plancap_minor = sum(m$minor_dwellings, na.rm = TRUE),
    stringsAsFactors = FALSE)
}
out <- do.call(rbind, rows)
utils::write.csv(out, file.path(root, "region_report.csv"), row.names = FALSE)
print(t(out), quote = FALSE)

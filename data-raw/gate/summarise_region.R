# Region comparison summary: plancap against capacityengine's published run,
# from the per-tile files run_region.R writes.
#   Rscript data-raw/gate/summarise_region.R <council>
# Writes data-raw/cache/region/<council>/summary_sites.csv (all sites) and
# prints totals, the share of sites matching, and where they differ.
args <- commandArgs(trailingOnly = TRUE)
council <- if (length(args)) args[1] else "auckland"
dir <- file.path("data-raw/cache/region", council)
exported <- length(list.files(dir, "^t_[0-9_]+\\.rds$"))
dir <- file.path(dir, Sys.getenv("PLANCAP_RUN", "run"))
fs <- list.files(dir, "^pc_t_.*\\.csv$", full.names = TRUE)
errs <- list.files(dir, "^err_t_.*\\.txt$")
m <- do.call(rbind, lapply(fs, utils::read.csv, stringsAsFactors = FALSE))
utils::write.csv(m, file.path(dir, "summary_sites.csv"), row.names = FALSE)
s <- function(x) sum(x, na.rm = TRUE)
f <- function(x) format(round(x), big.mark = ",")
pct <- function(a, b) sprintf("%+.3f%%", 100 * (a / b - 1))
m$d_floor <- m$floor_area - m$ce_floor
m$d_dw <- m$dwellings - m$ce_dw
m$ok_floor <- !is.na(m$d_floor) & abs(m$d_floor) < 0.01
m$ok_dw <- !is.na(m$d_dw) & m$d_dw == 0
cat(sprintf("== %s: %d of %d tiles run (%d errors), %s sites; plancap %.0f min of compute\n", council,
            length(fs), exported, length(errs), f(nrow(m)), s(tapply(m$secs, m$tile, `[`, 1)) / 60))
if (length(errs)) for (e in errs) cat("  error", e, ":", readLines(file.path(dir, e), warn = FALSE)[1], "\n")
cat(sprintf("Floor area: capacityengine %s m2, plancap %s m2 (%s)\n", f(s(m$ce_floor)), f(s(m$floor_area)),
            pct(s(m$floor_area), s(m$ce_floor))))
cat(sprintf("Residential floor area: capacityengine %s m2, plancap %s m2 (%s)\n", f(s(m$ce_res)),
            f(s(m$residential_floor_area)), pct(s(m$residential_floor_area), s(m$ce_res))))
cat(sprintf("Dwellings: capacityengine %s, plancap %s (%s)\n", f(s(m$ce_dw)), f(s(m$dwellings)),
            pct(s(m$dwellings), s(m$ce_dw))))
cat(sprintf("Minor dwellings: capacityengine %s, plancap %s\n", f(s(m$ce_minor)), f(s(m$minor_dwellings))))
cat(sprintf("Sites matching floor area to 0.01 m2: %s of %s (%.2f%%); dwellings exactly: %s (%.2f%%)\n",
            f(sum(m$ok_floor)), f(nrow(m)), 100 * mean(m$ok_floor), f(sum(m$ok_dw)), 100 * mean(m$ok_dw)))
cat(sprintf("Sites in capacityengine only: %d; in plancap only: %d; tiles with failing check_capacity(): %d\n",
            sum(is.na(m$floor_area)), sum(is.na(m$ce_floor)), sum(tapply(m$checks_failing, m$tile, `[`, 1) > 0)))
cat("\nBy zone (sites not matching floor area; differences):\n")
bz <- do.call(rbind, lapply(split(m, m$zone_key), function(d) data.frame(
  zone = d$zone_key[1], sites = nrow(d), miss_floor = sum(!d$ok_floor), miss_dw = sum(!d$ok_dw),
  ce_floor = round(s(d$ce_floor)), d_floor = round(s(d$d_floor)), ce_dw = s(d$ce_dw), d_dw = s(d$d_dw))))
print(bz[order(-abs(bz$d_floor)), ], row.names = FALSE)
cat("\nBy tile (largest floor area differences):\n")
bt <- do.call(rbind, lapply(split(m, m$tile), function(d) data.frame(
  tile = d$tile[1], sites = nrow(d), miss_floor = sum(!d$ok_floor), d_floor = round(s(d$d_floor)), d_dw = s(d$d_dw))))
print(utils::head(bt[order(-abs(bt$d_floor)), ], 15), row.names = FALSE)
cat("\nWhat binds in plancap, sites not matching (floor area difference, m2):\n")
bb <- m[!m$ok_floor, ]
bb$envelope_binding[is.na(bb$envelope_binding)] <- "(none)"
print(do.call(rbind, lapply(split(bb, bb$envelope_binding), function(d) data.frame(
  binding = d$envelope_binding[1], sites = nrow(d), d_floor = round(s(d$d_floor)), d_dw = s(d$d_dw)))),
  row.names = FALSE)
cat("\nPaths (capacityengine vs plancap), sites not matching:\n")
print(table(ce = m$ce_path[!m$ok_floor], plancap = m$path[!m$ok_floor], useNA = "ifany"))
cat("\nLargest site differences:\n")
print(utils::head(m[order(-abs(m$d_floor)), c("tile", "site_id", "zone_key", "area", "ce_floor", "floor_area",
                                              "ce_storeys", "storeys", "ce_dw", "dwellings", "envelope_binding")], 20),
      row.names = FALSE)

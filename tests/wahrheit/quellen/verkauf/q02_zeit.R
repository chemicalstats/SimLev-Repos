# Zeit des Kerns (C_sim_run_prepared) an Rebalancing-Tagen 1-28: Original gegen Prototyp; Median aus 5, absolute ms
a <- commandArgs(TRUE); lib <- a[1]; tag <- a[2]; big <- a[3] == "gross"
.hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])))
.libPaths(c(lib, .libPaths())); suppressMessages(library(SimLev)); source(file.path(.hier, "..", "gemein", "gen.R"))
S <- asNamespace("SimLev"); out <- a[4]
load1 <- function() strsplit(readLines("/proc/loadavg"), " ")[[1]][1]
dc <- dca_plan(value = 300, span = 1, unit = "month")
faelle <- list(
  none = function(k) list(st = mkstrat(k), args = list(rebalance = rebalance_plan(days = 1:28))),
  none_dca = function(k) list(st = mkstrat(k), args = list(rebalance = rebalance_plan(days = 1:28), dca = dc)),
  fund_dca = function(k) list(st = mkstrat(k, partial_exemption = 30), args = list(rebalance = rebalance_plan(days = 1:28), dca = dc, tax = tax_profile(base_rate = 2))),
  fund_dca_monat = function(k) list(st = mkstrat(k, partial_exemption = 30), args = list(rebalance = rebalance_plan(span = 1, unit = "month"), dca = dc, tax = tax_profile(base_rate = 2))))
gr <- if (big) list(c(25200L, 50L)) else list(c(2520L, 10L), c(6300L, 10L), c(12600L, 10L), c(25200L, 10L))
for (fn in names(faelle)) for (g in gr) {
  n <- g[1]; k <- g[2]; if (big && fn != "none") next
  df <- mkdata(n, k, seed = 5); f <- faelle[[fn]](k)
  own <- S$.sim_study(); for (i in 1:2) r <- suppressWarnings(suppressMessages(S$.sim_call(df, f$st, f$args))); P <- S$.sim_study_env$prep[[1]]
  t <- numeric(5); for (i in 1:5) t[i] <- system.time(.Call(S$C_sim_run_prepared, P$inp, P$evs))[["elapsed"]]; S$.sim_study_end(own)
  ns <- sum(vapply(r$trades, function(x) length(x$sells), 0)); nb <- sum(vapply(r$trades, function(x) length(x$buys), 0))
  nl <- sum(vapply(r$trades, function(x) NROW(x$open_lots), 0))
  cat(sprintf("Kern Rebal Tage 1-28 %s [%s]\tR\t%d Tage x %d Anlagen\t%.1f\t5\t%s\tVerkaeufe=%d Kaeufe=%d offeneLots=%d; je Geschaeft %.2f us; Endwert=%.17g\n",
              fn, tag, n, k, median(t) * 1000, load1(), ns, nb, nl, median(t) * 1e6 / (ns + nb), tail(r$worth, 1)), file = out, append = TRUE)
}

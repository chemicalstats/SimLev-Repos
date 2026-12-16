# vorbereiteter Lauf mit ganz anderen Kursen (anderer Seed) gegen simulation(); Gegenprobe zu einer Pruefung nur mit Kursen * 1.0000001
.arg <- commandArgs(TRUE); .libPaths(c(.arg[1], .libPaths())); .hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))); suppressMessages(library(SimLev)); source(file.path(.hier, "..", "gemein", "gen.R"))
S <- asNamespace("SimLev"); q <- function(e) suppressWarnings(suppressMessages(e))
dc <- dca_plan(value = 300, span = 1, unit = "month"); rbm <- rebalance_plan(span = 1, unit = "month")
sig <- function(df, k) { for (j in seq_len(k)) { m <- stats::filter(df[[j + 1L]], rep(1 / 50, 50), sides = 1); b <- !is.na(m) & df[[j + 1L]] > m; df[[paste0("b", j)]] <- b; df[[paste0("s", j)]] <- !b }; df }
mksig <- function(k) { l <- lapply(seq_len(k), function(j) asset_config(share = 1 / k, trading = "signal", signal_buy = paste0("b", j), signal_sell = paste0("s", j))); names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l) }
F <- list(
  rbm = function(k) list(mkstrat(k), list(rebalance = rbm), FALSE),
  fund_dca_fee = function(k) list(mkstrat(k, partial_exemption = 30, spread = 0.1), list(rebalance = rbm, dca = dc, tax = tax_profile(base_rate = 2), costs = sim_costs(order_fee = 1, custody_fee = 0.3), liquidate = TRUE, risk_free = 2), FALSE),
  band_ganz = function(k) list(mkstrat(k), list(rebalance = rebalance_plan(days = 1:31, thresh = 5), fractions = FALSE, start_value = 1e5, cash_rate = 1), FALSE),
  ps_dca = function(k) list(mkstrat(k, tax_regime = "private_sale"), list(dca = dc, rebalance = rbm, tax = tax_profile(), liquidate = TRUE), FALSE),
  signal = function(k) list(mksig(k), list(costs = sim_costs(order_fee = 1)), TRUE))
for (fn in names(F)) for (k in c(1L, 5L)) for (s in c(3L, 8L)) {
  f <- F[[fn]](k); df <- mkdata(2520L, k, seed = s); df2 <- mkdata(2520L, k, seed = s + 100L); if (f[[3]]) { df <- sig(df, k); df2 <- sig(df2, k) }
  res <- tryCatch({
    ref <- q(do.call(simulation, c(list(data = df2, strategy = f[[1]]), f[[2]])))
    own <- S$.sim_study(); for (i in 1:3) r <- q(S$.sim_call(df, f[[1]], f[[2]])); np <- length(S$.sim_study_env$prep)
    rp <- if (np) q(S$.sim_prep_run(S$.sim_study_env$prep[[1]], df2)) else NULL; S$.sim_study_end(own)
    c(np, if (is.list(rp)) "genutzt" else "Rueckfall", if (is.list(rp)) identical(unclass(rp)[setdiff(names(rp), "call")], unclass(ref)[setdiff(names(ref), "call")]) else NA,
      sum(vapply(ref$trades, function(x) length(x$sells) + length(x$buys), 0)))
  }, error = function(e) c("FEHLER", substr(conditionMessage(e), 1, 90)))
  cat(fn, k, s, res, "\n")
}

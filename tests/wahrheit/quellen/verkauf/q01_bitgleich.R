# Bitgleichheit Original gegen Prototyp (traege Lot-Vorsummen): gleiche Faelle, Abdruck je vollem Ergebnis
a <- commandArgs(TRUE); lib <- a[1]; out <- a[2]
.hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])))
.libPaths(c(lib, .libPaths())); suppressMessages(library(SimLev)); source(file.path(.hier, "..", "gemein", "gen.R"))
stopifnot(startsWith(find.package("SimLev"), lib))
dig <- function(r) { r$call <- NULL; f <- tempfile(tmpdir = dirname(out)); saveRDS(unclass(r), f, compress = FALSE); h <- unname(tools::md5sum(f)); unlink(f); h }
run <- function(tag, ...) {
  r <- tryCatch(suppressWarnings(suppressMessages(simulation(...))), error = function(e) conditionMessage(e))
  if (is.character(r)) { cat(tag, "FEHLER", substr(r, 1, 80), "\n", file = out, append = TRUE); return(invisible()) }
  ns <- sum(vapply(r$trades, function(x) length(x$sells), 0)); nb <- sum(vapply(r$trades, function(x) length(x$buys), 0))
  cat(tag, dig(r), sprintf("%.17g", tail(r$worth, 1)), ns, nb, "\n", file = out, append = TRUE)
}
unlink(out)
for (seed in c(11L, 23L, 37L)) for (k in c(1L, 3L, 10L)) for (n in c(700L, 2520L)) {
  df <- mkdata(n, k, seed = seed); tg <- paste(seed, k, n)
  mk <- function(...) { set.seed(seed); w <- runif(k); w <- w / sum(w); l <- lapply(seq_len(k), function(j) asset_config(share = w[j], ...)); names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l) }
  rb <- rebalance_plan(days = 1:28); rbm <- rebalance_plan(span = 1, unit = "month"); dc <- dca_plan(value = 300, span = 1, unit = "month")
  run(paste(tg, "none_rb28"), df, mk(), rebalance = rb)
  run(paste(tg, "none_rb28_fee_spread"), df, mk(spread = 0.2), rebalance = rb, costs = sim_costs(order_fee = 1))
  run(paste(tg, "none_rb28_ganz"), df, mk(), rebalance = rb, fractions = FALSE, start_value = 1e6)
  run(paste(tg, "none_rb28_dca_ganz_fee"), df, mk(spread = 0.1), rebalance = rb, dca = dc, fractions = FALSE, start_value = 2e5, costs = sim_costs(order_fee = 2, dca_fee = 1, custody_fee = 0.2))
  run(paste(tg, "fund_rb28_dca"), df, mk(partial_exemption = 30), rebalance = rb, dca = dc, tax = tax_profile(base_rate = 2), liquidate = TRUE)
  run(paste(tg, "fund_rbm_dca_fee_cust"), df, mk(partial_exemption = 30, spread = 0.1), rebalance = rbm, dca = dc, tax = tax_profile(base_rate = 2.5), costs = sim_costs(order_fee = 1, custody_fee = 0.3), liquidate = TRUE)
  run(paste(tg, "fund_rb28_ganz_harvest"), df, mk(partial_exemption = 30), rebalance = rb, dca = dc, fractions = FALSE, start_value = 3e5, tax = tax_profile(base_rate = 2, harvest = harvest_rule()), costs = sim_costs(custody_fee = 0.5))
  run(paste(tg, "cg_rb28_dca_cust"), df, mk(tax_regime = "capital_gains"), rebalance = rb, dca = dc, tax = tax_profile(), costs = sim_costs(order_fee = 1, custody_fee = 0.4), liquidate = TRUE)
  run(paste(tg, "ps_rb28_dca_cust"), df, mk(tax_regime = "private_sale"), rebalance = rb, dca = dc, tax = tax_profile(), costs = sim_costs(custody_fee = 0.4), liquidate = TRUE)
  run(paste(tg, "fund_dca_only_cust_ganz"), df, mk(partial_exemption = 30), dca = dc, fractions = FALSE, start_value = 5e4, tax = tax_profile(base_rate = 3), costs = sim_costs(order_fee = 5, custody_fee = 1), liquidate = TRUE)
}

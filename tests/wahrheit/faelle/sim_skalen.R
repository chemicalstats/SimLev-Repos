# SIM-Skalentest: Kurse und alle Geldbeträge (Startwert, Sparrate, Order- und Depotgebühren als Betrag, Pauschbetrag, Freigrenze) mal 10^k
# lassen Stückzahlen und alle dimensionslosen Kennzahlen gleich und vervielfachen alle Geldgrößen mit 10^k (relativ
# ≤ 1e-12); die Meldungen sind dieselben (Zahlen darin ausgenommen). Prüft die festen Geldgrenzen des Kerns
# (0,005 EUR, 1e-6 und 0,01 absolut; slk_sim_engine.h) auf Skaleninvarianz.
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
lauf <- function(df, cfg, f) {
  meld <- character(0)
  r <- withCallingHandlers(cfg(df, f), warning = function(w) { meld <<- c(meld, conditionMessage(w)); invokeRestart("muffleWarning") },
                           message = function(m) { meld <<- c(meld, conditionMessage(m)); invokeRestart("muffleMessage") })
  list(r = r, meld = sort(unique(gsub("[-+]?[0-9][0-9.,eE+-]*", "#", meld))))
}
strat <- function(k, ...) { w <- pm_folge(k, 5); w <- w / sum(w); l <- lapply(seq_len(k), function(j) asset_config(share = w[j], ...)); names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l) }
cfgs <- list(
  ohne_steuer_gebuehr = function(df, f) simulation(df, strat(3, spread = 0.1), rebalance = rebalance_plan(span = 1, unit = "month"), dca = dca_plan(value = 300 * f, span = 1, unit = "month"),
                                                   start_value = 1e4 * f, costs = sim_costs(order_fee = 1 * f, dca_fee = 0.5 * f, custody_fee = 0.3 * f)),
  fonds_steuer = function(df, f) simulation(df, strat(3, partial_exemption = 30), rebalance = rebalance_plan(days = 1:28), dca = dca_plan(value = 300 * f, span = 1, unit = "month"),
                                            start_value = 2e4 * f, tax = tax_profile(base_rate = 2, sparer_pauschbetrag = 1000 * f), costs = sim_costs(order_fee = 1 * f, custody_fee = 0.2 * f), liquidate = TRUE),
  ganze_stuecke = function(df, f) simulation(df, strat(3), rebalance = rebalance_plan(days = 1:28), fractions = FALSE, start_value = 3e5 * f,
                                             tax = tax_profile(base_rate = 2, sparer_pauschbetrag = 1000 * f, harvest = harvest_rule()), costs = sim_costs(order_fee = 2 * f)),
  privatverkauf = function(df, f) simulation(df, strat(2, tax_regime = "private_sale"), rebalance = rebalance_plan(span = 1, unit = "quarter"), start_value = 5e4 * f,
                                             tax = tax_profile(private_sale_threshold = 1000 * f, sparer_pauschbetrag = 1000 * f), liquidate = TRUE),
  kapital_geldzins = function(df, f) simulation(df, strat(2, tax_regime = "capital_gains"), rebalance = rebalance_plan(span = 1, unit = "month"), start_value = 1e5 * f, cash_rate = 2,
                                                tax = tax_profile(sparer_pauschbetrag = 1000 * f), costs = sim_costs(order_fee = 1 * f, custody_fee = 0.4 * f), liquidate = TRUE))
geld <- c("worth", "invested")
cnt <- function(l) vapply(l, function(e) { v <- e$asset_count; if (is.null(v) || length(v) != 1) NA_real_ else as.numeric(v) }, 0)
df0 <- mkdaten(2520L, 3L, 61L)
for (nm in names(cfgs)) {
  b <- lauf(df0, cfgs[[nm]], 1)
  for (k in c(-2L, -1L, 1L, 2L, 3L, 6L)) {
    f <- 10^k; df <- df0; for (j in 2:ncol(df)) df[[j]] <- df[[j]] * f
    s <- tryCatch(lauf(df, cfgs[[nm]], f), error = function(e) NULL)
    if (is.null(s)) { melde("SIM-SKALA-1", sprintf("%s, Faktor 1e%d", nm, k), "Fehler", "gleich", FALSE); next }
    eg <- max(vapply(geld, function(g) max(abs(s$r[[g]] - b$r[[g]] * f) / pmax(abs(b$r[[g]] * f), 1e-300)), 0))
    st <- unlist(b$r$statistics); st2 <- unlist(s$r$statistics)
    rein <- c("cagr", "ttwror"); ed <- max(c(abs(unlist(s$r[rein]) - unlist(b$r[rein])), abs(s$r$twr_index - b$r$twr_index), abs(s$r$drawdowns - b$r$drawdowns)))
    trb <- b$r$trades; trs <- s$r$trades
    gleichzahl <- all(mapply(function(x, y) length(x$sells) == length(y$sells) && length(x$buys) == length(y$buys), trb, trs))
    stueck <- if (gleichzahl) max(unlist(Map(function(x, y) c(abs(cnt(x$sells) - cnt(y$sells)), abs(cnt(x$buys) - cnt(y$buys))), trb, trs)), 0, na.rm = TRUE) else NA
    melde("SIM-SKALA-1", sprintf("%s, Faktor 1e%d: Geldgrößen relativ", nm, k), zahl(eg), "≤ 1e-12", isTRUE(eg <= 1e-12))
    melde("SIM-SKALA-1", sprintf("%s, Faktor 1e%d: Rendite, Index, Drawdown absolut", nm, k), zahl(ed), "≤ 1e-12", isTRUE(ed <= 1e-12))
    melde("SIM-SKALA-1", sprintf("%s, Faktor 1e%d: Buchungen und Stückzahlen", nm, k), sprintf("%s, %s", if (gleichzahl) "gleich viele" else "andere Zahl", if (gleichzahl) zahl(stueck) else "–"),
          "gleich viele, Stücke relativ ≤ 1e-12", gleichzahl && isTRUE(stueck <= 1e-12 * max(1, abs(unlist(lapply(trb, function(x) cnt(x$buys)))), na.rm = TRUE)))
    melde("SIM-SKALA-2", sprintf("%s, Faktor 1e%d: Meldungen", nm, k), if (identical(s$meld, b$meld)) "gleich" else paste(setdiff(union(s$meld, b$meld), intersect(s$meld, b$meld)), collapse = " | "),
          "gleich", identical(s$meld, b$meld))
  }
}

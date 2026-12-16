# Vorbereiteter Lauf (SIM, AUS): vorbereiteter Lauf, Kennzahl-Zusammenstellung, Geldmarktfall. Quellen: quellen/simulation/q03_prep.R,
# q03b.R, q04.R (vorbereiteter Lauf), p05_zins.R (Geldmarkt, simulation gegen result_analysis).
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
S <- asNamespace("SimLev")
gleit <- function(x, n = 50) { o <- rep(NA_real_, length(x)); s <- 0; for (i in seq_along(x)) { s <- s + x[i]; if (i > n) s <- s - x[i - n]; if (i >= n) o[i] <- s / n }; o }
sig <- function(df, k, num) { for (j in seq_len(k)) { m <- gleit(df[[j + 1L]]); b <- !is.na(m) & df[[j + 1L]] > m
  df[[paste0("b", j)]] <- if (num) as.numeric(b) else b; df[[paste0("s", j)]] <- if (num) as.numeric(!b) else !b }; df }
strat <- function(k, ...) { l <- lapply(seq_len(k), function(j) asset_config(share = 1 / k, ...)); names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l) }
mksig <- function(k) { l <- lapply(seq_len(k), function(j) asset_config(share = 1 / k, trading = "signal", signal_buy = paste0("b", j), signal_sell = paste0("s", j))); names(l) <- paste0("A", seq_len(k)); do.call(create_strategy, l) }
dc <- dca_plan(value = 300, span = 1, unit = "month"); rbm <- rebalance_plan(span = 1, unit = "month")
G <- list(
  rbm = list(function(k) strat(k), list(rebalance = rbm), NA),
  fund_dca_fee = list(function(k) strat(k, partial_exemption = 30, spread = 0.1), list(rebalance = rbm, dca = dc, tax = tax_profile(base_rate = 2), costs = sim_costs(order_fee = 1, custody_fee = 0.3), liquidate = TRUE, risk_free = 2), NA),
  band_ganz = list(function(k) strat(k), list(rebalance = rebalance_plan(days = 1:31, thresh = 5), fractions = FALSE, start_value = 1e5, cash_rate = 1), NA),
  signal01 = list(mksig, list(costs = sim_costs(order_fee = 1)), TRUE),
  ps_dca = list(function(k) strat(k, tax_regime = "private_sale"), list(dca = dc, rebalance = rbm, tax = tax_profile(), liquidate = TRUE), NA),
  signal_logisch = list(mksig, list(costs = sim_costs(order_fee = 1)), FALSE))
genutzt_gleich <- 0; genutzt_n <- 0; luecke_still <- 0; luecke_n <- 0
for (fn in names(G)) for (k in c(1L, 5L)) for (s in c(3L, 8L)) {
  g <- G[[fn]]; st <- g[[1]](k); df <- mkdaten(2520L, k, s); df2 <- mkdaten(2520L, k, s + 100L)
  if (!is.na(g[[3]])) { df <- sig(df, k, g[[3]]); df2 <- sig(df2, k, g[[3]]) }
  ref <- q(do.call(simulation, c(list(data = df2, strategy = st), g[[2]])))
  meld <- character(0)
  own <- S$.sim_study()
  for (i in 1:3) r <- withCallingHandlers(S$.sim_call(df, st, g[[2]]), warning = function(w) { meld <<- c(meld, conditionMessage(w)); invokeRestart("muffleWarning") },
                                          message = function(m) { meld <<- c(meld, conditionMessage(m)); invokeRestart("muffleMessage") })
  np <- length(S$.sim_study_env$prep); rp <- if (np) q(S$.sim_prep_run(S$.sim_study_env$prep[[1]], df2)) else NULL
  S$.sim_study_end(own)
  if (fn %in% c("ps_dca", "signal_logisch")) { luecke_n <- luecke_n + 1; if (!is.list(rp) && !any(grepl("vorbereit|prepared", meld, ignore.case = TRUE))) luecke_still <- luecke_still + 1 }
  else { genutzt_n <- genutzt_n + 1; if (is.list(rp) && identical(unclass(rp)[setdiff(names(rp), "call")], unclass(ref)[setdiff(names(ref), "call")]) &&
                                          identical(rp$trades, ref$trades)) genutzt_gleich <- genutzt_gleich + 1 }
}
melde("SIM-LAUF-1", "vorbereitete Läufe bitgleich zu simulation()", sprintf("%d/%d", genutzt_gleich, genutzt_n), "16/16", genutzt_gleich == 16 && genutzt_n == 16)
melde("SIM-LAUF-2", "Gestaltungen ohne vorbereiteten Lauf und ohne Meldung", sprintf("%d/%d", luecke_still, luecke_n), "0/8", luecke_still == 0)
# (3) eine Kennzahl-Zusammenstellung: simulation() und result_analysis() geben dieselbe Sharpe- und Sortino-Zahl
df <- mkdaten(2520L, 1L, 7L); r <- q(simulation(df, strat(1), risk_free = 2))
m0 <- q(result_analysis(r))$metrics; m2 <- q(result_analysis(r, risk_free = 2))$metrics
wert <- function(m, n) { i <- which(tolower(rownames(m)) == n); if (length(i)) m[i[1], 1] else NA_real_ }
rel <- function(a, b) abs(a - b) <= 1e-12 * max(1, abs(a), abs(b))
for (kz in c("sharpe", "sortino")) {
  a <- r$statistics[[kz]]
  melde("SIM-LAUF-3", paste(kz, "simulation(risk_free = 2) gegen result_analysis(r)"), paste(zahl(a), zahl(wert(m0, kz))), "gleich (relativ 1e-12)", isTRUE(rel(a, wert(m0, kz))))
  melde("SIM-LAUF-3", paste(kz, "simulation(risk_free = 2) gegen result_analysis(r, risk_free = 2)"), paste(zahl(a), zahl(wert(m2, kz))), "gleich (relativ 1e-12)", isTRUE(rel(a, wert(m2, kz))))
}
# (4) Geldmarkt, der genau den risikolosen Zins je Kalendertag verdient: Überschussrendite 0, Sharpe und Sortino NA
d <- as.numeric(df$date - df$date[1]); gm <- data.frame(date = df$date, A1 = 100 * 1.02^(d / 365.25))
s <- q(simulation(gm, strat(1), risk_free = 2)); a <- q(result_analysis(s, risk_free = 2))$metrics
for (kz in c("sharpe", "sortino")) {
  melde("SIM-LAUF-4", paste("Geldmarkt", kz, "simulation"), zahl(s$statistics[[kz]]), "NA", is.na(s$statistics[[kz]]))
  melde("SIM-LAUF-4", paste("Geldmarkt", kz, "result_analysis"), zahl(wert(a, kz)), "NA", is.na(wert(a, kz)))
}

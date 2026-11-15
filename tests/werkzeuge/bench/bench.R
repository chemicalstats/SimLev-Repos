# Messbasis SimLev, R (tests/werkzeuge/bench). Aufgaben siehe README.md.
#
# Aufruf aus der Repo-Wurzel (SimLev installiert, z. B. R CMD INSTALL -l <lib> r):
#   LC_ALL=C.UTF-8 R_LIBS=<lib> Rscript tests/werkzeuge/bench/bench.R [ausgabe.csv] [aufgaben]
# aufgaben: kommagetrennt (z. B. T1,T8), Voreinstellung alle außer P1 und T3c2. P1 (= P1c1, P1c2)
# misst bootstrap mit cores = 1 und 2 (Fork), T3c2 die Aufgabe T3 mit cores = 2; beide nur auf
# Anforderung (run.py P1 bzw. bench.R <csv> T3,T3c2; nur R).
# Je Aufgabe 1 Aufwärmlauf (erster_lauf_s), dann 3 gemessene Läufe (Median, Min, Max).
# Ein Kern: cores = 1, wo die Funktion es kennt; BLAS-Threads setzt run.py.

args <- commandArgs(trailingOnly = TRUE)
out <- if (length(args) >= 1) args[[1]] else "tests/werkzeuge/bench/out/r.csv"
only <- if (length(args) >= 2) strsplit(args[[2]], ",")[[1]] else NULL
dir.create(dirname(out), showWarnings = FALSE, recursive = TRUE)
RUNS <- 3L

t_load <- system.time(suppressMessages(library(SimLev)))[["elapsed"]]

# ── Daten (fester Seed; seit 1.0.0 mit dem Zufall von SimLev, simlev_seed(); Python und Julia
#    erzeugen dieselben Zahlen bitgleich) ──
.sl_rnorm <- SimLev:::.sl_rnorm; .sl_sample <- SimLev:::.sl_sample
# S30: zwei Kursreihen, 30 Jahre täglich (wie die Messung vom 20.10.2026)
simlev_seed(1); n <- 10958
d30 <- data.frame(date = seq(as.Date("1995-01-01"), by = "day", length.out = n),
                  A = 100 * cumprod(1 + .sl_rnorm(n, 3e-4, 0.01)), B = 50 * cumprod(1 + .sl_rnorm(n, 1e-4, 0.003)))
# T1–T7: vier Kursreihen, 20 Jahre täglich, und 2.000 Pfade x 30 Jahre Wachstumsfaktoren (wie bench/gen.R)
simlev_seed(7); n <- 7305
d <- data.frame(date = seq(as.Date("2000-01-01"), by = "day", length.out = n),
                aktien = 100 * cumprod(1 + .sl_rnorm(n, 3e-4, 0.011)), bonds = 100 * cumprod(1 + .sl_rnorm(n, 1e-4, 0.003)),
                gold = 100 * cumprod(1 + .sl_rnorm(n, 2e-4, 0.009)), em = 100 * cumprod(1 + .sl_rnorm(n, 3e-4, 0.014)))
W <- matrix(1 + .sl_rnorm(30 * 2000, 0.05, 0.15), 30, 2000)
# T8: MS-GJR-GARCH(1,1), 2 Regime, n = 2.000 (Simulation wie tests/gleichlauf/erzeugen/modelle.R, Modul ms_garch, Datensatz gjr2)
sim_msgjr <- function(n, om, al, ga, be, P, seed) {
  simlev_seed(seed); K <- length(om)
  hk <- om / (1 - al - ga / 2 - be); s <- 1L; y <- numeric(n)
  for (t in seq_len(n)) {
    if (t > 1) { s <- .sl_sample(K, 1, prob = P[s, ]); e <- y[t - 1]
      hk <- om + (al + ga * (e < 0)) * e^2 + be * hk }
    y[t] <- sqrt(hk[s]) * .sl_rnorm(1)
  }
  y
}
y8 <- sim_msgjr(2000, c(2e-6, 2e-5), c(0.02, 0.05), c(0.04, 0.10), c(0.92, 0.85),
                matrix(c(0.99, 0.01, 0.03, 0.97), 2, byrow = TRUE), 7)
fp <- function(x) sprintf("%.17g", sum(x))
cat(sprintf("Daten: S30 %s, T %s, W %s, T8 %s\n", fp(d30$A), fp(d$em), fp(W), fp(y8)))
# seit 1.6.5 (Messung gegen 1.6.4): T10 drei Signale aus einer Kursreihe mit 10^6 Zeilen (Seed 3)
simlev_seed(3); x10 <- 100 * cumprod(1 + .sl_rnorm(1e6, 2e-4, 0.01))
s10 <- list(signal_sma(x10, n = 200), signal_volatility(x10, n = 20, threshold = 25), signal_momentum(x10, n = 60))
cat(sprintf("Daten2: T10 %s, Signale %s\n", fp(x10), paste(vapply(s10, function(z) sum(z$buy) + 2 * sum(z$sell), 0), collapse = " ")))

st30 <- create_strategy(A = asset_config("etf", "bnh", share = 0.7), B = asset_config("etf", "bnh", share = 0.3))
cfg <- bootstrap_config(c(akt = "aktien"), input = "prices")
st <- create_strategy(akt = asset_config("etf", "bnh"))
A4 <- c("aktien", "bonds", "gold", "em")
# seit 1.6.5: T3s Studie mit zwei Anlagen, Steuer und Rebalancing (Blocklänge fest 20, in 1.6.4 und 1.6.5 gleich);
# T9 bootstrap_pooled aus zwei Ländern (aktien, em als Spalte A)
cfg2 <- bootstrap_config(c(akt = "aktien", bo = "bonds"), input = "prices")
st2 <- create_strategy(akt = asset_config("etf", "bnh", share = 0.6), bo = asset_config("etf", "bnh", share = 0.4))
ds9 <- list(x = data.frame(date = d$date, A = d$aktien), y = data.frame(date = d$date, A = d$em))
# seit 1.6.6 (Messung gegen 1.6.5): T11 quantile_regression, n = 5 000, zwei Regressoren (Seed 11); T14 gleitender
# Median auf den ersten 200 000 Zeilen von x10. Aufgaben mit Funktionen, die es erst seit 1.6.6 gibt (T13, T14, T15),
# entfallen in älteren Ständen.
simlev_seed(11); x11 <- cbind(x1 = .sl_rnorm(5000), x2 = .sl_rnorm(5000)); y11 <- 1 + 0.5 * x11[, 1] - 0.3 * x11[, 2] + .sl_rnorm(5000)
x14 <- x10[seq_len(200000)]
cat(sprintf("Daten3: T11 %s %s\n", fp(x11), fp(y11)))
neu166 <- exists("indicator_ma", envir = asNamespace("SimLev"))

tasks <- list(
  S30 = function() simulation(d30, st30, start_value = 1e4, dca = dca_plan(value = 200, span = 1), rebalance = rebalance_plan(unit = "quarter"), tax = tax_profile(base_rate = 2)),
  # seit 1.6.6: T1 und T3 mit fester Blocklaenge L = 20 (wie bis 1.6.4 der Standard), "auto"
  # (Standard seit 1.6.5) als eigene Aufgaben T1a und T3a
  T1 = function() bootstrap(d, cfg, "stationary", n = 200, seed = 1, progress = FALSE, path_length = 2520, params = list(L = 20), cores = 1),
  T1a = function() bootstrap(d, cfg, "stationary", n = 200, seed = 1, progress = FALSE, path_length = 2520, params = list(L = "auto"), cores = 1),
  T2 = function() bootstrap(d, cfg, "garch", n = 50, seed = 1, progress = FALSE, path_length = 2520, cores = 1),
  T3 = function() bootstrap_study(d, cfg, "stationary", n = 50, path_length = 2520, seed = 1, progress = FALSE, params = list(L = 20),
                                  strategies = list(a = st), cores = 1),
  T3a = function() bootstrap_study(d, cfg, "stationary", n = 50, path_length = 2520, seed = 1, progress = FALSE, params = list(L = "auto"),
                                   strategies = list(a = st), cores = 1),
  T4 = function() withdrawal_simulation(W, withdrawal_rule("constant", rate = 4), start_value = 1e6),
  # Entnahme mit Steuern (Satz mit Kirchensteuer und Guenstigerpruefung) und mit Tarifweg (Veranlagung je Planjahr)
  T4s = function() withdrawal_simulation(W, withdrawal_rule("constant", rate = 4), start_value = 1e6, base_rate = 2.5, cost_basis = 60,
                                         tax = tax_profile(church_tax = 9, guenstigerpruefung = TRUE, income = income_rate(30))),
  T4t = function() withdrawal_simulation(W, withdrawal_rule("constant", rate = 4), start_value = 1e6, base_rate = 2.5, cost_basis = 60,
                                         tax = tax_profile(church_tax = 9, guenstigerpruefung = TRUE, income = income_tariff(40000))),
  T5 = function() dependence_analysis(d, A4, copulas = FALSE),
  T6 = function() portfolio_optimize(d, A4, method = "min_cvar"),
  T7 = function() portfolio_optimize(d, A4, method = "hrp"),
  T8 = function() SimLev:::.ms_garch_fit(y8, 2, "gjrGARCH"),
  T3s = function() bootstrap_study(d, cfg2, "stationary", n = 200, path_length = 2520, seed = 1, progress = FALSE, params = list(L = 20),
                                   strategies = list(a = st2), sim_args = list(rebalance = rebalance_plan(unit = "quarter"),
                                                                               tax = tax_profile(base_rate = 2)), cores = 1),
  T4m = function() withdrawal_max_rate(W, withdrawal_rule("constant"), success = 0.9),
  T9 = function() bootstrap_pooled(ds9, "A", n = 2000, years = 15, frequency = "month", seed = 1),
  T10 = function() signal_combine(s10[[1]], s10[[2]], s10[[3]]),
  # seit 1.6.6: max_sharpe (auch mit resample), quantile_regression, signal_sma auf 10^6 Zeilen, Indikatoren, Copulas
  T6s = function() portfolio_optimize(d, A4, method = "max_sharpe"),
  T6r = function() portfolio_optimize(d, A4, method = "max_sharpe", resample = 200, seed = 1),
  T11 = function() quantile_regression(y11, x11, tau = 0.05),
  T12 = function() signal_sma(x10, n = 200),
  T13 = function() indicator_ma(x10, n = 20),
  T14 = function() indicator_quantile(x14, n = 20, stat = "median"),
  T15 = function() copula_vine_fit(d, assets = A4),
  T16 = function() scenario_copula(d, A4, n = 10000, seed = 1),
  P1c1 = function() bootstrap(d, cfg, "stationary", n = 400, seed = 1, progress = FALSE, path_length = 2520, cores = 1),
  P1c2 = function() bootstrap(d, cfg, "stationary", n = 400, seed = 1, progress = FALSE, path_length = 2520, cores = 2),
  T3c2 = function() bootstrap_study(d, cfg, "stationary", n = 50, path_length = 2520, seed = 1, progress = FALSE,
                                    strategies = list(a = st), cores = 2)
)
opt_in <- c("P1c1", "P1c2", "T3c2")    # nur auf Anforderung (mehrere Kerne)
if (!is.null(only)) only <- unlist(lapply(only, function(a) if (a == "P1") c("P1c1", "P1c2") else a))
tasks <- if (is.null(only)) tasks[setdiff(names(tasks), opt_in)] else tasks[intersect(names(tasks), only)]
if (!neu166) tasks <- tasks[setdiff(names(tasks), c("T13", "T14", "T15"))]

el <- function(f) {
  t0 <- proc.time()[["elapsed"]]
  invisible(suppressWarnings(suppressMessages(f())))
  proc.time()[["elapsed"]] - t0
}
rows <- data.frame(aufgabe = "Laden", sprache = "R", median_s = t_load, min_s = t_load, max_s = t_load,
                   erster_lauf_s = t_load)
for (k in names(tasks)) {
  first <- el(tasks[[k]])
  ts <- vapply(seq_len(RUNS), function(i) el(tasks[[k]]), 0)
  rows <- rbind(rows, data.frame(aufgabe = k, sprache = "R", median_s = stats::median(ts), min_s = min(ts),
                                 max_s = max(ts), erster_lauf_s = first))
  cat(sprintf("%-4s median %.3f s (min %.3f, max %.3f; erster Lauf %.3f)\n", k, stats::median(ts), min(ts), max(ts), first))
}
rows$median_s <- sprintf("%.4f", rows$median_s); rows$min_s <- sprintf("%.4f", rows$min_s)
rows$max_s <- sprintf("%.4f", rows$max_s); rows$erster_lauf_s <- sprintf("%.4f", rows$erster_lauf_s)
utils::write.csv(rows, out, row.names = FALSE, quote = FALSE)
cat("->", out, "\n")

# tests/gleichlauf/erzeugen/optimierung.R – Bereich optimierung als Szenarien und Tabellen (seit 1.4.2; bis 1.4.1 Einzelfälle je Modul und Funktion).
# Portfolio-Optimierung: Verfahren (Varianz, Diversifikation, CVaR, CDaR, Risikoparität, HRP), Kovarianzschätzer,
# Effizienzlinie, Risikobeiträge, rollierende Optimierung, CPCV, Eingabeprüfungen.
#   gleichlauf  Szenarien: je Szenario ein Aufruf bzw. eine kurze Aufrufkette, die mehrere Ergebnisse zugleich prüft
#               (Teile; Name = bisherige Fallkennung). Feld note: "prüft: …"
#   fehler      je Funktion eine Tabelle "Eingabe -> Meldung" (jede Zeile ein eigener Aufruf)
#   ausgabe     print()/summary() als Tabelle
# Herkunft der Erwartung: R. Daten und Hilfen wie in tests/werkzeuge/breite/optimierung.R (Breitenprüfung mit allen bisherigen Fällen).
# Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript tests/gleichlauf/erzeugen/optimierung.R
# Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/optimierung.jsonl.gz (Format: ref_tools.R, Szenarien: szenario_tools.R).
source("tests/gleichlauf/erzeugen/ref_tools.R"); source("tests/gleichlauf/erzeugen/szenario_tools.R")
ref_bereich("optimierung")
EIN <- list()   # Eingaben je bisherigem Fall (Momentaufnahme an der Stelle, an der der Fall im alten Generator stand)

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Modul optimize
# ════════════════════════════════════════════════════════════════════════════════════════════════════
P <- "from namensraum import namensraum\nO = namensraum('_pz_por', '_por_optimize')\nfrom simlev import _por_optimize_core as C\n"
J <- "O = SL.Optimize; C = SL.OptimizeCore\n"   # Kopf des Julia-Codes (jl)
# ── Daten ────────────────────────────────────────────────────────────────────
set.seed(1)
R <- matrix(rnorm(260 * 3, c(0.002, 0.001, 0.0005), c(0.03, 0.02, 0.01)), 260, byrow = TRUE)
colnames(R) <- c("aktien", "reits", "anleihen")
set.seed(3)
S0 <- matrix(c(0.04, 0.012, 0.006, 0.002, 0.012, 0.0225, 0.004, 0.001, 0.006, 0.004, 0.01, 0.0005,
               0.002, 0.001, 0.0005, 0.0025), 4) / 52
R4 <- matrix(rnorm(156 * 4), 156) %*% chol(S0) + matrix(c(0.08, 0.06, 0.04, 0.02) / 52, 156, 4, byrow = TRUE)
colnames(R4) <- c("A", "B", "C", "D")
Rc <- cbind(R, cash = 0.0005)
R1 <- R[, 1, drop = FALSE]
Rna <- R; Rna[c(5, 77), 2] <- NA
Rinf <- R; Rinf[c(9, 12), 2] <- Inf; Rinf[4, 3] <- -Inf
Rnn <- unname(R[1:120, ])
set.seed(2); n <- 548   # bis 1.4.1 n <- 3 * 365 (kürzer, Abdeckung gleich)
d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
d$anleihen <- 100 * cumprod(1 + rnorm(n, 1e-4, 0.003))
d$gold <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.008))
dna <- d; dna$aktien[100:106] <- NA
d0 <- d; d0$aktien[100:106] <- 0
dsh <- d[c(500:1, 501:n), ]
ddup <- rbind(d, d[5, ])
I <- list(R = R, R4 = R4, Rc = Rc, R1 = R1, Rna = Rna, Rinf = Rinf, Rnn = Rnn, d = d)
# ── Kerne ────────────────────────────────────────────────────────────────────
set.seed(11)
pv <- list(); plo <- list(); phi <- list()
for (k in 1:25) {
  m <- sample(2:12, 1); v <- rnorm(m, 0, 2); lo <- runif(m, 0, 0.05); hi <- pmax(lo + 0.05, runif(m, 0.1, 0.8))
  if (sum(hi) < 1) hi <- hi / sum(hi) * 1.2
  pv[[k]] <- v; plo[[k]] <- lo; phi[[k]] <- hi
}
pv[[26]] <- c(0.2, 0.2, 0.2); plo[[26]] <- c(0, 0, 0); phi[[26]] <- c(0.3, 0.3, 0.3)   # sum(hi) <= 1
pv[[27]] <- c(0.2, 0.2); plo[[27]] <- c(0.6, 0.5); phi[[27]] <- c(1, 1)               # sum(lo) >= 1
pv[[28]] <- c(0, 0, 0, 0); plo[[28]] <- c(0, 0, 0, 0); phi[[28]] <- c(1, 1, 1, 1)     # Gleichstaende
pv[[29]] <- c(-0, 0, 1, -0, 0.5, 0, 0, -0, 0, 0); plo[[29]] <- rep(0, 10); phi[[29]] <- c(rep(0.5, 9), 0)  # +0/-0
Ip <- list(pv = pv, plo = plo, phi = phi)
set.seed(2); A <- matrix(rnorm(400), 100); Sq <- crossprod(A) / 100
Iq <- list(Sq = Sq, cq = c(-0.1, 0.05, 0, 0.2), lq = c(0, 0.1, 0, 0), hq = c(1, 0.5, 0.3, 1))
Ic <- list(Rs = R[1:120, ])
for (ct in c("sample", "ledoit_wolf", "ewma", "denoise", "gerber")) EIN[[paste0("optimize/", paste0("cov_", ct))]] <- I
# ── portfolio_optimize: Verfahren ────────────────────────────────────────────
meths <- c("min_variance", "max_sharpe", "mean_variance", "max_diversification", "risk_parity", "hrp",
           "min_cvar", "min_cdar", "inverse_vol", "equal")
for (m in meths) {
    EIN[[paste0("optimize/", paste0("po_", m))]] <- I
    EIN[[paste0("optimize/", paste0("po4_", m))]] <- I
}
for (ct in c("ledoit_wolf", "ewma", "denoise", "gerber")) {
    EIN[[paste0("optimize/", paste0("po_cov_", ct))]] <- I
    EIN[[paste0("optimize/", paste0("po_cov_rp_", ct))]] <- I
    EIN[[paste0("optimize/", paste0("po_cov_ms_", ct))]] <- I
}
for (m in c("equal", "inverse_vol", "risk_parity", "hrp")) EIN[[paste0("optimize/", paste0("po_ignored_", m))]] <- I
for (fq in c("day", "month")) EIN[[paste0("optimize/", paste0("po_freq_", fq))]] <- I
for (m in c("risk_parity", "hrp", "inverse_vol")) EIN[[paste0("optimize/", paste0("po_flat_err_", m))]] <- I
EIN[["optimize/po_df_dup"]] <- list(ddup = ddup)
for (ct in c("ledoit_wolf", "ewma", "denoise", "gerber")) EIN[[paste0("optimize/", paste0("ef_cov_", ct))]] <- I
for (ct in c("ewma", "denoise", "gerber")) EIN[[paste0("optimize/", paste0("rc_cov_", ct))]] <- I
# ── portfolio_rolling ─────────────────────────────────────────────────────
set.seed(1); n2 <- 4 * 365
d2 <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n2))
d2$a <- 100 * cumprod(1 + rnorm(n2, 3e-4, 0.01)); d2$b <- 100 * cumprod(1 + rnorm(n2, 1e-4, 0.003))
d2$c <- 100 * cumprod(1 + rnorm(n2, 2e-4, 0.007))
d2s <- d2[c(n2:1001, 1:1000), ]
I2 <- list(d2 = d2)
# seit 1.6.6: periods mit frequency day/week/month; Kalendertagsdaten mit filled, auch unsortiert (filled mitsortiert)
d3 <- d2[1:700, c("date", "a", "b")]; wd3 <- as.integer(format(d3$date, "%u"))
for (k in 2:nrow(d3)) if (wd3[k] >= 6) d3[k, c("a", "b")] <- d3[k - 1, c("a", "b")]
fa3 <- wd3 >= 6; fa3[c(120, 121, 360)] <- TRUE                 # dazu eigene Feiertage
for (k in c(120, 121, 360)) d3[k, c("a", "b")] <- d3[k - 1, c("a", "b")]
o3 <- c(400:700, 1:399)
EIN[["optimize/ro_periods"]] <- list(d2 = d2, d3 = d3, fa3 = fa3, o3 = o3)

# Vorspann je Szenario bzw. Tabellenzeile (gemeinsame Objekte des Moduls)
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; O = namensraum('_pz_por', '_por_optimize')
from simlev import _por_optimize_core as C)",
            jl = r"(O = SL.Optimize; C = SL.OptimizeCore)")

ref_init("optimize", gruppe = "gleichlauf")
SZ("kerne_und_hilfen", ".min_cvar_core, .opt_cov gerber bei flachen Reihen, .cvar_hist und .cdar_hist", vor = VOR, teile = list(
  core_cvar = teil(
    r"(list(SimLev:::.min_cvar_core(Rs, 0.05, rep(0, 3), rep(1, 3), rep(1/3, 3), 0.02, c(0.002, 0.0002), 2000L),
                      SimLev:::.min_cvar_core(Rs, 0.2, c(0.1, 0, 0), c(0.5, 1, 0.6), c(0.4, 0.3, 0.3), 0.01, 0.001, 50L)))",
    r"(result = [C.min_cvar_core(Rs, 0.05, [0.0] * 3, [1.0] * 3, [1/3] * 3, 0.02, [0.002, 0.0002], 2000),
          C.min_cvar_core(Rs, 0.2, [0.1, 0, 0], [0.5, 1, 0.6], [0.4, 0.3, 0.3], 0.01, [0.001], 50)])",
    r"(result = [C.min_cvar_core(Rs, 0.05, zeros(3), ones(3), fill(1 / 3, 3), 0.02, [0.002, 0.0002], 2000),
          C.min_cvar_core(Rs, 0.2, [0.1, 0, 0], [0.5, 1, 0.6], [0.4, 0.3, 0.3], 0.01, 0.001, 50)])", inp = ein("optimize/core_cvar", c("Rs"))),
  cov_gerber_flat = teil(
    r"(SimLev:::.opt_cov(Rc, 'gerber'))",
    r"(result = O._opt_cov(Rc, 'gerber'))",
    r"(result = O._opt_cov(Rc, "gerber"))", inp = ein("optimize/cov_gerber_flat", c("Rc"))),
  helpers_hist = teil(
    r"(list(SimLev:::.cvar_hist(R %*% c(0.5, 0.2, 0.3), 0.05), SimLev:::.cdar_hist(drop(R %*% c(0.5, 0.2, 0.3)), 0.1),
                        SimLev:::.hrp(cov(R4)), SimLev:::.risk_parity(cov(R4), c(0.4, 0.3, 0.2, 0.1)),
                        SimLev:::.qp_simplex(cov(R4) * 52, -colMeans(R4) * 52, rep(0, 4), rep(1, 4))))",
    r"(import numpy as np
rs = np.asarray(R) @ np.array([0.5, 0.2, 0.3])
result = [O._cvar_hist(O._mat_vec(R, [0.5, 0.2, 0.3]), 0.05), O._cdar_hist(O._mat_vec(R, [0.5, 0.2, 0.3]), 0.1),
          O._hrp(O._cov(R4)), O._risk_parity(O._cov(R4), [0.4, 0.3, 0.2, 0.1]),
          O._qp_simplex(O._cov(R4) * 52, -O._col_means(R4) * 52, [0.0] * 4, [1.0] * 4)])",
    r"(w = [0.5, 0.2, 0.3]
result = [O._cvar_hist(O._mat_vec(R, w), 0.05), O._cdar_hist(O._mat_vec(R, w), 0.1),
          O._hrp(O._cov(R4)), O._risk_parity(O._cov(R4), [0.4, 0.3, 0.2, 0.1]),
          O._qp_simplex(O._cov(R4) .* 52, .-O._col_means(R4) .* 52, zeros(4), ones(4))])", inp = ein("optimize/helpers_hist", c("R", "R4")))))
SZ("verfahren_vier_anlagen", "portfolio_optimize auf vier Anlagen: min_variance (Grafikdaten), mean_variance, max_diversification, min_cdar, Risikoparität mit Teilbudget", vor = VOR, teile = list(
  po4_min_variance = teil(
    r"(portfolio_optimize(R4, method = 'min_variance'))",
    r"(result = O.portfolio_optimize(R4, method='min_variance'))",
    r"(result = O.portfolio_optimize(R4; method = "min_variance"))", druck = TRUE, inp = ein("optimize/po4_min_variance", c("R4"))),
  po4_mean_variance = teil(
    r"(portfolio_optimize(R4, method = 'mean_variance'))",
    r"(result = O.portfolio_optimize(R4, method='mean_variance'))",
    r"(result = O.portfolio_optimize(R4; method = "mean_variance"))", druck = TRUE, inp = ein("optimize/po4_mean_variance", c("R4"))),
  po4_max_diversification = teil(
    r"(portfolio_optimize(R4, method = 'max_diversification'))",
    r"(result = O.portfolio_optimize(R4, method='max_diversification'))",
    r"(result = O.portfolio_optimize(R4; method = "max_diversification"))", druck = TRUE, inp = ein("optimize/po4_max_diversification", c("R4"))),
  po4_min_cdar = teil(
    r"(portfolio_optimize(R4, method = 'min_cdar'))",
    r"(result = O.portfolio_optimize(R4, method='min_cdar'))",
    r"(result = O.portfolio_optimize(R4; method = "min_cdar"))", druck = TRUE, inp = ein("optimize/po4_min_cdar", c("R4"))),
  po_budget_part = teil(
    r"(portfolio_optimize(R4, method = 'risk_parity', budget = c(A = 1, C = 2)))",
    r"(import pandas as pd
result = O.portfolio_optimize(R4, method='risk_parity', budget=pd.Series({'A': 1, 'C': 2})))",
    r"(result = O.portfolio_optimize(R4; method = "risk_parity", budget = SL.named("A" => 1, "C" => 2)))", druck = TRUE, inp = ein("optimize/po_budget_part", c("R4")))))
SZ("sonderfaelle_optimierung", "Risikoparität mit Resampling, eine Anlage (hrp), Tabelle mit Tagesrenditen (min_cvar)", vor = VOR, teile = list(
  po_resample_null = teil(
    r"(simlev_seed(3); x <- portfolio_optimize(R, method = 'risk_parity', resample = 4); list(x, SimLev:::.sl_runif(2)))",
    r"(simlev.simlev_seed(3); x = O.portfolio_optimize(R, method='risk_parity', resample=4); result = [x, simlev._pz_gzu.runif(2)])",
    r"(SL.simlev_seed(3); x = O.portfolio_optimize(R; method = "risk_parity", resample = 4); result = [x, SL.SLib.runif(2)])", inp = ein("optimize/po_resample_null", c("R"))),
  po_n1 = teil(
    r"(portfolio_optimize(R1, method = 'hrp'))",
    r"(result = O.portfolio_optimize(R1, method='hrp'))",
    r"(result = O.portfolio_optimize(R1; method = "hrp"))", druck = TRUE, inp = ein("optimize/po_n1", c("R1"))),
  po_df_day = teil(
    r"(portfolio_optimize(d, assets = c('gold', 'aktien'), method = 'min_cvar', frequency = 'day'))",
    r"(result = O.portfolio_optimize(d, assets=['gold', 'aktien'], method='min_cvar', frequency='day'))",
    r"(result = O.portfolio_optimize(d; assets = ["gold", "aktien"], method = "min_cvar", frequency = "day"))", druck = TRUE, inp = ein("optimize/po_df_day", c("d")))))
SZ("effizienzlinie_und_risikobeitraege", "portfolio_frontier; portfolio_risk_contributions mit CVaR, mit Optimierungsergebnis (Ledoit-Wolf), EWMA und Matrix ohne Namen", vor = VOR, teile = list(
  ef_default = teil(
    r"(portfolio_frontier(R))",
    r"(result = O.portfolio_frontier(R))",
    r"(result = O.portfolio_frontier(R))", druck = TRUE, inp = ein("optimize/ef_default", c("R"))),
  rc_cvar_a = teil(
    r"(portfolio_risk_contributions(R4, c(D = 0.4, A = 0.6), measure = 'cvar', alpha = 0.2))",
    r"(import pandas as pd
result = O.portfolio_risk_contributions(R4, pd.Series({'D': 0.4, 'A': 0.6}), measure='cvar', alpha=0.2))",
    r"(result = O.portfolio_risk_contributions(R4, SL.named("D" => 0.4, "A" => 0.6); measure = "cvar", alpha = 0.2))", inp = ein("optimize/rc_cvar_a", c("R4"))),
  rc_opt = teil(
    r"(portfolio_risk_contributions(R4, portfolio_optimize(R4, method = 'hrp'), cov = 'ledoit_wolf'))",
    r"(result = O.portfolio_risk_contributions(R4, O.portfolio_optimize(R4, method='hrp'), cov='ledoit_wolf'))",
    r"(result = O.portfolio_risk_contributions(R4, O.portfolio_optimize(R4; method = "hrp"); cov = "ledoit_wolf"))", inp = ein("optimize/rc_opt", c("R4"))),
  rc_cov_ewma = teil(
    r"(portfolio_risk_contributions(R4, c(A = 0.25, B = 0.25, C = 0.25, D = 0.25), cov = 'ewma', frequency = 'month'))",
    r"(import pandas as pd
result = O.portfolio_risk_contributions(R4, pd.Series({'A': 0.25, 'B': 0.25, 'C': 0.25, 'D': 0.25}), cov='ewma', frequency='month'))",
    r"(result = O.portfolio_risk_contributions(R4, SL.named("A" => 0.25, "B" => 0.25, "C" => 0.25, "D" => 0.25); cov = "ewma", frequency = "month"))", inp = ein("optimize/rc_cov_ewma", c("R4"))),
  rc_noname_mat = teil(
    r"(portfolio_risk_contributions(Rnn, c(A2 = 0.5, A3 = 0.5)))",
    r"(import pandas as pd
result = O.portfolio_risk_contributions(Rnn, pd.Series({'A2': 0.5, 'A3': 0.5})))",
    r"(result = O.portfolio_risk_contributions(Rnn, SL.named("A2" => 0.5, "A3" => 0.5)))", inp = ein("optimize/rc_noname_mat", c("Rnn")))))
SZ("rollierend_und_cpcv", "portfolio_rolling (max_sharpe, Quartale, Obergrenzen), portfolio_cpcv mit drei Verfahren und mit Tagesdaten", vor = VOR, teile = list(
  ro_bounds = teil(
    r"(portfolio_rolling(d2, c('a', 'b', 'c'), 'max_sharpe', window = 2, every = 'quarter', upper = c(b = 0.5), mu = c(a = 6, b = 2, c = 4)))",
    r"(import pandas as pd
result = O.portfolio_rolling(d2, ['a', 'b', 'c'], method='max_sharpe', window=2, every='quarter', upper=pd.Series({'b': 0.5}), mu=pd.Series({'a': 6, 'b': 2, 'c': 4})))",
    r"(result = O.portfolio_rolling(d2, ["a", "b", "c"]; method = "max_sharpe", window = 2, every = "quarter", upper = SL.named("b" => 0.5), mu = SL.named("a" => 6, "b" => 2, "c" => 4)))", druck = TRUE, inp = ein("optimize/ro_bounds", c("d2"))),
  cp_basic = teil(
    r"(portfolio_cpcv(R, methods = c('equal', 'inverse_vol', 'min_variance'), n_groups = 5, test_groups = 2))",
    r"(result = O.portfolio_cpcv(R, methods=['equal', 'inverse_vol', 'min_variance'], n_groups=5, test_groups=2))",
    r"(result = O.portfolio_cpcv(R; methods = ["equal", "inverse_vol", "min_variance"], n_groups = 5, test_groups = 2))", druck = TRUE, inp = ein("optimize/cp_basic", c("R"))),
  cp_df_day = teil(
    r"(portfolio_cpcv(d, methods = 'min_variance', frequency = 'day', n_groups = 4, test_groups = 1, purge = 5, embargo = 0))",
    r"(result = O.portfolio_cpcv(d, methods='min_variance', frequency='day', n_groups=4, test_groups=1, purge=5, embargo=0))",
    r"(result = O.portfolio_cpcv(d; methods = "min_variance", frequency = "day", n_groups = 4, test_groups = 1, purge = 5, embargo = 0))", druck = TRUE, inp = ein("optimize/cp_df_day", c("d")))))
# seit 1.7.0 im Kern (por_resample_mean, por_rolling_dates, por_rolling_weights, frontier; Erwartung mit dem Stand vor dem Umzug der Rechnungen erzeugt):
# Mittel des Resamplings mit block, Effizienzgrenze mit Ledoit-Wolf, Grenzen und risk_free, rollierend jährlich mit
# min_cvar und Umschlag
SZ("resampling_und_fenster", "portfolio_optimize max_sharpe mit Resampling und block, portfolio_frontier mit Ledoit-Wolf, Grenzen und risk_free, portfolio_rolling jährlich (min_cvar) mit Umschlag", vor = VOR, teile = list(
  po_resample_block = teil(
    r"(portfolio_optimize(R, method = 'max_sharpe', resample = 3, block = 4, seed = 1))",
    r"(result = O.portfolio_optimize(R, method='max_sharpe', resample=3, block=4, seed=1))",
    r"(result = O.portfolio_optimize(R; method = "max_sharpe", resample = 3, block = 4, seed = 1))"),
  ef_lw_rf = teil(
    r"(portfolio_frontier(R, n = 15, cov = 'ledoit_wolf', upper = 0.7, risk_free = 1))",
    r"(result = O.portfolio_frontier(R, n=15, cov='ledoit_wolf', upper=0.7, risk_free=1))",
    r"(result = O.portfolio_frontier(R; n = 15, cov = "ledoit_wolf", upper = 0.7, risk_free = 1))", druck = TRUE),
  ro_jahr_umschlag = teil(
    r"(w <- portfolio_rolling(d2, c('a', 'b'), method = 'min_cvar', window = 1, every = 'year', upper = 0.8); list(w, attr(w, 'turnover'), attr(w, 'decision_rows')))",
    r"(w = O.portfolio_rolling(d2, ['a', 'b'], method='min_cvar', window=1, every='year', upper=0.8); result = [w, w.attrs['turnover'], w.attrs['decision_rows']])",
    r"(w = O.portfolio_rolling(d2, ["a", "b"]; method = "min_cvar", window = 1, every = "year", upper = 0.8); result = [w, SL.attrs(w)["turnover"], SL.attrs(w)["decision_rows"]])")),
  inp = list(R = R, d2 = d2))
ref_done()

ref_init("optimize", gruppe = "fehler")
TB("portfolio_optimize", "Meldungen und Warnungen von portfolio_optimize je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("po_ignored_equal",
    r"(portfolio_optimize(R, method = 'equal', upper = 0.5))",
    r"(result = O.portfolio_optimize(R, method='equal', upper=0.5))",
    r"(result = O.portfolio_optimize(R; method = "equal", upper = 0.5))", print = TRUE, inp = ein("optimize/po_ignored_equal", c("R"))),
  zeile("po_ignored_inverse_vol",
    r"(portfolio_optimize(R, method = 'inverse_vol', upper = 0.5))",
    r"(result = O.portfolio_optimize(R, method='inverse_vol', upper=0.5))",
    r"(result = O.portfolio_optimize(R; method = "inverse_vol", upper = 0.5))", print = TRUE, inp = ein("optimize/po_ignored_inverse_vol", c("R"))),
  zeile("po_ignored_risk_parity",
    r"(portfolio_optimize(R, method = 'risk_parity', upper = 0.5))",
    r"(result = O.portfolio_optimize(R, method='risk_parity', upper=0.5))",
    r"(result = O.portfolio_optimize(R; method = "risk_parity", upper = 0.5))", print = TRUE, inp = ein("optimize/po_ignored_risk_parity", c("R"))),
  zeile("po_ignored_hrp",
    r"(portfolio_optimize(R, method = 'hrp', upper = 0.5))",
    r"(result = O.portfolio_optimize(R, method='hrp', upper=0.5))",
    r"(result = O.portfolio_optimize(R; method = "hrp", upper = 0.5))", print = TRUE, inp = ein("optimize/po_ignored_hrp", c("R"))),
  zeile("po_flat_denoise",
    r"(portfolio_optimize(Rc, cov = 'denoise'))",
    r"(result = O.portfolio_optimize(Rc, cov='denoise'))",
    r"(result = O.portfolio_optimize(Rc; cov = "denoise"))", print = TRUE, inp = ein("optimize/po_flat_denoise", c("Rc"))),
  zeile("po_flat_err_hrp",
    r"(portfolio_optimize(Rc, method = 'hrp'))",
    r"(result = O.portfolio_optimize(Rc, method='hrp'))",
    r"(result = O.portfolio_optimize(Rc; method = "hrp"))", inp = ein("optimize/po_flat_err_hrp", c("Rc"))),
  zeile("po_df_dup",
    r"(portfolio_optimize(ddup))",
    r"(result = O.portfolio_optimize(ddup))",
    r"(result = O.portfolio_optimize(ddup))", inp = ein("optimize/po_df_dup", c("ddup"))),
  zeile("err_chr",
    r"(portfolio_optimize(R, lower = 'a'))",
    r"(result = O.portfolio_optimize(R, lower='a'))",
    r"(result = O.portfolio_optimize(R; lower = "a"))", inp = ein("optimize/err_chr", c("R"))),
  zeile("err_neg2",
    r"(portfolio_optimize(R, lower = c(-0.5, 0, -0.25)))",
    r"(result = O.portfolio_optimize(R, lower=[-0.5, 0, -0.25]))",
    r"(result = O.portfolio_optimize(R; lower = [-0.5, 0, -0.25]))", inp = ein("optimize/err_neg2", c("R"))),
  zeile("err_alpha5",
    r"(portfolio_optimize(R, method = 'min_cvar', alpha = 5))",
    r"(result = O.portfolio_optimize(R, method='min_cvar', alpha=5))",
    r"(result = O.portfolio_optimize(R; method = "min_cvar", alpha = 5))", inp = ein("optimize/err_alpha5", c("R"))),
  zeile("err_alpha0",
    r"(portfolio_optimize(R, alpha = 0))",
    r"(result = O.portfolio_optimize(R, alpha=0))",
    r"(result = O.portfolio_optimize(R; alpha = 0))", inp = ein("optimize/err_alpha0", c("R"))),
  zeile("err_mu_unknown",
    r"(portfolio_optimize(R4, method = 'max_sharpe', mu = c(A = 5, B = 6, C = 7, X = 8)))",
    r"(import pandas as pd
result = O.portfolio_optimize(R4, method='max_sharpe', mu=pd.Series({'A': 5, 'B': 6, 'C': 7, 'X': 8})))",
    r"(result = O.portfolio_optimize(R4; method = "max_sharpe", mu = SL.named("A" => 5, "B" => 6, "C" => 7, "X" => 8)))", inp = ein("optimize/err_mu_unknown", c("R4"))),
  zeile("err_mu_missing_mv",
    r"(portfolio_optimize(R4, method = 'mean_variance', mu = c(C = 5)))",
    r"(import pandas as pd
result = O.portfolio_optimize(R4, method='mean_variance', mu=pd.Series({'C': 5})))",
    r"(result = O.portfolio_optimize(R4; method = "mean_variance", mu = SL.named("C" => 5)))", inp = ein("optimize/err_mu_missing_mv", c("R4"))),
  zeile("err_mu_len",
    r"(portfolio_optimize(R4, method = 'max_sharpe', mu = c(5, 6)))",
    r"(result = O.portfolio_optimize(R4, method='max_sharpe', mu=[5, 6]))",
    r"(result = O.portfolio_optimize(R4; method = "max_sharpe", mu = [5, 6]))", inp = ein("optimize/err_mu_len", c("R4"))),
  zeile("err_mu_inf",
    r"(portfolio_optimize(R4, method = 'max_sharpe', mu = c(5, 6, Inf, 8)))",
    r"(import math
result = O.portfolio_optimize(R4, method='max_sharpe', mu=[5, 6, math.inf, 8]))",
    r"(result = O.portfolio_optimize(R4; method = "max_sharpe", mu = [5, 6, Inf, 8]))", inp = ein("optimize/err_mu_inf", c("R4"))),
  zeile("err_budget",
    r"(portfolio_optimize(R, method = 'risk_parity', budget = c(1, -1, 0.5)))",
    r"(result = O.portfolio_optimize(R, method='risk_parity', budget=[1, -1, 0.5]))",
    r"(result = O.portfolio_optimize(R; method = "risk_parity", budget = [1, -1, 0.5]))", inp = ein("optimize/err_budget", c("R"))),
  zeile("err_inf",
    r"(portfolio_optimize(Rinf))",
    r"(result = O.portfolio_optimize(Rinf))",
    r"(result = O.portfolio_optimize(Rinf))", inp = ein("optimize/err_inf", c("Rinf"))),
  zeile("err_assets",
    r"(portfolio_optimize(R, assets = c('aktien', 'gold')))",
    r"(result = O.portfolio_optimize(R, assets=['aktien', 'gold']))",
    r"(result = O.portfolio_optimize(R; assets = ["aktien", "gold"]))", inp = ein("optimize/err_assets", c("R"))),
  zeile("err_nonnum",
    r"(portfolio_optimize(matrix(letters[1:20], 10)))",
    r"(import numpy as np
result = O.portfolio_optimize(np.array([[chr(97 + i + 10 * j) for j in range(2)] for i in range(10)], dtype=object)))",
    r"(result = O.portfolio_optimize(reshape([string(c) for c in "abcdefghijklmnopqrst"], 10, 2)))", inp = ein("optimize/err_nonnum", c()))))
TB("portfolio_risk_contributions", "Meldungen und Warnungen von portfolio_risk_contributions je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("rc_err_unknown_df",
    r"(portfolio_risk_contributions(d, c(aktien = 0.5, bar = 0.5)))",
    r"(import pandas as pd
result = O.portfolio_risk_contributions(d, pd.Series({'aktien': 0.5, 'bar': 0.5})))",
    r"(result = O.portfolio_risk_contributions(d, SL.named("aktien" => 0.5, "bar" => 0.5)))", inp = ein("optimize/rc_err_unknown_df", c("d"))),
  zeile("rc_err_alpha",
    r"(portfolio_risk_contributions(R4, c(A = 0.5, B = 0.5), measure = 'cvar', alpha = 0.95))",
    r"(import pandas as pd
result = O.portfolio_risk_contributions(R4, pd.Series({'A': 0.5, 'B': 0.5}), measure='cvar', alpha=0.95))",
    r"(result = O.portfolio_risk_contributions(R4, SL.named("A" => 0.5, "B" => 0.5); measure = "cvar", alpha = 0.95))", inp = ein("optimize/rc_err_alpha", c("R4"))),
  zeile("rc_err_na",
    r"(portfolio_risk_contributions(R4, c(A = 0.5, B = NA)))",
    r"(import pandas as pd, math
result = O.portfolio_risk_contributions(R4, pd.Series({'A': 0.5, 'B': simlev._r.fmt.NA_REAL})))",
    r"(result = O.portfolio_risk_contributions(R4, SL.named("A" => 0.5, "B" => SL.NA)))", inp = ein("optimize/rc_err_na", c("R4")))))
TB("portfolio_rolling", "Meldungen und Warnungen von portfolio_rolling je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("ro_fail",   # seit 1.6.4 ganze Jahre: statt window = 0.5 ein Kurs je 61 Tage (5 Monatsrenditen je Jahr)
    r"(w <- portfolio_rolling(d2[seq(1, nrow(d2), by = 61), ], c('a', 'b'), window = 1, frequency = 'month'); list(w, attr(w, 'failed_dates')))",
    r"(w = O.portfolio_rolling(d2.iloc[::61].reset_index(drop=True), ['a', 'b'], window=1, frequency='month'); result = [w, w.attrs['failed_dates']])",
    r"(w = O.portfolio_rolling(SL.rows(d2, 1:61:SL.nrow(d2)), ["a", "b"]; window = 1, frequency = "month"); result = [w, SL.attrs(w)["failed_dates"]])", inp = ein("optimize/ro_fail", c("d2"))),
  zeile("ro_err_window_frac",   # seit 1.6.4 Fehler (bis 1.6.3 Fall ro_fail)
    r"(portfolio_rolling(d2, c('a', 'b'), window = 0.5, frequency = 'month'))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b'], window=0.5, frequency='month'))",
    r"(result = O.portfolio_rolling(d2, ["a", "b"]; window = 0.5, frequency = "month"))", inp = ein("optimize/ro_fail", c("d2"))),
  zeile("ro_err_method",
    r"(portfolio_rolling(d2, c('a', 'b'), method = 'min_varianze', window = 2))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b'], method='min_varianze', window=2))",
    r"(result = O.portfolio_rolling(d2, ["a", "b"]; method = "min_varianze", window = 2))", inp = ein("optimize/ro_err_method", c("d2"))),
  zeile("ro_err_arg",
    r"(portfolio_rolling(d2, c('a', 'b'), window = 2, uper = 0.5))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b'], window=2, uper=0.5))",
    r"(result = O.portfolio_rolling(d2, ["a", "b"]; window = 2, uper = 0.5))", inp = ein("optimize/ro_err_arg", c("d2"))),
  zeile("ro_err_df",
    r"(portfolio_rolling(R, c('aktien'), window = 2))",
    r"(result = O.portfolio_rolling(R, ['aktien'], window=2))",
    r"(result = O.portfolio_rolling(R, ["aktien"]; window = 2))", inp = ein("optimize/ro_err_df", c("R"))),
  zeile("ro_err_cols",
    r"(portfolio_rolling(d2, c('a', 'z'), window = 2))",
    r"(result = O.portfolio_rolling(d2, ['a', 'z'], window=2))",
    r"(result = O.portfolio_rolling(d2, ["a", "z"]; window = 2))", inp = ein("optimize/ro_err_cols", c("d2"))),
  zeile("ro_err_short",
    r"(portfolio_rolling(d2, c('a', 'b'), window = 5))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b'], window=5))",
    r"(result = O.portfolio_rolling(d2, ["a", "b"]; window = 5))", inp = ein("optimize/ro_err_short", c("d2"))),
  # seit 1.6.6: Fenster in Perioden von frequency (bei "day" gemeinsame Handelstage), filled mit unsortierten Zeilen
  zeile("ro_periods_day",
    r"(portfolio_rolling(d2, c('a', 'b'), method = 'inverse_vol', periods = 60, every = 'quarter', frequency = 'day'))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b'], method='inverse_vol', periods=60, every='quarter', frequency='day'))",
    r"(result = O.portfolio_rolling(d2, ["a", "b"]; method = "inverse_vol", periods = 60, every = "quarter", frequency = "day"))", inp = ein("optimize/ro_periods", c("d2"))),
  zeile("ro_periods_week",
    r"(portfolio_rolling(d2, c('a', 'b', 'c'), method = 'min_variance', periods = 52, every = 'quarter', frequency = 'week'))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b', 'c'], method='min_variance', periods=52, every='quarter', frequency='week'))",
    r"(result = O.portfolio_rolling(d2, ["a", "b", "c"]; method = "min_variance", periods = 52, every = "quarter", frequency = "week"))", inp = ein("optimize/ro_periods", c("d2"))),
  zeile("ro_periods_month",
    r"(portfolio_rolling(d2, c('a', 'b'), method = 'inverse_vol', periods = 12, every = 'quarter', frequency = 'month'))",
    r"(result = O.portfolio_rolling(d2, ['a', 'b'], method='inverse_vol', periods=12, every='quarter', frequency='month'))",
    r"(result = O.portfolio_rolling(d2, ["a", "b"]; method = "inverse_vol", periods = 12, every = "quarter", frequency = "month"))", inp = ein("optimize/ro_periods", c("d2"))),
  zeile("ro_periods_filled",
    r"(d <- d3; attr(d, 'filled') <- cbind(a = fa3, b = fa3)
portfolio_rolling(d, c('a', 'b'), method = 'inverse_vol', periods = 60, every = 'quarter', frequency = 'day'))",
    r"(import numpy as np, pandas as pd
d = d3.copy(); d.attrs['filled'] = pd.DataFrame({'a': np.asarray(fa3, dtype=bool), 'b': np.asarray(fa3, dtype=bool)})
result = O.portfolio_rolling(d, ['a', 'b'], method='inverse_vol', periods=60, every='quarter', frequency='day'))",
    r"(d = deepcopy(d3); SL.attrs(d)["filled"] = SL.RFrame("a" => Bool.(fa3), "b" => Bool.(fa3))
result = O.portfolio_rolling(d, ["a", "b"]; method = "inverse_vol", periods = 60, every = "quarter", frequency = "day"))", inp = ein("optimize/ro_periods", c("d3", "fa3"))),
  zeile("ro_periods_filled_unsortiert",
    r"(d <- d3[o3, ]; attr(d, 'filled') <- cbind(a = fa3[o3], b = fa3[o3])
portfolio_rolling(d, c('a', 'b'), method = 'inverse_vol', periods = 60, every = 'quarter', frequency = 'day'))",
    r"(import numpy as np, pandas as pd
oo = np.asarray(o3, dtype=np.int64) - 1; d = d3.iloc[oo].reset_index(drop=True); f = np.asarray(fa3, dtype=bool)[oo]
d.attrs['filled'] = pd.DataFrame({'a': f, 'b': f})
result = O.portfolio_rolling(d, ['a', 'b'], method='inverse_vol', periods=60, every='quarter', frequency='day'))",
    r"(oo = Int.(o3); d = SL.rows(d3, oo); f = Bool.(fa3)[oo]; SL.attrs(d)["filled"] = SL.RFrame("a" => f, "b" => f)
result = O.portfolio_rolling(d, ["a", "b"]; method = "inverse_vol", periods = 60, every = "quarter", frequency = "day"))", inp = ein("optimize/ro_periods", c("d3", "fa3", "o3")))))
TB("portfolio_cpcv", "Meldungen und Warnungen von portfolio_cpcv je Zeile (Eingabe -> Meldung bzw. Wert mit Warnung)", vor = VOR, zeilen = list(
  zeile("cp_partial",
    r"(portfolio_cpcv(R, methods = list(eq = list(method = 'equal'), bad = list(method = 'min_variance', upper = 0.2)), n_groups = 3, test_groups = 1))",
    r"(result = O.portfolio_cpcv(R, methods={'eq': {'method': 'equal'}, 'bad': {'method': 'min_variance', 'upper': 0.2}}, n_groups=3, test_groups=1))",
    r"(result = O.portfolio_cpcv(R; methods = SL.RList("eq" => SL.RList("method" => "equal"), "bad" => SL.RList("method" => "min_variance", "upper" => 0.2)), n_groups = 3, test_groups = 1))", print = TRUE, inp = ein("optimize/cp_partial", c("R"))),
  zeile("cp_warn26",
    r"(portfolio_cpcv(R, methods = list(a = list(upper = 26), b = list(method = 'equal')), n_groups = 3, test_groups = 1))",
    r"(result = O.portfolio_cpcv(R, methods={'a': {'upper': 26}, 'b': {'method': 'equal'}}, n_groups=3, test_groups=1))",
    r"(result = O.portfolio_cpcv(R; methods = SL.RList("a" => SL.RList("upper" => 26), "b" => SL.RList("method" => "equal")), n_groups = 3, test_groups = 1))", print = TRUE, inp = ein("optimize/cp_warn26", c("R"))),
  zeile("cp_err_allfail",
    r"(portfolio_cpcv(R, methods = list(a = list(method = 'min_variance', upper = 0.2))))",
    r"(result = O.portfolio_cpcv(R, methods={'a': {'method': 'min_variance', 'upper': 0.2}}))",
    r"(result = O.portfolio_cpcv(R; methods = SL.RList("a" => SL.RList("method" => "min_variance", "upper" => 0.2))))", inp = ein("optimize/cp_err_allfail", c("R"))),
  zeile("cp_err_method",
    r"(portfolio_cpcv(R, methods = c('equal', 'min_varianze')))",
    r"(result = O.portfolio_cpcv(R, methods=['equal', 'min_varianze']))",
    r"(result = O.portfolio_cpcv(R; methods = ["equal", "min_varianze"]))", inp = ein("optimize/cp_err_method", c("R"))),
  zeile("cp_err_groups",
    r"(portfolio_cpcv(R, n_groups = 3, test_groups = 3))",
    r"(result = O.portfolio_cpcv(R, n_groups=3, test_groups=3))",
    r"(result = O.portfolio_cpcv(R; n_groups = 3, test_groups = 3))", inp = ein("optimize/cp_err_groups", c("R"))),
  zeile("cp_err_ng",
    r"(portfolio_cpcv(R, n_groups = 2.5))",
    r"(result = O.portfolio_cpcv(R, n_groups=2.5))",
    r"(result = O.portfolio_cpcv(R; n_groups = 2.5))", inp = ein("optimize/cp_err_ng", c("R"))),
  zeile("cp_err_arg",
    r"(portfolio_cpcv(R, methods = list(a = list(method = 'equal', foo = 1))))",
    r"(result = O.portfolio_cpcv(R, methods={'a': {'method': 'equal', 'foo': 1}}))",
    r"(result = O.portfolio_cpcv(R; methods = SL.RList("a" => SL.RList("method" => "equal", "foo" => 1))))", inp = ein("optimize/cp_err_arg", c("R"))),
  zeile("cp_err_list",
    r"(portfolio_cpcv(R, methods = list(list(method = 'equal'))))",
    r"(result = O.portfolio_cpcv(R, methods=[{'method': 'equal'}]))",
    r"(result = O.portfolio_cpcv(R; methods = [SL.RList("method" => "equal")]))", inp = ein("optimize/cp_err_list", c("R"))),
  zeile("cp_err_entry",
    r"(portfolio_cpcv(R, methods = list(a = 'equal')))",
    r"(result = O.portfolio_cpcv(R, methods={'a': 'equal'}))",
    r"(result = O.portfolio_cpcv(R; methods = SL.RList("a" => "equal")))", inp = ein("optimize/cp_err_entry", c("R")))))
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Grenzfälle der Portfolio-Schätzer, der Effizienzgrenze und der Periodenrenditen (seit 1.7.0; Erwartung mit dem Stand
# vor dem Umzug der Rechnungen in den gemeinsamen Kern erzeugt). Eigene Zufallsfolge, die Fälle davor bleiben unverändert.
# ════════════════════════════════════════════════════════════════════════════════════════════════════
VOR <- list(r = r"()",
            py = r"(from namensraum import namensraum; O = namensraum('_pz_por', '_por_optimize')
from simlev import _por_optimize_core as C)",
            jl = r"(O = SL.Optimize; C = SL.OptimizeCore)")
set.seed(176)
R14 <- matrix(rnorm(60 * 4, c(0.002, 0.001, 5e-4, 1e-4), c(0.03, 0.02, 0.01, 0.005)), 60, byrow = TRUE)
colnames(R14) <- c("a", "b", "c", "d")
Rk14 <- cbind(R14[, 1:2], k = 0.001)
Rw14 <- R14[1:5, ]
S2 <- matrix(c(0.04, 0.01, 0.01, 0.02), 2); S3 <- matrix(c(0.04, 0.01, 0.01, 0.01, 0.04, 0.01, 0.01, 0.01, 0.04), 3)
set.seed(177); n14 <- 700
dp14 <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n14))
dp14$a <- 100 * cumprod(1 + rnorm(n14, 4e-4, 0.01)); dp14$b <- 100 * cumprod(1 + rnorm(n14, 2e-4, 0.006))
dp14$c <- 100 * cumprod(1 + rnorm(n14, 1e-4, 0.003))
dg14 <- dp14[!(format(dp14$date, "%Y-%m") %in% c("2018-04", "2019-02")) & as.integer(format(dp14$date, "%u")) < 6, ]
fl14 <- matrix(as.integer(format(dp14$date, "%u")) >= 6, n14, 3, dimnames = list(NULL, c("a", "b", "c")))
K14 <- list(R14 = R14, Rk14 = Rk14, Rw14 = Rw14, S2 = S2, S3 = S3, dp14 = dp14, dg14 = dg14, fl14 = fl14)
ref_init("optimize", gruppe = "gleichlauf")
SZ("schaetzer_raender", ".opt_cov je Schätzer mit N = 1, N = 2, N > T, konstanter Spalte (Skala 1e160 nur sample); .risk_parity mit ungleichem Budget und N = 2; .hrp mit N = 2, 3 und gleichen Abständen; .cvar_hist mit genau einem Wert im Rand; .front_best ohne Sharpe", vor = VOR, teile = list(
  cov_raender = teil(
    r"(unlist(lapply(c('sample', 'ledoit_wolf', 'ewma', 'denoise', 'gerber', 'gerber_a1'), function(ty) c(if (ty != 'ledoit_wolf') list(SimLev:::.opt_cov(R14[, 1, drop = FALSE], ty)), list(SimLev:::.opt_cov(R14[, 1:2], ty), SimLev:::.opt_cov(Rw14, ty), SimLev:::.opt_cov(Rk14, ty)), if (ty == 'sample') list(SimLev:::.opt_cov(R14 * 1e160, ty)))), recursive = FALSE))",
    r"(result = [y for ty in ['sample', 'ledoit_wolf', 'ewma', 'denoise', 'gerber', 'gerber_a1'] for y in ((O._opt_cov(R14.iloc[:, :1], ty),) if ty != 'ledoit_wolf' else ()) + (O._opt_cov(R14.iloc[:, :2], ty), O._opt_cov(Rw14, ty), O._opt_cov(Rk14, ty)) + ((O._opt_cov(R14 * 1e160, ty),) if ty == 'sample' else ())])",
    r"(sub(c) = SL.NamedMat(R14.data[:, c]; colnames = R14.colnames[c])
result = [y for ty in ["sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1"] for y in ((ty != "ledoit_wolf" ? (O._opt_cov(sub(1:1), ty),) : ())..., O._opt_cov(sub(1:2), ty), O._opt_cov(Rw14, ty), O._opt_cov(Rk14, ty), (ty == "sample" ? (O._opt_cov(SL.NamedMat(R14.data .* 1e160; colnames = R14.colnames), ty),) : ())...)])"),
  rp_hrp = teil(
    r"(list(SimLev:::.risk_parity(S2, c(0.8, 0.2)), SimLev:::.risk_parity(S3, c(1, 2, 3) / 6), SimLev:::.hrp(S2), SimLev:::.hrp(S3), SimLev:::.hrp(diag(c(0.01, 0.04, 0.09)))))",
    r"(result = [O._risk_parity(S2, np.array([0.8, 0.2])), O._risk_parity(S3, np.array([1, 2, 3]) / 6), O._hrp(S2), O._hrp(S3), O._hrp(np.diag([0.01, 0.04, 0.09]))])",
    r"(result = [O._risk_parity(S2, [0.8, 0.2]), O._risk_parity(S3, [1, 2, 3] ./ 6), O._hrp(S2), O._hrp(S3), O._hrp([0.01 0 0; 0 0.04 0; 0 0 0.09])])"),
  cvar_eins = teil(
    r"(list(SimLev:::.cvar_hist(c(0.01, -0.02, 0.03, -0.05, 0.02), 0.2), SimLev:::.cvar_hist(c(0.01, -0.02, 0.03, -0.05, 0.02), 0.05), SimLev:::.cvar_hist(c(-0.01, -0.01, -0.01, 0.02), 0.25)))",
    r"(result = [O._cvar_hist(np.array([0.01, -0.02, 0.03, -0.05, 0.02]), 0.2), O._cvar_hist(np.array([0.01, -0.02, 0.03, -0.05, 0.02]), 0.05), O._cvar_hist(np.array([-0.01, -0.01, -0.01, 0.02]), 0.25)])",
    r"(result = [O._cvar_hist([0.01, -0.02, 0.03, -0.05, 0.02], 0.2), O._cvar_hist([0.01, -0.02, 0.03, -0.05, 0.02], 0.05), O._cvar_hist([-0.01, -0.01, -0.01, 0.02], 0.25)])")),
  inp = K14[c("R14", "Rk14", "Rw14", "S2", "S3")])
SZ("optimierung_raender", "portfolio_optimize je Verfahren mit Grenzen ungleich [0, 1] und singulärer Kovarianz; portfolio_frontier mit doppelten Punkten und Volatilität fast 0; portfolio_risk_contributions (cvar) mit Gewicht 0; portfolio_cpcv mit purge/embargo über der Gruppe und test_groups = 1", vor = VOR, teile = list(
  po_grenzen = teil(
    r"(lapply(c('min_variance', 'max_sharpe', 'mean_variance', 'max_diversification', 'min_cvar', 'min_cdar'), function(m) portfolio_optimize(R14, method = m, lower = c(a = 0.1, b = 0, c = 0.05, d = 0), upper = 0.6)))",
    r"(result = [O.portfolio_optimize(R14, method=m, lower={'a': 0.1, 'b': 0, 'c': 0.05, 'd': 0}, upper=0.6) for m in ['min_variance', 'max_sharpe', 'mean_variance', 'max_diversification', 'min_cvar', 'min_cdar']])",
    r"(result = [O.portfolio_optimize(R14; method = m, lower = SL.named("a" => 0.1, "b" => 0, "c" => 0.05, "d" => 0), upper = 0.6) for m in ["min_variance", "max_sharpe", "mean_variance", "max_diversification", "min_cvar", "min_cdar"]])"),
  po_singulaer = teil(
    r"(Rs <- cbind(R14[, 1:2], s = R14[, 1] * 0.5 + R14[, 2] * 0.5); list(portfolio_optimize(Rs, method = 'min_variance'), portfolio_optimize(Rs, method = 'max_sharpe', upper = 0.5)))",
    r"(Rs = R14.iloc[:, :2].assign(s=R14['a'] * 0.5 + R14['b'] * 0.5)
result = [O.portfolio_optimize(Rs, method='min_variance'), O.portfolio_optimize(Rs, method='max_sharpe', upper=0.5)])",
    r"(Rs = SL.NamedMat(hcat(R14.data[:, 1:2], R14.data[:, 1] .* 0.5 .+ R14.data[:, 2] .* 0.5); colnames = ["a", "b", "s"])
result = [O.portfolio_optimize(Rs; method = "min_variance"), O.portfolio_optimize(Rs; method = "max_sharpe", upper = 0.5)])"),
  ef_raender = teil(
    r"(list(portfolio_frontier(cbind(R14[, 1:2], a2 = R14[, 1]), n = 6), portfolio_frontier(Rk14, n = 5, upper = 0.8)))",
    r"(result = [O.portfolio_frontier(R14.iloc[:, :2].assign(a2=R14['a']), n=6), O.portfolio_frontier(Rk14, n=5, upper=0.8)])",
    r"(result = [O.portfolio_frontier(SL.NamedMat(R14.data[:, [1, 2, 1]]; colnames = ["a", "b", "a2"]); n = 6), O.portfolio_frontier(Rk14; n = 5, upper = 0.8)])"),
  rc_cvar0 = teil(
    r"(list(portfolio_risk_contributions(R14, c(a = 0.5, b = 0, c = 0.5, d = 0), measure = 'cvar', alpha = 0.1), portfolio_risk_contributions(R14, c(a = 0, b = 1, c = 0, d = 0), measure = 'cvar')))",
    r"(result = [O.portfolio_risk_contributions(R14, {'a': 0.5, 'b': 0, 'c': 0.5, 'd': 0}, measure='cvar', alpha=0.1), O.portfolio_risk_contributions(R14, {'a': 0, 'b': 1, 'c': 0, 'd': 0}, measure='cvar')])",
    r"(result = [O.portfolio_risk_contributions(R14, SL.named("a" => 0.5, "b" => 0, "c" => 0.5, "d" => 0); measure = "cvar", alpha = 0.1), O.portfolio_risk_contributions(R14, SL.named("a" => 0, "b" => 1, "c" => 0, "d" => 0); measure = "cvar")])"),
  cpcv_raender = teil(
    r"(list(portfolio_cpcv(R14, methods = c('equal', 'min_variance'), n_groups = 5, test_groups = 1, purge = 15, embargo = 14), portfolio_cpcv(R14, methods = c('inverse_vol', 'max_sharpe'), n_groups = 4, test_groups = 1, purge = 0, embargo = 0)))",
    r"(result = [O.portfolio_cpcv(R14, methods=['equal', 'min_variance'], n_groups=5, test_groups=1, purge=15, embargo=14), O.portfolio_cpcv(R14, methods=['inverse_vol', 'max_sharpe'], n_groups=4, test_groups=1, purge=0, embargo=0)])",
    r"(result = [O.portfolio_cpcv(R14; methods = ["equal", "min_variance"], n_groups = 5, test_groups = 1, purge = 15, embargo = 14), O.portfolio_cpcv(R14; methods = ["inverse_vol", "max_sharpe"], n_groups = 4, test_groups = 1, purge = 0, embargo = 0)])")),
  inp = K14[c("R14", "Rk14")])
SZ("periodenrenditen_raender", ".opt_returns mit periods-Lücken je day/week/month; portfolio_rolling mit periods über der Zahl der Enden und day mit filled", vor = VOR, teile = list(
  optret_luecken = teil(
    r"(lapply(c('day', 'week', 'month'), function(f) SimLev:::.opt_returns(dg14, c('a', 'b'), f)))",
    r"(result = [O._opt_returns(dg14, ['a', 'b'], f) for f in ['day', 'week', 'month']])",
    r"(result = [O._opt_returns(dg14, ["a", "b"], f) for f in ["day", "week", "month"]])"),
  roll_periods = teil(
    r"(list(portfolio_rolling(dp14, c('a', 'b', 'c'), method = 'min_variance', frequency = 'month', periods = 12), portfolio_rolling(dp14, c('a', 'b'), method = 'inverse_vol', every = 'quarter', frequency = 'week', periods = 30)))",
    r"(result = [O.portfolio_rolling(dp14, ['a', 'b', 'c'], method='min_variance', frequency='month', periods=12), O.portfolio_rolling(dp14, ['a', 'b'], method='inverse_vol', every='quarter', frequency='week', periods=30)])",
    r"(result = [O.portfolio_rolling(dp14, ["a", "b", "c"]; method = "min_variance", frequency = "month", periods = 12), O.portfolio_rolling(dp14, ["a", "b"]; method = "inverse_vol", every = "quarter", frequency = "week", periods = 30)])"),
  roll_day_filled = teil(
    r"(dd <- dp14; attr(dd, 'filled') <- fl14; portfolio_rolling(dd, c('a', 'b', 'c'), method = 'risk_parity', frequency = 'day', periods = 120))",
    r"(dd = dp14.copy(); dd.attrs['filled'] = pd.DataFrame(fl14, columns=['a', 'b', 'c'])
result = O.portfolio_rolling(dd, ['a', 'b', 'c'], method='risk_parity', frequency='day', periods=120))",
    r"(dd = deepcopy(dp14); SL.attrs(dd)["filled"] = SL.RFrame("a" => fl14[:, 1], "b" => fl14[:, 2], "c" => fl14[:, 3])
result = O.portfolio_rolling(dd, ["a", "b", "c"]; method = "risk_parity", frequency = "day", periods = 120))")),
  inp = K14[c("dp14", "dg14", "fl14")])
ref_done()
ref_init("optimize", gruppe = "fehler")
TB(".opt_cov_eine_spalte", ".opt_cov ledoit_wolf mit einer Spalte, Schätzer mit Skala 1e160, portfolio_rolling mit periods über der Zahl der Enden", vor = VOR, zeilen = list(
  zeile("cov_lw_n1",
    r"(SimLev:::.opt_cov(R14[, 1, drop = FALSE], 'ledoit_wolf'))",
    r"(result = O._opt_cov(R14.iloc[:, :1], 'ledoit_wolf'))",
    r"(result = O._opt_cov(SL.NamedMat(R14.data[:, 1:1]; colnames = R14.colnames[1:1]), "ledoit_wolf"))"),
  zeile("cov_lw_1e160",
    r"(SimLev:::.opt_cov(R14 * 1e160, 'ledoit_wolf'))",
    r"(result = O._opt_cov(R14 * 1e160, 'ledoit_wolf'))",
    r"(result = O._opt_cov(SL.NamedMat(R14.data .* 1e160; colnames = R14.colnames), "ledoit_wolf"))"),
  zeile("cov_denoise_1e160",
    r"(SimLev:::.opt_cov(R14 * 1e160, 'denoise'))",
    r"(result = O._opt_cov(R14 * 1e160, 'denoise'))",
    r"(result = O._opt_cov(SL.NamedMat(R14.data .* 1e160; colnames = R14.colnames), "denoise"))"),
  zeile("cov_ewma_1e160",
    r"(SimLev:::.opt_cov(R14 * 1e160, 'ewma'))",
    r"(result = O._opt_cov(R14 * 1e160, 'ewma'))",
    r"(result = O._opt_cov(SL.NamedMat(R14.data .* 1e160; colnames = R14.colnames), "ewma"))"),
  zeile("cov_gerber_1e160",
    r"(SimLev:::.opt_cov(R14 * 1e160, 'gerber'))",
    r"(result = O._opt_cov(R14 * 1e160, 'gerber'))",
    r"(result = O._opt_cov(SL.NamedMat(R14.data .* 1e160; colnames = R14.colnames), "gerber"))"),
  zeile("cov_gerber_a1_1e160",
    r"(SimLev:::.opt_cov(R14 * 1e160, 'gerber_a1'))",
    r"(result = O._opt_cov(R14 * 1e160, 'gerber_a1'))",
    r"(result = O._opt_cov(SL.NamedMat(R14.data .* 1e160; colnames = R14.colnames), "gerber_a1"))"),
  zeile("roll_periods_lang",
    r"(portfolio_rolling(dp14, c('a', 'b', 'c'), method = 'min_variance', frequency = 'month', periods = 40))",
    r"(result = O.portfolio_rolling(dp14, ['a', 'b', 'c'], method='min_variance', frequency='month', periods=40))",
    r"(result = O.portfolio_rolling(dp14, ["a", "b", "c"]; method = "min_variance", frequency = "month", periods = 40))")), inp = K14[c("R14", "dp14")])
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Kennzahlen und Randfälle der Portfolio-Schätzer (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug von .opt_cov,
# .risk_parity, .hrp, .opt_summary, portfolio_risk_contributions und portfolio_cpcv in den gemeinsamen Kern erzeugt).
# Eigene Zufallsfolge, die Fälle davor bleiben unverändert.
# ════════════════════════════════════════════════════════════════════════════════════════════════════
VOR15 <- list(r = r"()",
              py = r"(import numpy as np
import pandas as pd
import simlev
from namensraum import namensraum; O = namensraum('_pz_por', '_por_optimize'))",
              jl = r"(O = SL.Optimize)")
set.seed(178)
R15 <- matrix(rnorm(80 * 3, c(0.002, 0.001, 5e-4), c(0.03, 0.02, 0.01)), 80, byrow = TRUE)
colnames(R15) <- c("a", "b", "c")
Rf15 <- cbind(a = rep(0.01, 30), b = rep(0.02, 30))
Rz15 <- cbind(a = rep(0, 30), b = rep(0, 30))
K15 <- list(R15 = R15, Rf15 = Rf15, Rz15 = Rz15)
ref_init("optimize", gruppe = "gleichlauf")
SZ("kennzahlen_raender", ".opt_summary direkt (auch ohne Schwankung, mit Warnung); portfolio_optimize mit cov gerber_a1 für risk_parity und hrp; portfolio_cpcv mit gleichwertigen Verfahren (Gleichstand in best_share, Namen verschiedener Kollation); .opt_cov denoise mit Varianz 0", vor = VOR15, teile = list(
  summary_direkt = teil(
    r"(list(SimLev:::.opt_summary(c(a = 0.4, b = 0.3, c = 0.3), R15, 52, 'sample', 2, 0.05), SimLev:::.opt_summary(c(a = 0.5, b = 0.5), Rf15, 12, 'sample', 0, 0.1)))",
    r"(result = [O._opt_summary(pd.Series([0.4, 0.3, 0.3], index=['a', 'b', 'c']), R15, 52, 'sample', 2, 0.05), O._opt_summary(pd.Series([0.5, 0.5], index=['a', 'b']), Rf15, 12, 'sample', 0, 0.1)])",
    r"(result = [O._opt_summary([0.4, 0.3, 0.3], R15.data, R15.colnames, 52, "sample", 2, 0.05), O._opt_summary([0.5, 0.5], Rf15.data, Rf15.colnames, 12, "sample", 0, 0.1)])"),
  gerber_a1 = teil(
    r"(list(portfolio_optimize(R15, method = 'risk_parity', cov = 'gerber_a1'), portfolio_optimize(R15, method = 'hrp', cov = 'gerber_a1')))",
    r"(result = [O.portfolio_optimize(R15, method='risk_parity', cov='gerber_a1'), O.portfolio_optimize(R15, method='hrp', cov='gerber_a1')])",
    r"(result = [O.portfolio_optimize(R15; method = "risk_parity", cov = "gerber_a1"), O.portfolio_optimize(R15; method = "hrp", cov = "gerber_a1")])"),
  cpcv_gleichstand = teil(
    r"(portfolio_cpcv(R15, methods = list(B = list(method = 'equal'), a = list(method = 'equal'), m = list(method = 'min_variance')), n_groups = 4, test_groups = 2, purge = 1, embargo = 3))",
    r"(result = O.portfolio_cpcv(R15, methods={'B': {'method': 'equal'}, 'a': {'method': 'equal'}, 'm': {'method': 'min_variance'}}, n_groups=4, test_groups=2, purge=1, embargo=3))",
    r"(result = O.portfolio_cpcv(R15; methods = SL.RList("B" => SL.RList("method" => "equal"), "a" => SL.RList("method" => "equal"), "m" => SL.RList("method" => "min_variance")), n_groups = 4, test_groups = 2, purge = 1, embargo = 3))"),
  denoise_null = teil(
    r"(SimLev:::.opt_cov(R15 * 1e-160, 'denoise'))",
    r"(result = O._opt_cov(R15 * 1e-160, 'denoise'))",
    r"(result = O._opt_cov(SL.NamedMat(R15.data .* 1e-160; colnames = R15.colnames), "denoise"))")),
  inp = K15[c("R15", "Rf15")])
ref_done()
ref_init("optimize", gruppe = "fehler")
TB("kennzahlen_meldungen", "portfolio_cpcv mit n_groups >= Zahl der Perioden; portfolio_risk_contributions ohne Schwankung (volatility, cvar); .cvar_hist/.cdar_hist mit NA; .opt_cov denoise mit subnormaler Varianz", vor = VOR15, zeilen = list(
  zeile("cp_ng_gleich_t",
    r"(portfolio_cpcv(R15[1:12, ], methods = 'equal', n_groups = 12, test_groups = 1, purge = 0, embargo = 0))",
    r"(result = O.portfolio_cpcv(R15.iloc[:12, :], methods='equal', n_groups=12, test_groups=1, purge=0, embargo=0))",
    r"(result = O.portfolio_cpcv(SL.NamedMat(R15.data[1:12, :]; colnames = R15.colnames); methods = "equal", n_groups = 12, test_groups = 1, purge = 0, embargo = 0))"),
  zeile("rc_flach_vol",
    r"(portfolio_risk_contributions(Rf15, c(a = 0.5, b = 0.5)))",
    r"(result = O.portfolio_risk_contributions(Rf15, pd.Series({'a': 0.5, 'b': 0.5})))",
    r"(result = O.portfolio_risk_contributions(Rf15, SL.named("a" => 0.5, "b" => 0.5)))"),
  zeile("rc_null_cvar",
    r"(portfolio_risk_contributions(Rz15, c(a = 0.5, b = 0.5), measure = 'cvar'))",
    r"(result = O.portfolio_risk_contributions(Rz15, pd.Series({'a': 0.5, 'b': 0.5}), measure='cvar'))",
    r"(result = O.portfolio_risk_contributions(Rz15, SL.named("a" => 0.5, "b" => 0.5); measure = "cvar"))"),
  zeile("cvar_na",
    r"(SimLev:::.cvar_hist(c(0.01, NA, -0.02), 0.05))",
    r"(result = O._cvar_hist(np.array([0.01, simlev._r.fmt.NA_REAL, -0.02]), 0.05))",
    r"(result = O._cvar_hist([0.01, SL.NA, -0.02], 0.05))"),
  zeile("cdar_nan",
    r"(SimLev:::.cdar_hist(c(0.01, NaN, -0.02), 0.05))",
    r"(result = O._cdar_hist(np.array([0.01, np.nan, -0.02]), 0.05))",
    r"(result = O._cdar_hist([0.01, NaN, -0.02], 0.05))"),
  zeile("cov_denoise_subnormal",
    r"(SimLev:::.opt_cov(R15 * 1e-156, 'denoise'))",
    r"(result = O._opt_cov(R15 * 1e-156, 'denoise'))",
    r"(result = O._opt_cov(SL.NamedMat(R15.data .* 1e-156; colnames = R15.colnames), "denoise"))")), inp = K15[c("R15", "Rf15", "Rz15")])
ref_done()

# ════════════════════════════════════════════════════════════════════════════════════════════════════
# Gewichte und Effizienzgrenze (seit 1.7.0; Erwartung mit dem Stand vor dem Umzug von .opt_core, portfolio_frontier,
# .front_best, .front_flat und .opt_flat in den gemeinsamen Kern erzeugt). Eigene Zufallsfolge, die Fälle davor bleiben
# unverändert.
# ════════════════════════════════════════════════════════════════════════════════════════════════════
set.seed(179)
R16 <- matrix(rnorm(80 * 4, c(0.002, 0.001, 5e-4, 1e-4), c(0.03, 0.02, 0.01, 0.005)), 80, byrow = TRUE)
colnames(R16) <- c("a", "b", "c", "d")
Rk16 <- cbind(R16[, 1:3], k = 0.001)
Rc16 <- cbind(x = rep(0.001, 30), y = rep(0.001, 30))
Rp16 <- cbind(x = R16[, 1], y = 2 * R16[, 1])
K16 <- list(R16 = R16, Rk16 = Rk16, Rc16 = Rc16, Rp16 = Rp16)
ref_init("optimize", gruppe = "gleichlauf")
SZ("gewichte_raender", "portfolio_optimize: max_sharpe ohne Überrendite (Suche), mit Anlage ohne Schwankung (Randverlängerung, Hinweis), max_diversification mit mu, risk_parity mit Budget 0, Grenzen bei equal/inverse_vol/hrp, eine Anlage, min_cvar ohne grobe Stufe, resample mit Standard-block und mit block; portfolio_frontier mit lauter NA-Sharpe, gleicher Sharpe Ratio und einem Punkt", vor = VOR15, teile = list(
  ms_suche = teil(
    r"(list(portfolio_optimize(R16, method = 'max_sharpe', risk_free = 100), portfolio_optimize(R16, method = 'max_sharpe', risk_free = 100, upper = 0.5)))",
    r"(result = [O.portfolio_optimize(R16, method='max_sharpe', risk_free=100), O.portfolio_optimize(R16, method='max_sharpe', risk_free=100, upper=0.5)])",
    r"(result = [O.portfolio_optimize(R16; method = "max_sharpe", risk_free = 100), O.portfolio_optimize(R16; method = "max_sharpe", risk_free = 100, upper = 0.5)])"),
  ms_rand = teil(
    r"(list(portfolio_optimize(Rk16, method = 'max_sharpe'), portfolio_optimize(Rk16, method = 'max_sharpe', upper = 0.5), portfolio_optimize(Rk16, method = 'max_diversification')))",
    r"(result = [O.portfolio_optimize(Rk16, method='max_sharpe'), O.portfolio_optimize(Rk16, method='max_sharpe', upper=0.5), O.portfolio_optimize(Rk16, method='max_diversification')])",
    r"(result = [O.portfolio_optimize(Rk16; method = "max_sharpe"), O.portfolio_optimize(Rk16; method = "max_sharpe", upper = 0.5), O.portfolio_optimize(Rk16; method = "max_diversification")])"),
  md_mu = teil(
    r"(portfolio_optimize(R16, method = 'max_diversification', mu = c(a = 1, b = 2, c = 3, d = 4)))",
    r"(result = O.portfolio_optimize(R16, method='max_diversification', mu={'a': 1, 'b': 2, 'c': 3, 'd': 4}))",
    r"(result = O.portfolio_optimize(R16; method = "max_diversification", mu = SL.named("a" => 1, "b" => 2, "c" => 3, "d" => 4)))"),
  rp_budget_null = teil(
    r"(list(portfolio_optimize(R16, method = 'risk_parity', budget = c(a = 0.5, b = 0, c = 0.5, d = 0)), portfolio_optimize(R16, method = 'risk_parity', budget = c(a = 1, b = 0, c = 0, d = 0))))",
    r"(result = [O.portfolio_optimize(R16, method='risk_parity', budget={'a': 0.5, 'b': 0, 'c': 0.5, 'd': 0}), O.portfolio_optimize(R16, method='risk_parity', budget={'a': 1, 'b': 0, 'c': 0, 'd': 0})])",
    r"(result = [O.portfolio_optimize(R16; method = "risk_parity", budget = SL.named("a" => 0.5, "b" => 0, "c" => 0.5, "d" => 0)), O.portfolio_optimize(R16; method = "risk_parity", budget = SL.named("a" => 1, "b" => 0, "c" => 0, "d" => 0))])"),
  grenzen_warn = teil(
    r"(lapply(c('equal', 'inverse_vol', 'hrp'), function(m) portfolio_optimize(R16, method = m, upper = 0.6)))",
    r"(result = [O.portfolio_optimize(R16, method=m, upper=0.6) for m in ['equal', 'inverse_vol', 'hrp']])",
    r"(result = [O.portfolio_optimize(R16; method = m, upper = 0.6) for m in ["equal", "inverse_vol", "hrp"]])"),
  eine_anlage = teil(
    r"(lapply(c('inverse_vol', 'risk_parity', 'hrp', 'max_sharpe', 'min_cdar'), function(m) portfolio_optimize(R16[, 1, drop = FALSE], method = m)))",
    r"(result = [O.portfolio_optimize(R16.iloc[:, :1], method=m) for m in ['inverse_vol', 'risk_parity', 'hrp', 'max_sharpe', 'min_cdar']])",
    r"(result = [O.portfolio_optimize(SL.NamedMat(R16.data[:, 1:1]; colnames = R16.colnames[1:1]); method = m) for m in ["inverse_vol", "risk_parity", "hrp", "max_sharpe", "min_cdar"]])"),
  cvar_fein = teil(
    r"(portfolio_optimize(R16, method = 'min_cvar', cvar_coarse = FALSE, alpha = 0.1))",
    r"(result = O.portfolio_optimize(R16, method='min_cvar', cvar_coarse=False, alpha=0.1))",
    r"(result = O.portfolio_optimize(R16; method = "min_cvar", cvar_coarse = false, alpha = 0.1))"),
  resample_block = teil(
    r"(simlev_seed(5); list(portfolio_optimize(R16, method = 'max_sharpe', resample = 3), portfolio_optimize(R16, method = 'min_variance', resample = 2, block = 3)))",
    r"(simlev.simlev_seed(5); result = [O.portfolio_optimize(R16, method='max_sharpe', resample=3), O.portfolio_optimize(R16, method='min_variance', resample=2, block=3)])",
    r"(SL.simlev_seed(5); result = [O.portfolio_optimize(R16; method = "max_sharpe", resample = 3), O.portfolio_optimize(R16; method = "min_variance", resample = 2, block = 3)])"),
  front_na = teil(
    r"(portfolio_frontier(Rc16, n = 4))",
    r"(result = O.portfolio_frontier(Rc16, n=4))",
    r"(result = O.portfolio_frontier(Rc16; n = 4))", druck = TRUE),
  front_flach = teil(
    r"(portfolio_frontier(Rp16, n = 5))",
    r"(result = O.portfolio_frontier(Rp16, n=5))",
    r"(result = O.portfolio_frontier(Rp16; n = 5))", druck = TRUE),
  front_eins = teil(
    r"(portfolio_frontier(R16, n = 1, upper = 0.7))",
    r"(result = O.portfolio_frontier(R16, n=1, upper=0.7))",
    r"(result = O.portfolio_frontier(R16; n = 1, upper = 0.7))", druck = TRUE)),
  inp = K16[c("R16", "Rk16", "Rc16", "Rp16")])
ref_done()

ref_schreiben()

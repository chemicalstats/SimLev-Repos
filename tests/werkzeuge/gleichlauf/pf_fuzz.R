# tests/werkzeuge/gleichlauf/pf_fuzz.R – Fuzz der Portfolio-Schätzer und -Kennzahlen (seit 1.7.0 im gemeinsamen Kern:
# core/slc_por_pf.cpp für Kovarianzschätzer, Risikoparität, HRP und CPCV-Masken; die Rechenarten por_cvar_hist, por_cdar_hist,
# por_opt_summary, por_risk_contrib, por_cpcv_metrics, por_cpcv_summary in core/slk_por_research.h mit den Formeln aus core/slc_gnu_num.h; bis 1.6.6 rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/pf_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul pf_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   c  .opt_cov je Schätzer (sample, ledoit_wolf, ewma, denoise, gerber, gerber_a1): N 1 bis 8, T 2 bis 300 (auch
#      N >= T), Spalten ohne Schwankung, gleiche Spalten, gerundete Werte (Gerber-Schwelle), Skalen 1e-156, 1e-160,
#      1e160, einzelne NA/Inf;
#   p  .risk_parity mit regulärer, fast singulärer und entarteter Matrix, Budgets gleich, ungleich, sehr klein;
#   h  .hrp mit N 1 bis 12, Blockstruktur, Diagonalmatrix (gleiche Abstände), entarteter Diagonale;
#   v  .cvar_hist und .cdar_hist mit Länge 0 bis 200, alpha bis 0.5, Bindungen, NA;
#   s  .opt_summary direkt (alle Schätzer, Portfolio ohne Schwankung, risk_free, alpha);
#   r  portfolio_risk_contributions (volatility, cvar; Gewichte 0, gleiche Spalten, ohne Schwankung, alle Schätzer,
#      proportionale Spalten mit Gegengewicht: Gesamtrisiko 0 oder negativer Radikand);
#   k  portfolio_cpcv (T 8 bis 150, n_groups 2 bis 8 auch >= T, test_groups, purge/embargo, scheiternde und
#      gleichwertige Verfahren, benannte Spezifikationen);
#   o  portfolio_optimize (equal, inverse_vol, risk_parity mit Budget, hrp; alle Schätzer; resample mit seed) und
#      portfolio_rolling (nur Gewichte, mit Schätzern).
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261136)
ref_bereich("pf_fuzz", alle = TRUE); ref_init("pf_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom namensraum import namensraum\nO = namensraum('_pz_por', '_por_optimize')\n"
JL <- "O = SL.Optimize\n"
COVS <- c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1")
vpy <- function(...) paste0(PY, paste0(sprintf("%s = np.atleast_1d(np.asarray(%s, dtype=np.float64))\n", c(...), c(...)), collapse = ""))
vjl <- function(...) paste0(JL, paste0(sprintf("%s = %s isa AbstractVector ? Float64.(%s) : [Float64(%s)]\n", c(...), c(...), c(...), c(...)), collapse = ""))
qr <- function(v) sprintf("c(%s)", paste(sprintf("'%s'", v), collapse = ", "))
qp <- function(v) sprintf("[%s]", paste(sprintf("'%s'", v), collapse = ", "))
qj <- function(v) sprintf("[%s]", paste(sprintf("\"%s\"", v), collapse = ", "))
wr <- function(nm, w) sprintf("c(%s)", paste(sprintf("%s = %s", nm, num(w)), collapse = ", "))
wp <- function(nm, w) sprintf("pd.Series([%s], index=%s)", paste(num(w), collapse = ", "), qp(nm))
wj <- function(nm, w) sprintf("SL.named(%s)", paste(sprintf("\"%s\" => %s", nm, num(w)), collapse = ", "))

# Renditematrix n x Nc mit gemeinsamem Faktor; wahlweise Spalten ohne Schwankung, gleiche Spalten, gerundete Werte
rmat <- function(n, Nc, flat = 0.1, dup = 0.1, rnd = 0.1) {
  f <- rnorm(n, 3e-4, 0.01)
  R <- vapply(seq_len(Nc), function(j)
    switch(pick(1:4), f * runif(1, 0.2, 1.5) + rnorm(n, 0, pick(c(1e-4, 0.002, 0.01))), -f + rnorm(n, 0, 0.003),
           rnorm(n, pick(c(0, 2e-4, 5e-4)), pick(c(0.005, 0.01, 0.03))), f + rnorm(n, 0, 1e-6)), numeric(n))
  R <- matrix(R, n, Nc)
  if (Nc > 1 && coin(dup)) R[, Nc] <- R[, 1]
  if (coin(flat)) R[, sample.int(Nc, 1)] <- pick(c(0, 1e-4, 0.002))
  if (coin(rnd)) R <- round(R, pick(c(2, 3)))
  R
}
spdm <- function(Nc, art) {                                          # Kovarianzmatrix
  A <- matrix(rnorm((Nc + 3) * Nc), Nc + 3, Nc) * runif(Nc, 0.005, 0.05)[col(matrix(0, Nc + 3, Nc))]
  S <- crossprod(A) / (Nc + 3)
  if (art == 2) { B <- matrix(rnorm(Nc), Nc, 1) * 0.02; S <- tcrossprod(B) + diag(1e-12, Nc) }   # fast singulär
  if (art == 3) S <- diag(runif(Nc, 1e-4, 0.05), Nc)                  # diagonal (gleiche Abstände in HRP)
  if (art == 4) { i <- sample.int(Nc, 1); S[i, ] <- 0; S[, i] <- 0 }  # entartet
  S
}
prices <- function(nm, n) {
  d <- data.frame(date = seq.Date(as.Date("2016-01-04") + sample(0:300, 1), by = "day", length.out = n))
  for (a in nm) d[[a]] <- 100 * cumprod(1 + rnorm(n, pick(c(0, 2e-4, 4e-4)), pick(c(0.004, 0.01, 0.015))))
  d
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("c", "c", "c", "c", "c", "p", "p", "h", "h", "v", "v", "s", "s", "r", "r", "k", "k", "o", "o", "o")[kk %% 20 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "c") {
    Tn <- pick(c(2, 3, 5, 10, 40, 150, 300)); Nc <- pick(1:8); R <- rmat(Tn, Nc, 0.15, 0.1, 0.15)
    sc <- pick(c(1, 1, 1, 1, 1, 1e-156, 1e-160, 1e160)); R <- R * sc
    if (coin(0.04)) R[sample.int(Tn * Nc, 1)] <- pick(list(NA, Inf, NaN))
    ty <- pick(COVS)
    if (coin(0.5)) colnames(R) <- letters[seq_len(Nc)]
    fuzz_case(id, r = sprintf("SimLev:::.opt_cov(R, '%s')", ty), py = paste0(PY, sprintf("result = O._opt_cov(R, '%s')", ty)),
              jl = paste0(JL, sprintf("result = O._opt_cov(R, \"%s\")", ty)), inputs = list(R = R), conds = TRUE)
  } else if (art == "p") {
    Nc <- pick(2:10); S <- spdm(Nc, pick(c(1, 1, 1, 2, 3, 4)))
    b <- switch(pick(1:4), rep(1 / Nc, Nc), { v <- runif(Nc); v / sum(v) }, { v <- c(1e-6, runif(Nc - 1)); v / sum(v) },
                { v <- rexp(Nc); v / sum(v) })
    fuzz_case(id, r = "SimLev:::.risk_parity(S, b)", py = paste0(vpy("b"), "result = O._risk_parity(S, b)"),
              jl = paste0(vjl("b"), "result = O._risk_parity(S, b)"), inputs = list(S = S, b = b), conds = TRUE)
  } else if (art == "h") {
    Nc <- pick(c(1, 2, 3, 4, 5, 7, 9, 12)); a <- pick(c(1, 1, 1, 3, 4))
    if (a == 1 && coin(0.5)) {                                        # Blockstruktur aus Renditen
      R <- rmat(pick(c(30, 120)), Nc, 0, 0.15, 0); S <- cov(R)
    } else S <- spdm(Nc, a)
    fuzz_case(id, r = "SimLev:::.hrp(S)", py = paste0(PY, "result = O._hrp(S)"), jl = paste0(JL, "result = O._hrp(S)"),
              inputs = list(S = S), conds = TRUE)
  } else if (art == "v") {
    n <- pick(c(0, 1, 2, 5, 30, 200)); r <- rnorm(n, 0, 0.01)
    if (n > 2 && coin(0.3)) r <- round(r, 3)
    if (n > 0 && coin(0.06)) r[sample.int(n, 1)] <- pick(list(NA, NaN))
    al <- pick(c(0.01, 0.05, 0.1, 0.25, 0.5, runif(1, 0.001, 0.5)))
    fuzz_case(id, r = sprintf("list(SimLev:::.cvar_hist(r, %s), SimLev:::.cdar_hist(r, %s))", num(al), num(al)),
              py = paste0(vpy("r"), sprintf("result = [O._cvar_hist(r, %s), O._cdar_hist(r, %s)]", num(al), num(al))),
              jl = paste0(vjl("r"), sprintf("result = [O._cvar_hist(r, %s), O._cdar_hist(r, %s)]", num(al), num(al))),
              inputs = list(r = r), conds = TRUE)
  } else if (art == "s") {
    Nc <- pick(1:5); Tn <- pick(c(10, 30, 120)); R <- rmat(Tn, Nc, 0.15, 0.1, 0.05)
    if (coin(0.1)) R <- matrix(rep(pick(c(0, 0.01)), Tn * Nc), Tn, Nc)
    nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    w <- runif(Nc); if (Nc > 1 && coin(0.2)) w[1] <- 0; w <- w / sum(w)
    ty <- pick(COVS); ppy <- pick(c(12, 52, 252)); rf <- pick(c(0, 2, -1)); al <- pick(c(0.05, 0.1, 0.5))
    fuzz_case(id, r = sprintf("SimLev:::.opt_summary(%s, R, %s, '%s', %s, %s)", wr(nm, w), num(ppy), ty, num(rf), num(al)),
              py = paste0(PY, sprintf("result = O._opt_summary(%s, R, %s, '%s', %s, %s)", wp(nm, w), num(ppy), ty, num(rf), num(al))),
              jl = paste0(JL, sprintf("result = O._opt_summary(Float64[%s], R.data, R.colnames, %s, \"%s\", %s, %s)",
                                      paste(num(w), collapse = ", "), num(ppy), ty, num(rf), num(al))),
              inputs = list(R = R), conds = TRUE)
  } else if (art == "r") {
    Nc <- pick(2:5); Tn <- pick(c(10, 30, 120)); R <- rmat(Tn, Nc, 0.15, 0.15, 0.05)
    if (coin(0.08)) R[] <- pick(c(0, 0.01))
    nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    w <- runif(Nc); if (coin(0.3)) w[sample.int(Nc, 1)] <- 0; if (coin(0.1)) w <- -w; w <- round(w / sum(abs(w)), 4) + 0                 # ohne -0 (Python/Julia lesen -0 als 0)
    if (coin(0.2)) { k <- runif(1, 0.5, 2); R[, 2] <- R[, 1] * k; w <- c(k, -1, rep(0, Nc - 2)) }   # gleiche Spalten: Gesamtrisiko 0 bzw. negativer Radikand
    ms <- pick(c("volatility", "cvar")); ty <- pick(COVS); al <- pick(c(0.05, 0.1, 0.3))
    fuzz_case(id, r = sprintf("portfolio_risk_contributions(R, %s, measure = '%s', alpha = %s, cov = '%s')", wr(nm, w), ms, num(al), ty),
              py = paste0(PY, sprintf("result = O.portfolio_risk_contributions(R, %s, measure='%s', alpha=%s, cov='%s')", wp(nm, w), ms, num(al), ty)),
              jl = paste0(JL, sprintf("result = O.portfolio_risk_contributions(R, %s; measure = \"%s\", alpha = %s, cov = \"%s\")", wj(nm, w), ms, num(al), ty)),
              inputs = list(R = R), conds = TRUE)
  } else if (art == "k") {
    Nc <- pick(2:3); Tn <- pick(c(8, 12, 40, 80, 150)); R <- rmat(Tn, Nc, 0.05, 0.1, 0); colnames(R) <- letters[seq_len(Nc)]
    ng <- pick(2:8); tg <- sample.int(ng - 1, 1); pu <- pick(c(0, 1, 2, 5, 30)); em <- pick(c(0, 2, 10))
    if (coin(0.5)) {
      m <- sample(c("equal", "inverse_vol", "min_variance", "risk_parity", "max_sharpe", "hrp"), pick(1:3))
      mr <- qr(m); mp <- qp(m); mj <- qj(m)
    } else {
      sp <- list(B = c("method = 'equal'", "'method': 'equal'", "\"method\" => \"equal\""),
                 a = c("method = 'equal'", "'method': 'equal'", "\"method\" => \"equal\""),
                 m = c("method = 'min_variance'", "'method': 'min_variance'", "\"method\" => \"min_variance\""),
                 x = c("method = 'min_variance', upper = 0.2", "'method': 'min_variance', 'upper': 0.2",
                       "\"method\" => \"min_variance\", \"upper\" => 0.2"),
                 rp = c("method = 'risk_parity', cov = 'ledoit_wolf'", "'method': 'risk_parity', 'cov': 'ledoit_wolf'",
                        "\"method\" => \"risk_parity\", \"cov\" => \"ledoit_wolf\""))
      k <- sample(names(sp), pick(2:4))
      mr <- sprintf("list(%s)", paste(sprintf("%s = list(%s)", k, vapply(sp[k], `[`, "", 1)), collapse = ", "))
      mp <- sprintf("{%s}", paste(sprintf("'%s': {%s}", k, vapply(sp[k], `[`, "", 2)), collapse = ", "))
      mj <- sprintf("SL.RList(%s)", paste(sprintf("\"%s\" => SL.RList(%s)", k, vapply(sp[k], `[`, "", 3)), collapse = ", "))
    }
    fuzz_case(id, r = sprintf("portfolio_cpcv(R, methods = %s, n_groups = %d, test_groups = %d, purge = %s, embargo = %s)", mr, ng, tg, num(pu), num(em)),
              py = paste0(PY, sprintf("result = O.portfolio_cpcv(R, methods=%s, n_groups=%d, test_groups=%d, purge=%s, embargo=%s)", mp, ng, tg, num(pu), num(em))),
              jl = paste0(JL, sprintf("result = O.portfolio_cpcv(R; methods = %s, n_groups = %d, test_groups = %d, purge = %s, embargo = %s)", mj, ng, tg, num(pu), num(em))),
              inputs = list(R = R), conds = TRUE)
  } else {
    ty <- pick(COVS)
    if (coin(0.7)) {
      Nc <- pick(2:6); Tn <- pick(c(20, 60, 200)); R <- rmat(Tn, Nc, 0.1, 0.1, 0.05); colnames(R) <- letters[seq_len(Nc)]
      me <- pick(c("equal", "inverse_vol", "risk_parity", "risk_parity", "hrp", "hrp"))
      ar <- ap <- aj <- ""
      if (me == "risk_parity" && coin(0.4)) {
        b <- round(runif(Nc), 2); if (coin(0.3)) b[1] <- 0
        ar <- sprintf(", budget = c(%s)", paste(num(b), collapse = ", ")); ap <- sprintf(", budget=[%s]", paste(num(b), collapse = ", "))
        aj <- sprintf(", budget = [%s]", paste(num(b), collapse = ", "))
      }
      if (coin(0.15)) { s <- sample.int(99, 1); ar <- paste0(ar, sprintf(", resample = 3, seed = %d", s)); ap <- paste0(ap, sprintf(", resample=3, seed=%d", s)); aj <- paste0(aj, sprintf(", resample = 3, seed = %d", s)) }
      fuzz_case(id, r = sprintf("portfolio_optimize(R, method = '%s', cov = '%s'%s)", me, ty, ar),
                py = paste0(PY, sprintf("result = O.portfolio_optimize(R, method='%s', cov='%s'%s)", me, ty, ap)),
                jl = paste0(JL, sprintf("result = O.portfolio_optimize(R; method = \"%s\", cov = \"%s\"%s)", me, ty, aj)),
                inputs = list(R = R), conds = TRUE)
    } else {
      nm <- c("a", "b", "c")[seq_len(pick(2:3))]; d <- prices(nm, pick(c(500, 900)))
      me <- pick(c("min_variance", "risk_parity", "hrp", "inverse_vol"))
      fuzz_case(id, r = sprintf("w <- portfolio_rolling(d, %s, method = '%s', window = 1, every = 'quarter', frequency = 'week', cov = '%s'); list(w, attr(w, 'decision_rows'))", qr(nm), me, ty),
                py = paste0(PY, sprintf("w = O.portfolio_rolling(d, %s, method='%s', window=1, every='quarter', frequency='week', cov='%s')\nresult = [w, w.attrs['decision_rows']]", qp(nm), me, ty)),
                jl = paste0(JL, sprintf("w = O.portfolio_rolling(d, %s; method = \"%s\", window = 1, every = \"quarter\", frequency = \"week\", cov = \"%s\")\nresult = [w, SL.attrs(w)[\"decision_rows\"]]", qj(nm), me, ty)),
                inputs = list(d = d), conds = TRUE)
    }
  }
}
ref_done(); ref_schreiben()

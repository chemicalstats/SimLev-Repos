# tests/werkzeuge/gleichlauf/opt_fuzz.R – Fuzz der Portfoliogewichte und der Effizienzgrenze (seit 1.7.0 im gemeinsamen
# Kern: opt_weights und frontier in core/slk_por_research.h mit den inneren Zeigerfassungen der quadratischen und
# linearen Programme; por_front_best, por_opt_flat, por_block_std; bis 1.6.6 rechneten die Sprachen die Suche und die Grenze je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/opt_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul opt_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   q  portfolio_optimize mit min_variance, mean_variance, max_sharpe, max_diversification: N 1 bis 6, T N + 5 bis 300,
#      alle Schätzer, Grenzen (Skalar, benannt, je Spalte, feste Anlage), mu (ganz, teilweise), risk_free bis 400 %,
#      gleiche und proportionale Spalten (singuläre Kovarianz);
#   s  erzwungene Suche entlang der Effizienzgrenze (keine Überrendite, singuläre Kovarianz), sehr kleine und große
#      Skalen (Randverlängerung, Hinweis c.sharpe_rand), negative quadratische Formen; zur Hälfte .opt_core direkt mit
#      weniger Perioden als Anlagen (wie die Probe der Recherche);
#   c  min_cvar (cvar_coarse) und min_cdar mit alpha 0.01 bis 0.5, Grenzen, Spalten ohne Schwankung, lauter Nullrenditen;
#   a  equal, inverse_vol, risk_parity (Budget mit Nullen), hrp mit Grenzen ungleich [0, 1] und N = 1;
#   f  portfolio_frontier (n 1 bis 60, Grenzen, Schätzer, risk_free, doppelte Punkte, ohne Schwankung, lauter NA-Sharpe)
#      mit print (Punkt "Max. Sharpe", Hinweis bei gleicher Sharpe Ratio);
#   r  portfolio_optimize mit resample (Standard-block und gegebener block, seed).
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261151)
ref_bereich("opt_fuzz", alle = TRUE); ref_init("opt_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom simlev import _por_optimize as O\n"
JL <- "O = SL.Optimize\n"
COVS <- c("sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1")
vr <- function(v) sprintf("c(%s)", paste(num(v), collapse = ", "))
vp <- function(v) sprintf("[%s]", paste(num(v), collapse = ", "))
nr <- function(nm, v) sprintf("c(%s)", paste(sprintf("%s = %s", nm, num(v)), collapse = ", "))
np_ <- function(nm, v) sprintf("{%s}", paste(sprintf("'%s': %s", nm, num(v)), collapse = ", "))
nj <- function(nm, v) sprintf("SL.named(%s)", paste(sprintf("\"%s\" => %s", nm, num(v)), collapse = ", "))
bl <- function(b) c(if (b) "TRUE" else "FALSE", if (b) "True" else "False", if (b) "true" else "false")

# Renditematrix n x Nc mit gemeinsamem Faktor; wahlweise Spalten ohne Schwankung, gleiche bzw. proportionale Spalten
rmat <- function(n, Nc, flat = 0.1, dup = 0.1, mu0 = 3e-4) {
  f <- rnorm(n, mu0, 0.01)
  R <- vapply(seq_len(Nc), function(j)
    switch(pick(1:4), f * runif(1, 0.2, 1.5) + rnorm(n, 0, pick(c(1e-4, 0.002, 0.01))), -f + rnorm(n, 0, 0.003),
           rnorm(n, pick(c(-2e-4, 0, 2e-4, 5e-4, 1e-3)), pick(c(0.005, 0.01, 0.03))), f + rnorm(n, 0, 1e-6)), numeric(n))
  R <- matrix(R, n, Nc)
  if (Nc > 1 && coin(dup)) R[, Nc] <- R[, 1] * pick(c(1, 1, 0.5, 2))
  if (coin(flat)) R[, sample.int(Nc, 1)] <- pick(c(0, 1e-4, 0.002))
  R
}
# Argumente als Tripel (R, Python, Julia); arg(name, r, py, jl)
A <- function() list(r = character(0), py = character(0), jl = character(0))
add <- function(a, r, py, jl) { a$r <- c(a$r, r); a$py <- c(a$py, py); a$jl <- c(a$jl, jl); a }
sep <- function(v, s) if (length(v)) paste0(s, paste(v, collapse = ", ")) else ""
# Grenzen: zulässig in der Regel (Summe lower <= 1 <= Summe upper)
grenzen <- function(a, nm) {
  Nc <- length(nm)
  k <- pick(c(0, 0, 1, 2, 3, 4))
  if (k == 1) { u <- round(max(1 / Nc + 0.05, runif(1, 0.2, 1)), 2); a <- add(a, sprintf("upper = %s", num(u)), sprintf("upper=%s", num(u)), sprintf("upper = %s", num(u))) }
  if (k == 2) { i <- sample.int(Nc, 1); l <- round(runif(1, 0.05, 0.4), 2)
    a <- add(a, sprintf("lower = %s", nr(nm[i], l)), sprintf("lower=%s", np_(nm[i], l)), sprintf("lower = %s", nj(nm[i], l))) }
  if (k == 3) { l <- round(runif(Nc, 0, 0.8 / Nc), 3); h <- pmin(1, round(l + runif(Nc, 0.1, 1), 3)); if (sum(h) < 1) h[] <- 1
    if (Nc > 1 && coin(0.3)) h[1] <- l[1]                              # feste Anlage
    a <- add(a, sprintf("lower = %s, upper = %s", vr(l), vr(h)), sprintf("lower=%s, upper=%s", vp(l), vp(h)),
             sprintf("lower = %s, upper = %s", vp(l), vp(h))) }
  if (k == 4 && Nc > 1) { i <- sample.int(Nc, 1)
    a <- add(a, sprintf("upper = %s", nr(nm[i], 0.1)), sprintf("upper=%s", np_(nm[i], 0.1)), sprintf("upper = %s", nj(nm[i], 0.1))) }
  a
}
fall <- function(id, fn, R, a) {
  fuzz_case(id, r = sprintf("%s(R%s)", fn, sep(a$r, ", ")), py = paste0(PY, sprintf("result = O.%s(R%s)", fn, sep(a$py, ", "))),
            jl = paste0(JL, sprintf("result = O.%s(R%s)", fn, sep(a$jl, "; "))), inputs = list(R = R), conds = TRUE)
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("q", "q", "q", "q", "q", "q", "q", "s", "s", "s", "c", "c", "c", "a", "a", "f", "f", "f", "f", "r")[kk %% 20 + 1]
  id <- sprintf("%s%05d", art, kk)
  a <- A()
  if (art == "q") {
    Nc <- pick(c(1, 2, 2, 3, 3, 4, 5, 6)); Tn <- pick(c(Nc + 5, 30, 60, 150, 300)); R <- rmat(Tn, Nc, 0.1, 0.15)
    R <- R * pick(c(1, 1, 1, 1e-3, 10)); nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    me <- pick(c("min_variance", "mean_variance", "max_sharpe", "max_sharpe", "max_diversification"))
    a <- add(a, sprintf("method = '%s'", me), sprintf("method='%s'", me), sprintf("method = \"%s\"", me))
    ty <- pick(COVS); a <- add(a, sprintf("cov = '%s'", ty), sprintf("cov='%s'", ty), sprintf("cov = \"%s\"", ty))
    a <- grenzen(a, nm)
    if (coin(0.25)) { k <- if (coin(0.8)) Nc else sample.int(Nc, 1); v <- round(rnorm(k, 5, 8), 2)
      a <- add(a, sprintf("mu = %s", nr(nm[seq_len(k)], v)), sprintf("mu=%s", np_(nm[seq_len(k)], v)), sprintf("mu = %s", nj(nm[seq_len(k)], v))) }
    if (coin(0.5)) { rf <- pick(c(0, 2, -5, 10, 50, 400)); a <- add(a, sprintf("risk_free = %s", num(rf)), sprintf("risk_free=%s", num(rf)), sprintf("risk_free = %s", num(rf))) }
    if (me == "mean_variance" && coin(0.5)) { ra <- pick(c(0, 0.5, 20)); a <- add(a, sprintf("risk_aversion = %s", num(ra)), sprintf("risk_aversion=%s", num(ra)), sprintf("risk_aversion = %s", num(ra))) }
    fall(id, "portfolio_optimize", R, a)
  } else if (art == "s" && coin(0.5)) {                               # .opt_core direkt mit T < N (wie Probe PR.4)
    Nc <- pick(3:8); Tn <- sample(2:Nc, 1) + 1L
    Am <- matrix(rnorm(Nc * Nc), Nc) * 0.01; R <- matrix(rnorm(Tn * Nc), Tn) %*% Am + rep(rnorm(Nc, 0.001, 0.002), each = Tn)
    nm <- paste0("a", seq_len(Nc)); colnames(R) <- nm
    me <- pick(c("max_sharpe", "max_sharpe", "max_diversification", "min_variance", "mean_variance", "inverse_vol"))
    lo <- rep(0, Nc); hi <- rep(1, Nc)
    if (coin(0.4)) { lo <- round(runif(Nc, 0, 0.5 / Nc), 4); hi <- pmin(1, round(lo + runif(Nc, 1.2 / Nc, 1), 4)) }
    rf <- pick(c(0, 2, 50, 400, -300)); ppy <- pick(c(12, 52, 252))
    fuzz_case(id, r = sprintf("SimLev:::.opt_core(R, '%s', %s, %s, 'sample', NULL, %s, 4, NULL, 0.05, %s)", me, vr(lo), vr(hi), num(rf), num(ppy)),
              py = paste0(PY, sprintf("result = O._opt_core(R, '%s', np.array(%s), np.array(%s), 'sample', None, %s, 4.0, None, 0.05, %s)", me, vp(lo), vp(hi), num(rf), num(ppy))),
              jl = paste0(JL, sprintf("result = O._opt_core(R.data, R.colnames, \"%s\", Float64%s, Float64%s, \"sample\", nothing, %s, 4.0, nothing, 0.05, %s)", me, vp(lo), vp(hi), num(rf), num(ppy))),
              inputs = list(R = R), conds = TRUE)
  } else if (art == "s") {
    Nc <- pick(2:5); Tn <- pick(c(Nc + 5, 40, 120)); R <- rmat(Tn, Nc, 0.05, 0.4, pick(c(-1e-3, -2e-4, 3e-4)))
    if (coin(0.4)) R[, 2] <- R[, 1] * pick(c(1, 0.5, 3, -1, -0.5)) + pick(c(0, 1e-3))   # proportional, gegenläufig bzw. verschoben
    R <- R * pick(c(1, 1e-4, 1e-6, 1e-7, 100)); nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    me <- pick(c("max_sharpe", "max_sharpe", "max_diversification"))
    a <- add(a, sprintf("method = '%s'", me), sprintf("method='%s'", me), sprintf("method = \"%s\"", me))
    ty <- pick(c("sample", "sample", "ledoit_wolf", "gerber", "denoise")); a <- add(a, sprintf("cov = '%s'", ty), sprintf("cov='%s'", ty), sprintf("cov = \"%s\"", ty))
    if (me == "max_sharpe" && coin(0.6)) { rf <- pick(c(100, 1000, 1e4, 1e-3)); a <- add(a, sprintf("risk_free = %s", num(rf)), sprintf("risk_free=%s", num(rf)), sprintf("risk_free = %s", num(rf))) }
    a <- grenzen(a, nm)
    fall(id, "portfolio_optimize", R, a)
  } else if (art == "c") {
    Nc <- pick(1:5); Tn <- pick(c(Nc + 5, 30, 100, 300)); R <- rmat(Tn, Nc, 0.15, 0.15)
    if (coin(0.05)) R[] <- 0
    nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    me <- pick(c("min_cvar", "min_cdar"))
    a <- add(a, sprintf("method = '%s'", me), sprintf("method='%s'", me), sprintf("method = \"%s\"", me))
    al <- pick(c(0.01, 0.05, 0.1, 0.25, 0.5)); a <- add(a, sprintf("alpha = %s", num(al)), sprintf("alpha=%s", num(al)), sprintf("alpha = %s", num(al)))
    if (me == "min_cvar" && coin(0.4)) { b <- bl(FALSE); a <- add(a, paste("cvar_coarse =", b[1]), paste0("cvar_coarse=", b[2]), paste("cvar_coarse =", b[3])) }
    a <- grenzen(a, nm)
    fall(id, "portfolio_optimize", R, a)
  } else if (art == "a") {
    Nc <- pick(c(1, 2, 3, 4, 6)); Tn <- pick(c(Nc + 5, 40, 150)); R <- rmat(Tn, Nc, 0.1, 0.1); nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    me <- pick(c("equal", "inverse_vol", "risk_parity", "risk_parity", "hrp"))
    a <- add(a, sprintf("method = '%s'", me), sprintf("method='%s'", me), sprintf("method = \"%s\"", me))
    ty <- pick(COVS); a <- add(a, sprintf("cov = '%s'", ty), sprintf("cov='%s'", ty), sprintf("cov = \"%s\"", ty))
    if (me == "risk_parity" && coin(0.6)) { b <- round(runif(Nc), 2); b[sample.int(Nc, pick(c(0, 1, max(0, Nc - 1))))] <- 0
      if (coin(0.5)) a <- add(a, sprintf("budget = %s", vr(b)), sprintf("budget=%s", vp(b)), sprintf("budget = %s", vp(b)))
      else a <- add(a, sprintf("budget = %s", nr(nm, b)), sprintf("budget=%s", np_(nm, b)), sprintf("budget = %s", nj(nm, b))) }
    if (coin(0.4)) a <- grenzen(a, nm)
    fall(id, "portfolio_optimize", R, a)
  } else if (art == "f") {
    Nc <- pick(c(1, 2, 3, 3, 4, 6)); Tn <- pick(c(4, 20, 60, 200)); R <- rmat(Tn, Nc, 0.1, 0.2)
    if (coin(0.05)) R[] <- pick(c(0, 0.001))
    if (Nc > 1 && coin(0.1)) R[, 2] <- 2 * R[, 1]                     # gleiche Sharpe Ratio auf der ganzen Grenze
    nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    n <- pick(c(1, 2, 5, 12, 40, 60)); a <- add(a, sprintf("n = %d", n), sprintf("n=%d", n), sprintf("n = %d", n))
    ty <- pick(COVS); a <- add(a, sprintf("cov = '%s'", ty), sprintf("cov='%s'", ty), sprintf("cov = \"%s\"", ty))
    if (coin(0.4)) { rf <- pick(c(0, 2, -3, 30)); a <- add(a, sprintf("risk_free = %s", num(rf)), sprintf("risk_free=%s", num(rf)), sprintf("risk_free = %s", num(rf))) }
    a <- grenzen(a, nm)
    fall(id, "portfolio_frontier", R, a)
  } else {
    Nc <- pick(2:4); Tn <- pick(c(Nc + 5, 30, 80)); R <- rmat(Tn, Nc, 0.05, 0.1); nm <- letters[seq_len(Nc)]; colnames(R) <- nm
    me <- pick(c("min_variance", "max_sharpe", "risk_parity", "min_cvar", "max_diversification"))
    a <- add(a, sprintf("method = '%s'", me), sprintf("method='%s'", me), sprintf("method = \"%s\"", me))
    k <- pick(1:4); s <- sample.int(99, 1)
    a <- add(a, sprintf("resample = %d, seed = %d", k, s), sprintf("resample=%d, seed=%d", k, s), sprintf("resample = %d, seed = %d", k, s))
    if (coin(0.4)) { b <- pick(c(1, 2, 3.5, 7)); a <- add(a, sprintf("block = %s", num(b)), sprintf("block=%s", num(b)), sprintf("block = %s", num(b))) }
    fall(id, "portfolio_optimize", R, a)
  }
}
ref_done(); ref_schreiben()

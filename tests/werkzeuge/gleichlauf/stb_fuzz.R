# tests/werkzeuge/gleichlauf/stb_fuzz.R – Fuzz der Bootstrap-Schleifen der Statistik (seit 1.7.0 im gemeinsamen Kern:
# sharpe_delta, sharpe_boot, reality_check in core/slk_ueb_research.h, tail_reg_boot in core/slk_abh_research.h und
# abh_qr_scale, abh_qr_unscale in core/slk_abh_research.h; bis 1.6.6 rechneten die Sprachen sie je für sich, mit einem
# Kernaufruf je Wiederholung). Ergänzt st_fuzz.R.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/stb_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul stb_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   s  sharpe_test mit method = "hac": Renditevektoren (unabhängig, gleich, proportional, fast flach, ohne Schwankung,
#      NA/Inf, weniger als 10 Paare) oder Kurstabellen (week/day/month, Lücke in einer Reihe, ohne gemeinsame Enddaten),
#      kernel, prewhiten, ppy;
#   b  sharpe_test mit method = "bootstrap": studentisiert oder nicht, B 1 bis 40, block Standard, gegeben, gebrochen,
#      zu groß, zu wenige Blöcke, entartete Stichproben (wenige verschiedene Werte), seed fest oder NULL mit Folgeziehung;
#   r  overfit_reality_check: K 0 bis 15 (K = 0: einzige Spalte als Vergleichsreihe), Vergleich NULL, Spalte, Name oder
#      Vektor mit NA, block, B 1 bis 40, Spalten unter der SPA-Schwelle;
#   t  tail_regression: ein bis drei Treiber (auch abschnittsweise konstant), ein bis vier Quantile, B 0 bis 12, block,
#      frequency, zu wenige Perioden;
#   q  quantile_regression (mit/ohne Konstante, Bindungen, konstante Spalte, kollinear, maxit 1) und .qr_scale/.qr_unscale
#      direkt.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261135)
ref_bereich("stb_fuzz", alle = TRUE); ref_init("stb_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import numpy as np\nimport simlev\nfrom simlev import _ueb_analysis_tests as AT\nfrom simlev import _abh_dependence as D\nNA = simlev._r.fmt.NA_REAL\n"
JL <- "AT = SL.AnalysisTests\nD = SL.Dependence\n"
arg_r <- function(a) paste0(vapply(names(a), function(k) sprintf(", %s = %s", k, a[[k]]$r), ""), collapse = "")
arg_py <- function(a) paste0(vapply(names(a), function(k) sprintf(", %s=%s", k, a[[k]]$py), ""), collapse = "")
arg_jl <- function(a) {
  if (!length(a)) return("")
  paste0("; ", paste(vapply(names(a), function(k) sprintf("%s = %s", k, a[[k]]$jl), ""), collapse = ", "))
}
vpy <- function(...) paste0(PY, paste0(sprintf("%s = np.atleast_1d(np.asarray(%s, dtype=np.float64))\n", c(...), c(...)), collapse = ""))
vjl <- function(...) paste0(JL, paste0(sprintf("%s = %s isa AbstractVector ? %s : [Float64(%s)]\n", c(...), c(...), c(...), c(...)), collapse = ""))
zahl <- function(v) list(r = num(v), py = num(v), jl = num(v))
ganz <- function(v) list(r = sprintf("%dL", as.integer(v)), py = sprintf("%d", as.integer(v)), jl = sprintf("%d", as.integer(v)))
text <- function(s) list(r = sprintf("'%s'", s), py = sprintf("'%s'", s), jl = sprintf("\"%s\"", s))
logi <- function(b) list(r = if (b) "TRUE" else "FALSE", py = if (b) "True" else "False", jl = if (b) "true" else "false")
vek <- function(v) list(r = sprintf("c(%s)", paste(num(v), collapse = ", ")), py = sprintf("[%s]", paste(num(v), collapse = ", ")),
                        jl = sprintf("[%s]", paste(num(v), collapse = ", ")))

# Renditen: normal, wenige verschiedene Werte, t-verteilt, fast flach
rets <- function(n, g = pick(1:4)) {
  switch(g,
    rnorm(n, pick(c(0, 2e-4, 1e-3, -5e-4)), pick(c(1e-3, 0.01, 0.03))),
    sample(pick(list(c(-0.01, 0.01), c(0, 0.02, -0.01), c(0.005, 0.005, 0.005, -0.004))), n, replace = TRUE),
    rt(n, pick(c(2.5, 4, 10))) * 0.01 + 3e-4,
    1e-3 + rnorm(n, 0, pick(c(1e-12, 1e-9))))
}
luecken <- function(x, p = 0.1) {
  if (coin(p)) { k <- sample.int(length(x), max(1L, length(x) %/% 25)); x[k] <- vapply(k, function(i) pick(list(NA, NaN, Inf, -Inf)), 0) }
  x
}
kurs <- function(n, start) {
  data.frame(date = seq.Date(as.Date("2014-01-01") + start, by = "day", length.out = n),
             value = 100 * cumprod(1 + rnorm(n, pick(c(0, 3e-4, 8e-4)), pick(c(0.006, 0.012)))))
}
zweite <- function(ra) {
  switch(pick(1:6),
    rets(length(ra)), 0.6 * ra + rnorm(length(ra), 0, 0.005), ra, pick(c(2, 3, 0.5)) * ra, ra + pick(c(1e-12, 1e-9)),
    rep(pick(c(0, 1e-3)), length(ra)))
}
st_args <- function(a) {
  if (coin(0.3)) a$kernel <- text(pick(c("bartlett", "qs")))
  if (coin(0.3)) a$prewhiten <- logi(coin(0.5))
  if (coin(0.2)) a$ppy <- zahl(pick(c(52, 12, 250, 365.25)))
  a
}
sharpe_fall <- function(id, a, inp, vorab_r = "", vorab_py = "", vorab_jl = "", nach = FALSE) {
  rr <- sprintf("sharpe_test(x, y%s)", arg_r(a)); pp <- sprintf("AT.sharpe_test(x, y%s)", arg_py(a)); jj <- sprintf("AT.sharpe_test(x, y%s)", arg_jl(a))
  if (nach) {
    rr <- sprintf("{ %s z <- %s; list(z, SimLev:::.sl_runif(1)) }", vorab_r, rr)
    pp <- sprintf("%sz = %s\nresult = [z, simlev._pz_gzu.runif(1)]", vorab_py, pp)
    jj <- sprintf("%sz = %s\nresult = Any[z, SL.SLib.runif(1)]", vorab_jl, jj)
  } else { pp <- paste0("result = ", pp); jj <- paste0("result = ", jj) }
  vek_inp <- is.numeric(inp$x) && is.null(dim(inp$x))
  fuzz_case(id, r = rr, py = paste0(if (vek_inp) vpy("x", "y") else PY, pp), jl = paste0(if (vek_inp) vjl("x", "y") else JL, jj),
            inputs = inp, conds = TRUE)
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("s", "s", "b", "b", "b", "r", "r", "t", "t", "q")[kk %% 10 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "s") {
    a <- st_args(list())
    if (coin(0.65)) {
      n <- pick(c(5, 12, 40, 150, 600, 600)); x <- luecken(rets(n)); y <- zweite(x)
      inp <- list(x = x, y = y)
    } else {
      n <- pick(c(60, 400, 1200)); x <- kurs(n, sample(0:30, 1)); y <- kurs(n, pick(c(0, 0, 3, 2000)))
      if (coin(0.3)) y$value <- x$value[seq_len(n)] * pick(c(1, 2))
      if (coin(0.3)) y <- y[-sample.int(n, max(1L, n %/% 10)), ]
      a$frequency <- text(pick(c("week", "day", "month")))
      inp <- list(x = x, y = y)
    }
    sharpe_fall(id, a, inp)
  } else if (art == "b") {
    n <- pick(c(12, 30, 80, 250)); g <- pick(c(1, 1, 2, 3)); x <- rets(n, g); y <- if (coin(0.2)) x * 2 else rets(n, g)
    if (coin(0.1)) y <- x
    a <- st_args(list(method = text("bootstrap"), B = ganz(pick(c(1, 3, 10, 40)))))
    if (coin(0.4)) a$studentize <- logi(FALSE)
    if (coin(0.5)) a$block <- zahl(pick(c(1, 2, 3, 3.5, 7, n / 3, n + 1)))
    nach <- coin(0.3)
    if (!nach) a$seed <- ganz(sample.int(1000, 1))
    s <- sample.int(1000, 1)
    sharpe_fall(id, a, list(x = x, y = y), vorab_r = sprintf("simlev_seed(%d);", s),
                vorab_py = sprintf("simlev.simlev_seed(%d)\n", s), vorab_jl = sprintf("SL.simlev_seed(%d)\n", s), nach = nach)
  } else if (art == "r") {
    Tn <- pick(c(3, 5, 30, 120, 300)); K <- pick(c(1, 2, 5, 15))
    R <- matrix(rnorm(Tn * K, pick(c(0, 3e-4)), 0.01), Tn, K)
    if (K > 1 && coin(0.4)) R[, 1] <- R[, 1] - pick(c(0.005, 0.02))
    colnames(R) <- if (coin(0.5)) paste0("s", seq_len(K)) else NULL
    a <- list(B = ganz(pick(c(1, 5, 20, 40))), frequency = text("day"))
    if (coin(0.4)) a$block <- zahl(pick(c(1, 2.5, 4, 50)))
    a$seed <- ganz(sample.int(1000, 1))
    inp <- list(R = R); xr <- "R"
    w <- pick(1:5)
    if (w == 2) a$benchmark <- ganz(sample.int(K, 1))
    if (w == 3 && !is.null(colnames(R))) a$benchmark <- text(sample(colnames(R), 1))
    if (w == 4) { b <- rnorm(Tn, 0, 0.005); if (coin(0.5)) b[sample.int(Tn, 1)] <- NA; inp$b <- b; a$benchmark <- list(r = "b", py = "b", jl = "b") }
    if (w == 5 && coin(0.4)) { inp$R <- R[, 1, drop = FALSE]; a$benchmark <- ganz(1) }
    fuzz_case(id, r = sprintf("overfit_reality_check(%s%s)", xr, arg_r(a)),
              py = paste0(PY, sprintf("result = AT.overfit_reality_check(%s%s)", xr, arg_py(a))),
              jl = paste0(JL, sprintf("result = AT.overfit_reality_check(%s%s)", xr, arg_jl(a))), inputs = inp, conds = TRUE)
  } else if (art == "t") {
    n <- pick(c(40, 200, 500, 500)); k <- pick(1:3)
    d <- data.frame(date = seq.Date(as.Date("2015-01-05"), by = "day", length.out = n))
    d$a <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.01))
    for (j in seq_len(k)) d[[paste0("x", j)]] <- switch(pick(1:3), cumsum(rnorm(n)), rnorm(n, 2, 0.5),
                                                         rep(c(0, 1), c(n - n %/% pick(c(3, 20)), n %/% pick(c(3, 20))))[seq_len(n)])
    q <- sort(sample(c(0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95), pick(1:4)))
    a <- list(quantiles = vek(q), frequency = text(pick(c("day", "day", "week"))), B = ganz(pick(c(0, 1, 5, 12))))
    if (coin(0.4)) a$block <- zahl(pick(c(1, 2, 6.5, 40)))
    a$seed <- ganz(sample.int(1000, 1))
    dr <- paste0("x", seq_len(k))
    fuzz_case(id, r = sprintf("tail_regression(d, 'a', c(%s)%s)", paste0("'", dr, "'", collapse = ", "), arg_r(a)),
              py = paste0(PY, sprintf("result = D.tail_regression(d, 'a', [%s]%s)", paste0("'", dr, "'", collapse = ", "), arg_py(a))),
              jl = paste0(JL, sprintf("result = D.tail_regression(d, \"a\", [%s]%s)", paste0("\"", dr, "\"", collapse = ", "), arg_jl(a))),
              inputs = list(d = d), conds = TRUE)
  } else {
    n <- pick(c(5, 20, 80, 300)); p <- pick(1:3)
    X <- matrix(rnorm(n * p, pick(c(0, 5)), pick(c(1, 1e3))), n, p)
    if (coin(0.25)) X[, p] <- pick(c(3, -0.5))
    if (p > 1 && coin(0.1)) X[, 2] <- 2 * X[, 1]
    y <- drop(X %*% rnorm(p)) + rt(n, 3)
    if (coin(0.3)) y <- round(y)
    if (coin(0.5)) {
      ic <- coin(0.7); tau <- pick(c(0.05, 0.3, 0.5, 0.9)); mx <- pick(c(2000, 2000, 1))
      fuzz_case(id, r = sprintf("quantile_regression(y, X, %s, intercept = %s, maxit = %dL)", num(tau), logi(ic)$r, mx),
                py = paste0(vpy("y"), sprintf("result = D.quantile_regression(y, X=X, tau=%s, intercept=%s, maxit=%d)", num(tau), logi(ic)$py, mx)),
                jl = paste0(vjl("y"), sprintf("result = D.quantile_regression(y, X, %s; intercept = %s, maxit = %d)", num(tau), logi(ic)$jl, mx)),
                inputs = list(y = y, X = X), conds = TRUE)
    } else {
      ic <- coin(0.6); X1 <- if (ic) cbind(1, X) else X
      g <- rnorm(ncol(X1)); m <- c(if (ic) 0, rnorm(ncol(X1) - ic)); s <- abs(rnorm(ncol(X1))) + pick(c(0, 1))
      fuzz_case(id, r = sprintf("list(unname(SimLev:::.qr_scale(X1, %s)), SimLev:::.qr_unscale(g, list(m = m, s = s), %s))", logi(ic)$r, logi(ic)$r),
                py = paste0(vpy("g", "m", "s"), sprintf("result = [list(D._qr_scale(X1, %s)), D._qr_unscale(g, (None, m, s), %s)]", logi(ic)$py, logi(ic)$py)),
                jl = paste0(vjl("g", "m", "s"), sprintf("result = Any[collect(D._qr_scale(X1, %s)), D._qr_unscale(g, m, s, %s)]", logi(ic)$jl, logi(ic)$jl)),
                inputs = list(X1 = X1, g = g, m = m, s = s), conds = TRUE)
    }
  }
}
ref_done(); ref_schreiben()

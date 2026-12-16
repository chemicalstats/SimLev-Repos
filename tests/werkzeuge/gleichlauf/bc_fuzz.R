# tests/werkzeuge/gleichlauf/bc_fuzz.R – Fuzz der Rückrechnung (backcast_fit, backcast und ihre internen Helfer): seit
# 1.7.0 rechnet der Kern (core/slc_kon_backcast.cpp) Vorbereitung, Lag-Suche, Fenster, Regressionspaare, Modellrenditen,
# Zielfunktion, Suche (Gitter, Brent, BFGS), Kennzahltabelle, Diagnosen und Verkettung; bis 1.6.6 rechneten die
# Sprachen sie je für sich und nur Fits mit mehreren Parametern (rmse, mse, hybrid) im Kern.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/bc_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul bc_fuzz; die Kennung
# trägt den Typ:
#   p  .bc_prepare (accrual, lag, rate_lag, fx, ter/rate als Zahl oder Spalte, index_fill, Lücken im Index, Kurse <= 0),
#   d  .bc_diagnostics mit gegebener Modellrendite (NA, Inf, < -0.999999, wenige Beobachtungen); ohne konstante
#      Simulation (R warnt dort aus cor, Python und Julia nicht),
#   t  .bc_metric_table (NA, Inf, Gleichstände),
#   c  backcast() ohne Fit (params, splice, fill, rebase, lag, accrual, spät beginnender Index, früh endende Kurse),
#   e  Meldungs- und Warnwege von backcast_fit (Parameter, Lag, Fenster, Regression, horizon) ohne Werte der Suche,
#   o  .bc_objective, .bc_errors, .bc_loss direkt (drei Ziele, fünf Verluste),
#   f  backcast_fit über alle Suchwege (Gitter, Brent, mehrere Parameter, ohne Parameter, Regressionsmodelle,
#      lag = "auto", start/end, validate, horizon, hybrid_weight) und backcast() des Fits.
# Seit 1.7.0 rechnet die Zielfunktion in allen Wegen mit den kompensierten Summen des Kerns; o und f weichen deshalb von
# der Referenz 1.6.6 in den letzten Stellen ab (Werte) bzw. bis zur Toleranz der Suche (Parameter), die übrigen Typen
# und f mit mehreren Parametern und rmse/mse/hybrid sind bitgleich.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261134)
ref_bereich("bc_fuzz", alle = TRUE); ref_init("bc_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import numpy as np, simlev\nfrom namensraum import namensraum\nBC = namensraum('_kon_backcast', '_pz_kon')\nNA = simlev._r.fmt.NA_REAL\n"
JL <- "BC = SL.Backcast\n"

# Argumente in den drei Sprachen: Zahl, Text, logisch, Text- oder Zahlvektor (I()), benannte Liste, NULL
arg_r <- function(v) {
  if (is.null(v)) return("NULL")
  if (is.list(v)) return(sprintf("list(%s)", paste(sprintf("%s = %s", names(v), vapply(v, arg_r, "")), collapse = ", ")))
  if (is.character(v)) return(if (length(v) == 1L && !inherits(v, "AsIs")) sprintf("'%s'", v)
                              else if (!length(v)) "character(0)" else sprintf("c(%s)", paste(sprintf("'%s'", v), collapse = ", ")))
  if (is.logical(v)) return(if (v) "TRUE" else "FALSE")
  if (length(v) == 1L && !inherits(v, "AsIs")) num(v) else sprintf("c(%s)", paste(num(v), collapse = ", "))
}
arg_py <- function(v) {
  if (is.null(v)) return("None")
  if (is.list(v)) return(sprintf("{%s}", paste(sprintf("'%s': %s", names(v), vapply(v, arg_py, "")), collapse = ", ")))
  if (is.character(v)) return(if (length(v) == 1L && !inherits(v, "AsIs")) sprintf("'%s'", v)
                              else sprintf("[%s]", paste(sprintf("'%s'", v), collapse = ", ")))
  if (is.logical(v)) return(if (v) "True" else "False")
  if (length(v) == 1L && !inherits(v, "AsIs")) num(v) else sprintf("[%s]", paste(num(v), collapse = ", "))
}
arg_jl <- function(v) {
  if (is.null(v)) return("nothing")
  if (is.list(v)) return(sprintf("SL.RList(%s)", paste(sprintf("\"%s\" => %s", names(v), vapply(v, arg_jl, "")), collapse = ", ")))
  if (is.character(v)) return(if (length(v) == 1L && !inherits(v, "AsIs")) sprintf("\"%s\"", v)
                              else sprintf("String[%s]", paste(sprintf("\"%s\"", v), collapse = ", ")))
  if (is.logical(v)) return(if (v) "true" else "false")
  if (length(v) == 1L && !inherits(v, "AsIs")) num(v) else sprintf("Float64[%s]", paste(num(v), collapse = ", "))
}
# Schlüsselwortargumente (Julia: end -> end_)
kw <- function(a, f, sep, jl = FALSE) paste(vapply(names(a), function(k) {
  kk <- if (jl && k == "end") "end_" else k
  sprintf("%s%s%s", kk, sep, f(a[[k]]))
}, ""), collapse = ", ")

# Daten wie im Katalog: Index, Produkt mit Hebel, Kosten, Rest und Rauschen, Zins und Wechselkurs mit Lücken
daten <- function(n, lev, wk = coin(0.5)) {
  d <- seq.Date(as.Date("2003-01-01") + sample(0:2000, 1), by = "day", length.out = n)
  idx <- 100 * cumprod(1 + c(0, rnorm(n - 1, pick(c(0, 3e-4, -2e-4)), pick(c(0.003, 0.01, 0.02)))))
  rate <- pick(c(0, 1.5, 3)) + sin(seq_len(n) / pick(c(50, 400)))
  x <- c(0, diff(idx) / head(idx, -1))
  r <- lev * x + (1 - lev) * rate / 100 / 360 - pick(c(0.07, 0.5, 1)) / 100 / 365 - runif(1, -1, 1) / 100 / 365 +
    rnorm(n, 0, pick(c(0, 1e-5, 2e-4)))
  r[1] <- 0
  etf <- pick(c(20, 50, 1000)) * cumprod(1 + pmax(r, -0.9))
  etf[seq_len(floor(n * runif(1, 0.2, 0.7)))] <- NA
  if (wk) etf[as.POSIXlt(d)$wday %in% c(0, 6)] <- NA
  s <- data.frame(date = d, etf = etf, idx = idx, rate = rate, fx = 1 + 0.1 * sin(seq_len(n) / 70))
  if (coin(0.15)) s$idx[sample(2:(n - 1), pick(1:3))] <- NA
  if (coin(0.1)) s$idx[seq_len(pick(c(3, 20)))] <- NA
  if (coin(0.15)) s$rate[sample.int(n, pick(1:4))] <- NA
  ob <- which(!is.na(s$etf)); if (length(ob) && coin(0.05)) s$etf[ob[sample.int(length(ob), 1)]] <- pick(c(0, -1))
  if (coin(0.1)) s$etf[max(2, n - pick(c(1, 5, 30))):n] <- NA
  s
}
LEV <- c(2, 2, -1, 1, 1, 1.5, 0.5, -2, 3)

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("p", "p", "p", "d", "d", "d", "t", "t", "c", "c", "c", "e", "e", "o", "o", "o", "f", "f", "f", "f")[kk %% 20 + 1]
  if (art == "p") {
    n <- pick(c(30, 120, 600)); lev <- pick(LEV); s <- daten(n, lev)
    ter <- pick(list(0.5, 0, 2.25, "rate")); rt <- pick(list("rate", NULL, 1.2)); fx <- pick(list(NULL, NULL, "fx"))
    acc <- pick(c("linear", "geometric")); lag <- pick(c(0L, 0L, 1L, -1L, 2L, -3L)); rl <- pick(c(0L, 0L, 1L, 3L))
    fill <- pick(c("locf", "linear", "stine")); tb <- pick(c(365, 360, 252)); rb <- pick(c(360, 365))
    F <- c("idx", "prod", "x", "dd", "ter", "rate", "ter_cost", "fin", "sp_unit", "dr_unit")
    fuzz_case(sprintf("p%05d", kk),
      r = sprintf("p <- SimLev:::.bc_prepare(s, 'etf', 'idx', %s, %s, %s, %s, %dL, %s, %s, '%s', '%s', %dL); p[c(%s)]",
                  arg_r(ter), num(lev), arg_r(rt), arg_r(fx), rl, num(tb), num(rb), acc, fill, lag, paste(sprintf("'%s'", F), collapse = ", ")),
      py = paste0(PY, sprintf("p = BC._bc_prepare(s, 'etf', 'idx', %s, %s, %s, %s, %d, %s, %s, '%s', '%s', %d)\nresult = {k: p[k] for k in (%s)}",
                  arg_py(ter), num(lev), arg_py(rt), arg_py(fx), rl, num(tb), num(rb), acc, fill, lag, paste(sprintf("'%s'", F), collapse = ", "))),
      jl = paste0(JL, sprintf("p = BC._bc_prepare(s, \"etf\", \"idx\", %s, %s, %s, %s, %d, %s, %s, \"%s\", \"%s\", %d)\nresult = SL.RList(%s)",
                  arg_jl(ter), num(lev), arg_jl(rt), arg_jl(fx), rl, num(tb), num(rb), acc, fill, lag,
                  paste(sprintf("\"%s\" => getfield(p, :%s)", F, F), collapse = ", "))),
      inputs = list(s = s), conds = TRUE)
  } else if (art == "d") {
    n <- pick(c(3, 4, 25, 300, 1500))
    r <- rnorm(n, 2e-4, pick(c(1e-4, 0.01)))
    if (coin(0.3)) r[sample.int(n, 1)] <- pick(list(NA, NaN, Inf, -2, -0.9999995))
    m <- if (n <= 4) n else pick(c(3, 4, n %/% 2, n))
    pos <- sort(sample.int(n, m)); if (!1L %in% pos && coin(0.5)) pos <- sort(c(1L, pos[-1]))
    logp <- log(pick(c(1, 50))) + cumsum(c(0, rnorm(m - 1, 2e-4, 0.01)))
    d0 <- 12000 + sample(0:5000, 1); dd <- d0 + cumsum(sample(c(1, 1, 1, 3), n, replace = TRUE))
    fuzz_case(sprintf("d%05d", kk),
      r = "SimLev:::.bc_diagnostics(r, seq_along(r), list(pos = as.integer(pos), logp = logp), as.Date(dd))",
      py = paste0(PY, "result = BC._bc_diagnostics(r, np.arange(len(r)), {'pos': np.asarray(pos, dtype=np.int64) - 1, 'logp': np.asarray(logp, dtype=np.float64)}, np.asarray(dd, dtype=np.float64))"),
      jl = paste0(JL, "result = BC._bc_diagnostics(r, 1:length(r), (pos = Int.(pos), logp = Float64.(logp)), Float64.(dd))"),
      inputs = list(r = r, pos = pos, logp = logp, dd = dd), conds = TRUE)
  } else if (art == "t") {
    nr <- pick(c(1, 2, 5, 40)); G <- pick(c(1, 3, 12))
    e <- matrix(round(rnorm(nr * G, 0, 0.02), pick(c(2, 4, 10))), nr)
    if (coin(0.4)) e[sample.int(nr * G, max(1, nr * G %/% 10))] <- pick(list(NA, NaN, Inf, -Inf))
    if (coin(0.3) && G > 1) e[, G] <- e[, 1]
    for (j in seq_len(G)) if (!any(is.finite(e[, j]))) e[1, j] <- 0.01
    g <- sort(runif(G, -2, 2))
    fuzz_case(sprintf("t%05d", kk),
      r = sprintf("SimLev:::.bc_metric_table(matrix(e, %d), g)", nr),
      py = paste0(PY, sprintf("result = BC._bc_metric_table(np.reshape(np.atleast_1d(np.asarray(e, dtype=np.float64)), (%d, %d), order='F'), np.atleast_1d(np.asarray(g, dtype=np.float64)))", nr, G)),
      jl = paste0(JL, sprintf("result = BC._bc_metric_table(reshape(Float64.(vcat(e)), %d, %d), Float64.(vcat(g)))", nr, G)),
      inputs = list(e = as.vector(e), g = g), conds = TRUE)
  } else if (art == "c") {
    n <- pick(c(40, 300, 1200)); lev <- pick(LEV); s <- daten(n, lev)
    a <- list(product = "etf", index = "idx", ter = pick(c(0, 0.5)), leverage = lev, rate = "rate")
    if (coin(0.4)) a$params <- pick(list(list(drag = 0.3), list(drag = -0.2, spread = 0.5), list(beta = 1.02)))
    if (coin(0.5)) a$fill <- pick(c("locf", "linear", "stine", "model"))
    sp <- pick(list(NULL, "none", "inception", "datum"))
    if (identical(sp, "datum")) {
      ob <- which(!is.na(s$etf))
      sp <- if (length(ob) && coin(0.9)) format(s$date[ob[pmin(length(ob), pick(c(1, 3, 10)))]] - pick(c(0, 1))) else "2040-01-01"
    }
    if (!is.null(sp)) a$splice <- sp
    if (coin(0.3)) a$rebase <- pick(c(100, 1))
    if (coin(0.2)) a$lag <- pick(c(1, -1, 2))
    if (coin(0.2)) a$accrual <- "geometric"
    if (coin(0.2)) a$index_fill <- pick(c("linear", "stine"))
    fuzz_case(sprintf("c%05d", kk),
      r = sprintf("b <- backcast(data = s, %s); list(b, attr(b, 'params'), attr(b, 'splice_date'))", kw(a, arg_r, " = ")),
      py = paste0(PY, sprintf("b = BC.backcast(data=s, %s)\nresult = [b, b.attrs['params'], b.attrs['splice_date']]", kw(a, arg_py, "="))),
      jl = paste0(JL, sprintf("b = BC.backcast(; data = s, %s)\nresult = Any[b, SL.attrs(b)[\"params\"], SL.attrs(b)[\"splice_date\"]]", kw(a, arg_jl, " = ", TRUE))),
      inputs = list(s = s), conds = TRUE)
  } else if (art == "e") {
    n <- pick(c(25, 60, 400)); lev <- pick(LEV); s <- daten(n, lev)
    a <- list(ter = 0.5, leverage = lev, rate = "rate", validate = FALSE)
    w <- pick(1:6)
    if (w == 1) { a$model <- pick(c("linear", "spline")); a$fit <- I(c("drag", "beta")) }
    if (w == 2) a$fit <- I(c("drag", "spread"))
    if (w == 3) { a$lag <- "auto"; if (coin(0.5)) s$etf[seq(2, n, by = 2)] <- NA }
    if (w == 4) { a$start <- format(s$date[n - pick(c(5, 15, 40))]) }
    if (w == 5) { a$model <- "linear"; s$etf[seq(2, n, by = 2)] <- NA }
    if (w == 6) { a$objective <- "return"; a$horizon <- pick(c(5, 50, 400)) }
    fuzz_case(sprintf("e%05d", kk),
      r = sprintf("f <- backcast_fit(s, 'etf', 'idx', %s); list(f$fitted, f$lag, f$window, f$inception)", kw(a, arg_r, " = ")),
      py = paste0(PY, sprintf("f = BC.backcast_fit(s, 'etf', 'idx', %s)\nresult = [f['fitted'], f['lag'], f['window'], f['inception']]", kw(a, arg_py, "="))),
      jl = paste0(JL, sprintf("f = BC.backcast_fit(s, \"etf\", \"idx\"; %s)\nresult = Any[f[\"fitted\"], f[\"lag\"], f[\"window\"], f[\"inception\"]]", kw(a, arg_jl, " = ", TRUE))),
      inputs = list(s = s), conds = TRUE)
  } else if (art == "o") {
    m <- pick(c(5:60, 200, 750, 2500)); r <- rnorm(m, 3e-4, 0.012)
    if (coin(0.2)) r[sample.int(m, 1)] <- pick(list(NA, NaN, Inf))
    if (coin(0.05)) r[sample.int(m, 1)] <- -3
    no <- sample(2:min(m, 80), 1); pos <- sort(sample.int(m, no)); logp <- cumsum(rnorm(no, 0, 0.02)) + 4
    ob <- pick(c("level", "return", "hybrid")); ls <- pick(c("rmse", "mse", "mae", "median", "max"))
    h <- pick(c(1, 1, 5, 21, no + 3)); hw <- runif(1)
    fuzz_case(sprintf("o%05d_%s_%s", kk, ob, ls),
      r = sprintf("ob <- list(pos = as.integer(pos), logp = logp); list(SimLev:::.bc_objective(r, seq_along(r), ob, '%s', %s, '%s', %s), SimLev:::.bc_errors(r, seq_along(r), ob, '%s', %s), SimLev:::.bc_loss(r, '%s'))",
                  ob, num(h), ls, num(hw), ob, num(h), ls),
      py = paste0(PY, sprintf("ob = {'pos': np.asarray(pos, dtype=np.int64) - 1, 'logp': np.asarray(logp, dtype=np.float64)}\nw = np.arange(len(r))\nresult = [BC._bc_objective(r, w, ob, '%s', %s, '%s', %s), BC._bc_errors(r, w, ob, '%s', %s), BC._bc_loss(r, '%s')]",
                  ob, num(h), ls, num(hw), ob, num(h), ls)),
      jl = paste0(JL, sprintf("ob = (pos = Int.(pos), logp = Float64.(logp)); w = 1:length(r)\nresult = Any[BC._bc_objective(r, w, ob, \"%s\", %s, \"%s\", %s), BC._bc_errors(r, w, ob, \"%s\", %s), BC._bc_loss(r, \"%s\")]",
                  ob, num(h), ls, num(hw), ob, num(h), ls)),
      inputs = list(r = r, pos = pos, logp = logp), conds = TRUE)
  } else {
    n <- pick(c(120, 400, 1500)); lev <- pick(LEV); s <- daten(n, lev)
    a <- list(ter = pick(c(0.5, 0)), leverage = lev, rate = "rate", validate = coin(0.3))
    weg <- pick(c("brent", "brent", "gitter", "zwei", "drei", "ohne"))
    if (weg == "gitter") {
      a$method <- "grid"
      if (coin(0.8)) a$grid <- I(pick(list(seq(-1, 1, by = 0.05), seq(-3, 3, by = 0.25), c(0.5, 0.6), seq(0.9, 1.1, by = 0.01))))
      a$fit <- pick(c("drag", "beta", "spread"))
    }
    if (weg == "zwei") a$fit <- I(pick(list(c("drag", "beta"), c("spread", "beta"))))
    if (weg == "drei") a$fit <- I(c("drag", "spread", "beta"))
    if (weg == "ohne") { a$fit <- I(character(0)); a$fixed <- list(drag = 0.2, beta = 1.01) }
    if (weg == "brent" && coin(0.3)) a$fit <- pick(c("spread", "beta"))
    if (coin(0.4)) a$objective <- pick(c("return", "hybrid"))
    if (coin(0.6)) a$loss <- pick(c("rmse", "mse", "mae", "median", "max"))
    if (!is.null(a$objective) && coin(0.5)) a$horizon <- pick(c(1, 3, 5))
    if (identical(a$objective, "hybrid")) a$hybrid_weight <- pick(c(0, 0.5, 0.99, 1))
    if (coin(0.15)) { a$model <- pick(c("linear", "spline")); if (!is.null(a$fit) && any(a$fit == "beta")) a$fit <- I("drag") }
    if (coin(0.1)) a$lag <- "auto"
    if (coin(0.1)) a$accrual <- "geometric"
    if (coin(0.1)) a$bounds <- list(drag = c(-2, 2))
    fuzz_case(sprintf("f%05d_%s", kk, weg),
      r = sprintf("f <- backcast_fit(s, 'etf', 'idx', %s); list(f[c('params', 'fitted', 'loss_value', 'convergence', 'lag', 'grid', 'grid_metrics', 'validation', 'diagnostics', 'diagnostics_unfitted', 'drag_per_day')], backcast(f)$value)", kw(a, arg_r, " = ")),
      py = paste0(PY, sprintf("f = BC.backcast_fit(s, 'etf', 'idx', %s)\nresult = [{k: f[k] for k in ('params', 'fitted', 'loss_value', 'convergence', 'lag', 'grid', 'grid_metrics', 'validation', 'diagnostics', 'diagnostics_unfitted', 'drag_per_day')}, np.asarray(BC.backcast(fit=f)['value'])]", kw(a, arg_py, "="))),
      jl = paste0(JL, sprintf("f = BC.backcast_fit(s, \"etf\", \"idx\"; %s)\nresult = Any[SL.RList([k => f[k] for k in (\"params\", \"fitted\", \"loss_value\", \"convergence\", \"lag\", \"grid\", \"grid_metrics\", \"validation\", \"diagnostics\", \"diagnostics_unfitted\", \"drag_per_day\")]...), BC.backcast(f)[\"value\"]]", kw(a, arg_jl, " = ", TRUE))),
      inputs = list(s = s), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

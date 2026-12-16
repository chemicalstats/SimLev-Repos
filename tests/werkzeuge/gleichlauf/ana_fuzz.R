# tests/werkzeuge/gleichlauf/ana_fuzz.R – Fuzz von signal_analysis und den Periodenrenditen von .of_returns, deren
# Rechnungen seit 1.7.0 im Kern liegen (core/slc_ind_ana.cpp, core/slc_ueb_ana.cpp; bis 1.6.6 rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/ana_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul ana_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   a  signal_analysis: 60 bis 1500 Kalender- oder Werktage, unsortiert, doppelte Tage, Attribut filled; horizon 1 bis
#      40, step NULL, kleiner oder größer als horizon; bins 2 bis 8 oder breaks (auch mit leerem Randbereich); Signale
#      stetig, mit wenigen Werten, 0/1, mit -0 und 0, mit NA; Bereiche mit einem Wert, ohne Schwankung, Welch-Rückfall;
#      signal2 und bins2, splits 1 bis 5, degree 0 bis 6 (auch mit ausfallendem Koeffizienten); Kurs 0 (Abbruch);
#   p  .of_returns: day, week, month, ohne und mit Datum, 1 bis 6 Spalten, 30 bis 900 Tage, NA/NaN/Inf/-1, Spalte nur NA,
#      doppelte Tage, risk_free, Meldungen (Inf, eine Periode, Werte unter -1);
#   f  .sl_poly_fit (Python/Julia _poly_lm): n 3 bis 200, Grad 0 bis 6, Ausreißer, Bindungen, x konstant, y mit Inf.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261140)
ref_bereich("ana_fuzz", alle = TRUE); ref_init("ana_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- paste0("import numpy as np\nimport pandas as pd\nimport simlev\nfrom simlev import _ind_analysis_tests as AT\n",
             "import simlev._ueb_overfitting as OF\n")
JL <- "AT = SL.AnalysisTests\nOF = SL.Overfitting\n"
lst <- function(v, f) paste(vapply(v, f, ""), collapse = ", ")
SA <- "; if (!is.null(sa$table2d)) { sa$table2d$n <- unclass(sa$table2d$n); dimnames(sa$table2d$n) <- unname(dimnames(sa$table2d$n)) }; sa"

signal <- function(n) {
  s <- switch(pick(1:7),
              round(rnorm(n), pick(c(1, 3, 8))),
              sample(c(-1, 0, 1), n, TRUE),
              sample(c(0, 1), n, TRUE),
              sample(c(-0, 0, 1, 2), n, TRUE),
              c(runif(n - 1, -1, 1), 5)[sample.int(n)],
              { v <- runif(n); v[sample.int(n, 1)] <- pick(c(1000, -50)); v },
              rep(c(1, 2, 3), length.out = n))
  if (coin(0.25)) s[sample.int(n, max(1, n %/% 20))] <- NA
  s
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("a", "a", "a", "a", "a", "a", "p", "p", "p", "f")[kk %% 10 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "a") {
    n <- pick(c(60, 200, 500, 1500))
    dd <- seq.Date(as.Date("2015-01-01") + sample.int(400, 1), by = "day", length.out = n)
    if (coin(0.25)) dd <- dd[as.integer(format(dd, "%u")) < 6]
    n <- length(dd)
    px <- switch(pick(c(1, 1, 1, 1, 2, 3)), 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)), 2^(0:(n - 1) %% 1000),
                 round(100 * cumprod(1 + rnorm(n, 0, 0.002)), 2))
    if (coin(0.04)) px[sample.int(n, 1)] <- 0
    d <- data.frame(date = dd, a = px, sig = signal(n))
    s2 <- coin(0.3); if (s2) d$s2 <- signal(n)
    if (coin(0.15)) { k <- sample.int(n, min(5, n)); d <- rbind(d, d[k, ]); d$a[n + seq_along(k)] <- d$a[n + seq_along(k)] * 1.001 }
    if (coin(0.15)) d <- d[sample.int(nrow(d)), ]
    rownames(d) <- NULL
    fl <- NULL
    if (coin(0.15)) fl <- data.frame(a = runif(nrow(d)) < 0.2)
    h <- pick(c(1, 2, 5, 10, 21, 40)); h <- min(h, max(1, n %/% 30))
    stp <- pick(list(NULL, NULL, 1, 2, h, h + 3)); if (!is.null(stp) && (n - h) / stp < 30) stp <- 1L
    args <- sprintf("horizon = %d", h); argp <- sprintf("horizon=%d", h); argj <- sprintf("horizon = %d", h)
    if (!is.null(stp)) { args <- c(args, sprintf("step = %d", stp)); argp <- c(argp, sprintf("step=%d", stp)); argj <- c(argj, sprintf("step = %d", stp)) }
    if (coin(0.3)) {
      v <- d$sig[is.finite(d$sig)]
      br <- sort(unique(c(pick(c(min(v) - 1, -1e3)), quantile(v, runif(pick(1:3)), names = FALSE),
                          pick(c(max(v) + 1, 1e3, max(v) + 500)))))
      if (coin(0.2)) br <- c(br, max(br) + 10)
      if (length(br) < 3) br <- c(br[1], (br[1] + br[length(br)]) / 2, br[length(br)])
      bs <- paste(num(br), collapse = ", ")
      args <- c(args, sprintf("breaks = c(%s)", bs)); argp <- c(argp, sprintf("breaks=[%s]", bs)); argj <- c(argj, sprintf("breaks = [%s]", bs))
    } else {
      b <- pick(2:8); args <- c(args, sprintf("bins = %d", b)); argp <- c(argp, sprintf("bins=%d", b)); argj <- c(argj, sprintf("bins = %d", b))
    }
    if (s2) { b2 <- pick(2:4); args <- c(args, sprintf("signal2 = 's2', bins2 = %d", b2)); argp <- c(argp, sprintf("signal2='s2', bins2=%d", b2)); argj <- c(argj, sprintf("signal2 = \"s2\", bins2 = %d", b2)) }
    sp <- pick(c(1, 1, 2, 3, 5)); if (sp > 1) { args <- c(args, sprintf("splits = %d", sp)); argp <- c(argp, sprintf("splits=%d", sp)); argj <- c(argj, sprintf("splits = %d", sp)) }
    dg <- pick(c(0, 1, 2, 2, 3, 5, 6)); args <- c(args, sprintf("degree = %d", dg)); argp <- c(argp, sprintf("degree=%d", dg)); argj <- c(argj, sprintf("degree = %d", dg))
    ar <- if (is.null(fl)) "" else "attr(d, 'filled') <- as.matrix(fl); "
    ap <- if (is.null(fl)) "" else "d.attrs['filled'] = fl\n"
    aj <- if (is.null(fl)) "" else "SL.attrs(d)[\"filled\"] = fl\n"
    fuzz_case(id,
      r = paste0(ar, sprintf("sa <- signal_analysis(d, 'sig', 'a', %s)", paste(args, collapse = ", ")), SA),
      py = paste0(PY, ap, sprintf("result = AT.signal_analysis(d, 'sig', 'a', %s)", paste(argp, collapse = ", "))),
      jl = paste0(JL, aj, sprintf("result = AT.signal_analysis(d, \"sig\", \"a\"; %s)", paste(argj, collapse = ", "))),
      inputs = if (is.null(fl)) list(d = d) else list(d = d, fl = fl), conds = TRUE)
  } else if (art == "p") {
    n <- pick(c(30, 60, 200, 900)); k <- pick(1:6)
    R <- matrix(rnorm(n * k, 3e-4, 0.01), n, dimnames = if (coin(0.7)) list(NULL, letters[seq_len(k)]) else NULL)
    if (coin(0.3)) R[sample.int(n * k, max(1, n * k %/% 50))] <- pick(list(NA_real_, NaN, -1))
    if (coin(0.07)) R[sample.int(n * k, 1)] <- Inf
    if (coin(0.15) && k > 1) R[, pick(seq_len(k))] <- NA
    if (coin(0.04)) R[sample.int(n * k, 1)] <- -1.5
    fr <- pick(c("day", "week", "week", "month", "month"))
    dts <- NULL
    if (coin(0.85)) {
      dts <- sort(as.Date("2015-01-01") + sample.int(pick(c(n, 2 * n, 30 * n)), n, replace = coin(0.3)))
      if (coin(0.05)) dts <- rep(dts[1], n)
    }
    rf <- pick(c(0, 0, 2, -1, 0.5))
    if (is.null(dts)) {
      rr <- sprintf("SimLev:::.of_returns(R, '%s', risk_free = %s)", fr, num(rf))
      pp <- sprintf("result = OF._of_returns(R, '%s', risk_free=%s)", fr, num(rf))
      jj <- sprintf("result = OF._of_returns(R, \"%s\", nothing, %s)", fr, num(rf))
      inp <- list(R = R)
    } else {
      rr <- sprintf("SimLev:::.of_returns(R, '%s', dts, risk_free = %s)", fr, num(rf))
      pp <- sprintf("result = OF._of_returns(R, '%s', dts, risk_free=%s)", fr, num(rf))
      jj <- sprintf("result = OF._of_returns(R, \"%s\", dts, %s)", fr, num(rf))
      inp <- list(R = R, dts = dts)
    }
    fuzz_case(id, r = rr, py = paste0(PY, pp), jl = paste0(JL, jj), inputs = inp, conds = TRUE)
  } else {
    n <- pick(c(3, 5, 10, 40, 200)); dg <- pick(0:6)
    x <- switch(pick(1:4), rnorm(n), round(runif(n, 0, 5)), { v <- runif(n); v[1] <- 1000; v }, rep(2, n))
    y <- 0.3 * x + rnorm(n, 0, 0.1)
    if (coin(0.05)) y[sample.int(n, 1)] <- Inf
    fuzz_case(id,
      r = sprintf("m <- SimLev:::.sl_poly_fit(x, y, %d); list(m[c('coefficients', 'fitted', 'degree', 'basis')], m$r_squared)", dg),
      py = paste0(PY, sprintf("model, r2 = AT._poly_lm(pd.DataFrame({'signal': x, 'forward': y}), %d)\nresult = [model, r2]", dg)),
      jl = paste0(JL, sprintf("model, r2 = AT._poly_lm(SL.RFrame(\"signal\" => x, \"forward\" => y), %d)\nresult = [model, r2]", dg)),
      inputs = list(x = x, y = y), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

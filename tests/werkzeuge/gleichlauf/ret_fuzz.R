# tests/werkzeuge/gleichlauf/ret_fuzz.R – Fuzz der Periodenrenditen aus Kursreihen, deren Rechnungen seit 1.7.0 im Kern
# liegen (core/slc_gre_ret.cpp; bis 1.6.6 rechneten R, Python und Julia sie je für sich): .period_gross, portfolio_returns,
# bootstrap_pooled, series_shift_return, .opt_returns und die Fensterrenditen von portfolio_rolling.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/ret_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul ret_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   g  .period_gross direkt (year/quarter/month, mit und ohne Funktionsname/Land): fehlende Perioden, führende und
#      hintere NA, NaN, Niveaus <= 0 und Inf (Meldung), eine Periode, selten fehlende Daten;
#   p  portfolio_returns: mehrere Kandidaten, negative Gewichte, eine Spalte, Spalten in anderer Reihenfolge;
#   b  bootstrap_pooled: target unbenannt/benannt (auch für die Inflation), weights, country_weights, periods, L;
#   s  series_shift_return: Renditen und Kurse, NA, unsortiert, ohne Datum, fehlende Daten, ppy gesetzt/Standard;
#   o  .opt_returns direkt und portfolio_optimize auf Kursen (day/week/month, filled, angebrochene letzte Periode,
#      sehr kurze Daten);
#   r  portfolio_rolling: window und periods, every, day/week/month mit filled, unzulässige Kurse in Fenstern.
# Warnungen, Hinweise und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261149)
ref_bereich("ret_fuzz", alle = TRUE); ref_init("ret_fuzz")

num <- function(v) { s <- sprintf("%.17g", v); s[s == "-0"] <- "-0.0"; s }
vr <- function(v) sprintf("c(%s)", paste(num(v), collapse = ", "))
vp <- function(v) sprintf("[%s]", paste(num(v), collapse = ", "))
sr <- function(v) sprintf("c(%s)", paste0("'", v, "'", collapse = ", "))
sp <- function(v) sprintf("[%s]", paste0("'", v, "'", collapse = ", "))
sj <- function(v) sprintf("[%s]", paste0("\"", v, "\"", collapse = ", "))
nr_ <- function(w) sprintf("c(%s)", paste(sprintf("%s = %s", names(w), num(w)), collapse = ", "))
np_ <- function(w) sprintf("pd.Series({%s})", paste(sprintf("'%s': %s", names(w), num(w)), collapse = ", "))
nj_ <- function(w) sprintf("SL.named(%s)", paste(sprintf("\"%s\" => %s", names(w), num(w)), collapse = ", "))
PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom namensraum import namensraum\nPL = namensraum('_gnu_planning', '_por_planning', '_boo_planning', '_kon_planning')\nfrom simlev import _por_optimize as O\n"
JL <- "PL = SL.Planning; O = SL.Optimize\n"

# Kalender: Tage (alle, Werktage, lückenhaft), Wochen oder Monate
tage <- function(n, art = pick(c("t", "w", "l", "wo", "mo"))) {
  s <- as.Date("1950-01-01") + sample.int(45000, 1)
  if (n == 0) return(s[0])
  switch(art,
         t = s + seq_len(n) - 1L,
         w = { z <- s + seq_len(ceiling(n * 1.5) + 7) - 1L; z[as.integer(format(z, "%u")) <= 5][seq_len(n)] },
         l = s + cumsum(sample(c(1L, 1L, 1L, 2L, 3L, 9L, 40L), n, TRUE)),
         wo = s + 7L * (seq_len(n) - 1L),
         mo = seq.Date(s, by = "month", length.out = n))
}
kurs <- function(n, schlecht = 0, sd = pick(c(0.003, 0.01, 0.03)), p = 1) {
  x <- 100 * exp(cumsum(rnorm(n, 2e-4, sd)))
  if (n && coin(0.35 * p)) x[sample.int(n, min(n, pick(1:30)))] <- NA
  if (n && coin(0.2 * p)) x[seq_len(sample.int(n, max(1, n %/% 3)))] <- NA
  if (n && coin(0.12 * p)) x[seq(n - sample.int(max(1, n %/% 3), 1) + 1, n)] <- NA
  if (n > 20 && coin(0.15 * p)) { a <- sample.int(n - 10, 1); x[a:(a + pick(c(5, 10)))] <- NA }
  if (n && coin(0.05)) x[sample.int(n, 1)] <- NaN
  if (n && coin(schlecht)) x[sample.int(n, 1)] <- pick(c(0, -3, Inf, -Inf))
  x
}
mit_filled <- function(d, nm) {
  n <- nrow(d); fs <- nm[sort(sample.int(length(nm), pick(seq_along(nm))))]
  fl <- matrix(FALSE, n, length(fs), dimnames = list(NULL, fs))
  for (a in fs) { w <- as.integer(format(d$date, "%u")); fl[, a] <- if (coin(0.5)) w >= 6 else runif(n) < 0.1 }
  list(fl = fl,
       r = "attr(d, 'filled') <- fl\n",
       py = sprintf("d.attrs['filled'] = pd.DataFrame(np.asarray(fl, dtype=bool).reshape(%d, %d), columns=%s)\n", n, length(fs), sp(fs)),
       jl = sprintf("SL.attrs(d)[\"filled\"] = SL.RFrame(%s)\n",
                    paste(sprintf("\"%s\" => Bool.(fl[:, %d])", fs, seq_along(fs)), collapse = ", ")))
}
leer <- list(r = "", py = "", jl = "")
fall <- function(id, r, py, jl, inp, pre = leer)
  fuzz_case(id, r = paste0(pre$r, r), py = paste0(PY, pre$py, py), jl = paste0(JL, pre$jl, jl), inputs = inp, conds = TRUE)

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("g", "g", "p", "b", "b", "s", "s", "o", "o", "r", "r", "r")[kk %% 12 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "g") {
    fr <- pick(c("year", "quarter", "month")); k <- pick(1:3); nm <- c("a", "b", "c")[seq_len(k)]
    n <- pick(c(1, 5, 60, 400, 2500, 4000)); ta <- pick(c("t", "w", "l", "wo", "mo"))
    d <- data.frame(date = tage(n, ta))
    for (a in nm) d[[a]] <- kurs(n, schlecht = 0.12, p = 0.6)
    if (n > 3 && coin(0.03)) d$date[sample.int(n, 1)] <- NA
    mitfn <- coin(0.5)
    ra <- if (mitfn) ", 'portfolio_returns', 'xx'" else ""
    pa <- if (mitfn) ", 'portfolio_returns', 'xx'" else ""
    ja <- if (mitfn) ", \"portfolio_returns\", \"xx\"" else ""
    fall(id, sprintf("SimLev:::.period_gross(d, %s, '%s'%s)", sr(nm), fr, ra),
         sprintf("result = PL._period_gross(d, %s, '%s'%s)", sp(nm), fr, pa),
         sprintf("result = PL._period_gross(d, %s, \"%s\"%s)", sj(nm), fr, ja), list(d = d))
  } else if (art == "p") {
    fr <- pick(c("year", "quarter", "month")); n <- pick(c(30, 300, 1500, 4000))
    nm <- c("a", "b", "c", "d")
    d <- data.frame(date = tage(n, pick(c("t", "w", "l"))))
    for (a in nm) d[[a]] <- kurs(n, schlecht = 0.03)
    nk <- pick(1:3); cr <- cp <- cj <- character(0)
    for (j in seq_len(nk)) {
      s <- nm[sort(sample.int(4, pick(1:3)))]; if (coin(0.3)) s <- rev(s)
      w <- round(runif(length(s), -0.5, 2), 3); if (sum(w) <= 0) w[1] <- w[1] + 1 - sum(w); names(w) <- s
      cr <- c(cr, sprintf("p%d = %s", j, nr_(w))); cp <- c(cp, sprintf("'p%d': %s", j, np_(w)))
      cj <- c(cj, sprintf("\"p%d\" => %s", j, nj_(w)))
    }
    fall(id, sprintf("portfolio_returns(d, list(%s), '%s')", paste(cr, collapse = ", "), fr),
         sprintf("result = PL.portfolio_returns(d, {%s}, frequency='%s')", paste(cp, collapse = ", "), fr),
         sprintf("result = PL.portfolio_returns(d, SL.RList(%s); frequency = \"%s\")", paste(cj, collapse = ", "), fr),
         list(d = d))
  } else if (art == "b") {
    fr <- pick(c("year", "year", "quarter", "month")); nl <- pick(1:3); ln <- c("de", "us", "ch")[seq_len(nl)]
    ds <- list()
    for (l in ln) {
      n <- pick(c(400, 1500, 4000)); d <- data.frame(date = tage(n, pick(c("w", "t", "mo"))))
      d$aktien <- kurs(n); d$anleihen <- kurs(n, sd = 0.003); d$cpi <- 100 * exp(cumsum(rnorm(n, 1e-4, 0.001)))
      if (coin(0.2)) d$cpi[seq_len(sample.int(n, 1))] <- NA
      ds[[l]] <- d
    }
    cols <- if (coin(0.5)) "aktien" else c("aktien", "anleihen")
    nn <- pick(c(3, 10)); sd0 <- sample.int(999, 1)
    a <- sprintf("n = %d, seed = %d", nn, sd0); ap <- sprintf("n=%d, seed=%d", nn, sd0); aj <- sprintf("n = %d, seed = %d", nn, sd0)
    add <- function(r, p, j) { a <<- paste(a, r, sep = ", "); ap <<- paste(ap, p, sep = ", "); aj <<- paste(aj, j, sep = ", ") }
    inf <- coin(0.5)
    if (inf) add("inflation = 'cpi'", "inflation='cpi'", "inflation = \"cpi\"")
    add(sprintf("frequency = '%s'", fr), sprintf("frequency='%s'", fr), sprintf("frequency = \"%s\"", fr))
    if (coin(0.5)) { y <- pick(c(2, 5, 12)); add(sprintf("years = %d", y), sprintf("years=%d", y), sprintf("years = %d", y)) }
    else if (coin(0.4)) { p <- pick(c(3, 17)); add(sprintf("periods = %d", p), sprintf("periods=%d", p), sprintf("periods = %d", p)) }
    else add("years = 3", "years=3", "years = 3")
    if (coin(0.4)) { L <- pick(c(1, 2.5, 6)); add(sprintf("L = %s", num(L)), sprintf("L=%s", num(L)), sprintf("L = %s", num(L))) }
    if (length(cols) == 2 && coin(0.6)) {
      if (coin(0.5)) { w <- round(runif(2, 0.1, 3), 2); add(sprintf("weights = %s", vr(w)), sprintf("weights=%s", vp(w)), sprintf("weights = %s", vp(w))) }
      else { w <- c(anleihen = 0.4, aktien = 0.6); add(sprintf("weights = %s", nr_(w)), sprintf("weights=%s", np_(w)), sprintf("weights = %s", nj_(w))) }
    }
    if (nl > 1 && coin(0.4)) {
      cw <- round(runif(nl, 0.1, 2), 2)
      if (coin(0.5)) add(sprintf("country_weights = %s", vr(cw)), sprintf("country_weights=%s", vp(cw)), sprintf("country_weights = %s", vp(cw)))
      else { names(cw) <- rev(ln); add(sprintf("country_weights = %s", nr_(cw)), sprintf("country_weights=%s", np_(cw)), sprintf("country_weights = %s", nj_(cw))) }
    }
    if (coin(0.6)) {
      if (coin(0.5)) { t <- pick(c(-3, 2, 5, 40)); add(sprintf("target = %s", num(t)), sprintf("target=%s", num(t)), sprintf("target = %s", num(t))) }
      else {
        t <- c(aktien = pick(c(4, 7))); if (inf && coin(0.6)) t <- c(t, cpi = 2); if (length(cols) == 2 && coin(0.4)) t <- c(t, anleihen = 1)
        add(sprintf("target = %s", nr_(t)), sprintf("target=%s", sprintf("{%s}", paste(sprintf("'%s': %s", names(t), num(t)), collapse = ", "))),
            sprintf("target = %s", nj_(t)))
      }
    }
    fall(id, sprintf("bootstrap_pooled(ds, %s, %s)", sr(cols), a), sprintf("result = PL.bootstrap_pooled(ds, %s, %s)", sp(cols), ap),
         sprintf("result = PL.bootstrap_pooled(ds, %s; %s)", sj(cols), aj), list(ds = ds))
  } else if (art == "s") {
    ty <- pick(c("returns", "prices")); n <- pick(c(2, 10, 250, 3000)); k <- pick(1:2); nm <- c("us", "eu")[seq_len(k)]
    d <- data.frame(date = tage(n, pick(c("t", "w", "l", "mo"))))
    for (a in nm) d[[a]] <- if (ty == "returns") exp(rnorm(n, 3e-4, 0.01)) else kurs(n)
    if (ty == "returns" && coin(0.3)) d[[nm[1]]][sample.int(n, min(n, 3))] <- NA
    if (ty == "prices") for (a in nm) if (sum(!is.na(d[[a]])) < 2) d[[a]][c(1, n)] <- c(100, 101)
    if (n > 3 && coin(0.25)) { d <- d[sample.int(n), , drop = FALSE]; rownames(d) <- NULL }
    if (ty == "returns" && n > 3 && coin(0.15)) d$date[sample.int(n, 1)] <- NA
    if (coin(0.15)) d$date <- NULL
    t <- pick(c(-5, 0, 3, 8))
    tr <- num(t); tp <- num(t); tj <- num(t)
    if (k == 2 && coin(0.4)) { tw <- c(eu = 2, us = 6); tr <- nr_(tw); tp <- np_(tw); tj <- nj_(tw) }
    pr <- pp <- pj <- ""
    if (coin(0.3)) { q <- pick(c(12, 252, 365.25)); pr <- sprintf(", ppy = %s", num(q)); pp <- sprintf(", ppy=%s", num(q)); pj <- sprintf(", ppy = %s", num(q)) }
    fall(id, sprintf("x <- series_shift_return(d, %s, %s, type = '%s'%s); list(x, attr(x, 'shift'))", sr(nm), tr, ty, pr),
         sprintf("x = PL.series_shift_return(d, %s, %s, type='%s'%s)\nresult = [x, x.attrs['shift']]", sp(nm), tp, ty, pp),
         sprintf("x = PL.series_shift_return(d, %s, %s; type = \"%s\"%s)\nresult = Any[x, SL.attrs(x)[\"shift\"]]", sj(nm), tj, ty, pj),
         list(d = d))
  } else if (art == "o") {
    fr <- pick(c("day", "week", "month")); k <- pick(2:3); nm <- c("a", "b", "c")[seq_len(k)]
    n <- pick(c(0, 3, 9, 20, 120, 900, 2500))
    d <- data.frame(date = tage(n, pick(c("t", "w", "l"))))
    for (a in nm) d[[a]] <- kurs(n)
    pre <- leer; inp <- list(d = d)
    if (n >= 1 && fr == "day" && coin(0.5)) { f <- mit_filled(d, nm); pre <- f; inp$fl <- f$fl }
    if (coin(0.5)) {
      fall(id, sprintf("SimLev:::.opt_returns(d, %s, '%s')", sr(nm), fr), sprintf("result = O._opt_returns(d, %s, '%s')", sp(nm), fr),
           sprintf("result = O._opt_returns(d, %s, \"%s\")", sj(nm), fr), inp, pre)
    } else {
      m <- pick(c("min_variance", "inverse_vol", "equal", "max_sharpe"))
      fall(id, sprintf("portfolio_optimize(d, %s, method = '%s', frequency = '%s')", sr(nm), m, fr),
           sprintf("result = O.portfolio_optimize(d, assets=%s, method='%s', frequency='%s')", sp(nm), m, fr),
           sprintf("result = O.portfolio_optimize(d; assets = %s, method = \"%s\", frequency = \"%s\")", sj(nm), m, fr), inp, pre)
    }
  } else {
    fr <- pick(c("day", "week", "week", "month")); k <- pick(2:3); nm <- c("a", "b", "c")[seq_len(k)]
    n <- switch(fr, day = pick(c(300, 900, 1600)), week = pick(c(900, 2000)), month = pick(c(1500, 3000)))
    d <- data.frame(date = tage(n, pick(c("t", "w", "l"))))
    for (a in nm) d[[a]] <- kurs(n, schlecht = 0.2, p = 0.4)
    pre <- leer; inp <- list(d = d)
    if (fr == "day" && coin(0.6)) { f <- mit_filled(d, nm); pre <- f; inp$fl <- f$fl }
    m <- pick(c("min_variance", "inverse_vol", "equal"))
    ev <- pick(c("month", "quarter", "year"))
    if (coin(0.5)) {
      p <- switch(fr, day = pick(c(20, 60, 250)), week = pick(c(10, 52)), month = pick(c(3, 12)))
      xr <- sprintf("periods = %d", p); xp <- sprintf("periods=%d", p); xj <- xr
    } else { w <- pick(c(1, 2)); xr <- sprintf("window = %d", w); xp <- sprintf("window=%d", w); xj <- xr }
    fall(id, sprintf("w <- portfolio_rolling(d, %s, method = '%s', %s, every = '%s', frequency = '%s'); list(w, attr(w, 'failed_dates'), attr(w, 'decision_rows'))", sr(nm), m, xr, ev, fr),
         sprintf("w = O.portfolio_rolling(d, %s, method='%s', %s, every='%s', frequency='%s')\nresult = [w, w.attrs['failed_dates'], w.attrs['decision_rows']]", sp(nm), m, xp, ev, fr),
         sprintf("w = O.portfolio_rolling(d, %s; method = \"%s\", %s, every = \"%s\", frequency = \"%s\")\nresult = Any[w, SL.attrs(w)[\"failed_dates\"], SL.attrs(w)[\"decision_rows\"]]", sj(nm), m, xj, ev, fr),
         inp, pre)
  }
}
ref_done(); ref_schreiben()

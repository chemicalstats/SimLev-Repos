# tests/werkzeuge/gleichlauf/sig_fuzz.R – Fuzz der Signal-Bausteine (seit 1.7.0 im Kern, core/slc_ind_sig.cpp: Vergleiche,
# Verzögerung und Fortschreiben auf Handelstagen, signal_state, signal_combine; bis 1.6.6 je Sprache eine Fassung).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/sig_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul sig_fuzz:
#   v  signal_sma, signal_ema, signal_crossover (sma, ema), signal_momentum, signal_drawdown (mit und ohne window),
#      signal_threshold, signal_cross, signal_volatility auf Vektoren (Länge 0 bis 400; NA, NaN, Inf, 0, -0 und
#      negative Kurse, wo die Prüfung sie zulässt; trading ohne, zufällig, alle oder ohne TRUE; lag 0, 1, m - 1, m, m + 3;
#      Band 0 und > 0; Fenster bis über die Länge; Kurse genau auf der Schwelle; y < 0, y = 0/-0, NA in y),
#   t  dieselben Bausteine auf Tabellen (data, column; Kalendertage mit Wochenenden, Attribut filled),
#   c  signal_combine (1 bis 4 Signale, NA, 0/1-Zahlen, in R benannte Vektoren, and/or, Länge 0 und 1),
#   s  signal_state (alle NA-Kombinationen, 0/1/NaN, initial, Länge 0 und 1),
#   o  .sig_out direkt (NA, lag).
# Warnungen, Hinweise und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261127)
ref_bereich("sig_fuzz", alle = TRUE); ref_init("sig_fuzz")

PY <- paste0("from simlev import _ind_tactical as T\nfrom namensraum import namensraum\nSG = namensraum('_ind_signals', '_pz_ind')\n",
             "vek = lambda x: x if isinstance(x, pd.DataFrame) else np.atleast_1d(x)\n")
JL <- "SG = SL.Signals; T = SL.Tactical; vek(x) = x isa AbstractVector ? x : [x]\n"
num <- function(x) format(x, digits = 17)
lg <- function(b, py = FALSE) if (py) (if (b) "True" else "False") else (if (b) "TRUE" else "FALSE")

# Kursreihe der Länge n; spez: NA, NaN, Inf, 0, -0 und negative Werte einstreuen; pos: nur positive Kurse (und NA)
kurse <- function(n, spez = TRUE, pos = FALSE) {
  if (!n) return(numeric(0))
  x <- round(runif(1, 5, 300) * cumprod(1 + rnorm(n, 2e-4, pick(c(0.005, 0.02)))), pick(c(1, 2, 4)))
  if (coin(0.15) && n > 2) x[sample.int(n, max(1, n %/% 3))] <- x[1]        # Gleichstand / ruhige Abschnitte
  if (n > 3 && coin(0.5)) {
    if (coin(0.4)) x[sample.int(n, max(1, n %/% 10))] <- NA
    if (coin(0.2)) x[seq_len(sample.int(n - 1, 1))] <- NA
    if (!pos) {
      if (coin(0.2)) x[sample.int(n, 1)] <- NaN
      if (coin(0.15)) x[sample.int(n, 1)] <- pick(c(Inf, -Inf))
      if (coin(0.15)) x[sample.int(n, 2)] <- c(0, -0)
      if (coin(0.1)) x[sample.int(n, 1)] <- -x[sample.int(n, 1)]
    }
  }
  if (!pos && n >= 3 && coin(0.03)) x[1:3] <- c(0, -0, -1)
  x
}
# Handelstage: keine (NULL), zufällig, alle oder ohne TRUE
handel <- function(n) {
  if (!n || coin(0.5)) return(NULL)
  switch(pick(1:4), runif(n) < 0.7, rep(TRUE, n), rep(FALSE, n), runif(n) < 0.3)
}
lagw <- function(m) max(0, pick(c(0, 0, 1, 2, m - 1, m, m + 3)))
fenster <- function(m, lo = 1) max(lo, pick(c(lo, 2, 3, 5, 20, m, m + 5)))

# Argumente je Baustein: list(fn, r, py, jl) als Texte (ohne x/data)
baustein <- function(fn, n, m, x) {
  band <- pick(c(0, 0, 0.5, 2, 10)); lag <- lagw(m)
  a <- switch(fn,
    sma = , ema = { k <- fenster(m); list(r = sprintf("n = %d, band = %s", k, num(band)), py = sprintf("n=%d, band=%s", k, num(band)),
                                          jl = sprintf("n = %d, band = %s", k, num(band))) },
    crossover = { f <- fenster(m); s <- f + pick(c(1, 3, 20)); ty <- pick(c("sma", "ema"))
                  list(r = sprintf("fast = %d, slow = %d, type = '%s', band = %s", f, s, ty, num(band)),
                       py = sprintf("fast=%d, slow=%d, type='%s', band=%s", f, s, ty, num(band)),
                       jl = sprintf("fast = %d, slow = %d, type = \"%s\", band = %s", f, s, ty, num(band))) },
    momentum = { k <- fenster(m); th <- pick(c(0, 1, -2, 0.5))
                 list(r = sprintf("n = %d, threshold = %s, band = %s", k, num(th), num(band)),
                      py = sprintf("n=%d, threshold=%s, band=%s", k, num(th), num(band)),
                      jl = sprintf("n = %d, threshold = %s, band = %s", k, num(th), num(band))) },
    drawdown = { sd <- pick(c(5, 20, 50, 100)); bd <- min(sd, pick(c(1, 3, 10, 50))); w <- if (coin(0.5)) NA else fenster(m)
                 list(r = sprintf("sell_dd = %s, buy_dd = %s%s", num(sd), num(bd), if (is.na(w)) "" else sprintf(", window = %d", w)),
                      py = sprintf("sell_dd=%s, buy_dd=%s%s", num(sd), num(bd), if (is.na(w)) "" else sprintf(", window=%d", w)),
                      jl = sprintf("sell_dd = %s, buy_dd = %s%s", num(sd), num(bd), if (is.na(w)) "" else sprintf(", window = %d", w))) },
    threshold = { v <- x[is.finite(x)]; b <- if (length(v) && coin(0.6)) v[sample.int(length(v), 1)] else round(runif(1, 50, 150))
                  s <- b + pick(c(-1, 1)) * pick(c(1, 5, 20)); band <- pick(c(0, 0, 0.5, 3))
                  list(r = sprintf("buy = %s, sell = %s, band = %s", num(b), num(s), num(band)),
                       py = sprintf("buy=%s, sell=%s, band=%s", num(b), num(s), num(band)),
                       jl = sprintf("buy = %s, sell = %s, band = %s", num(b), num(s), num(band))) },
    volatility = { k <- fenster(m, 2); th <- pick(c(5, 15, 25, 60))
                   list(r = sprintf("n = %d, threshold = %s, band = %s, ppy = 252", k, num(th), num(band)),
                        py = sprintf("n=%d, threshold=%s, band=%s, ppy=252", k, num(th), num(band)),
                        jl = sprintf("n = %d, threshold = %s, band = %s, ppy = 252", k, num(th), num(band))) },
    cross = list(r = sprintf("band = %s", num(band)), py = sprintf("band=%s", num(band)), jl = sprintf("band = %s", num(band))))
  a$r <- paste0(a$r, sprintf(", lag = %d", lag)); a$py <- paste0(a$py, sprintf(", lag=%d", lag))
  a$jl <- paste0(a$jl, sprintf(", lag = %d", lag))
  a
}
yreihe <- function(x) {
  n <- length(x); if (!n) return(numeric(0))
  y <- switch(pick(1:4), x * runif(n, 0.97, 1.03), rev(x), -x, round(rnorm(n), 2))
  if (n > 2 && coin(0.3)) y[sample.int(n, 2)] <- c(0, -0)
  if (n > 2 && coin(0.2)) y[sample.int(n, 1)] <- NA
  y
}
# Tabelle mit Kalendertagen (wiederholter Kurs am Wochenende) oder Werktagen, optional Attribut filled
tabelle <- function(n, pos) {
  z0 <- as.numeric(as.Date("1995-01-02")) + sample(0:9000, 1)
  z <- if (coin(0.6)) z0 + seq_len(n) - 1 else { zz <- z0 + seq_len(2 * n + 10) - 1; zz[(zz + 4) %% 7 >= 1 & (zz + 4) %% 7 <= 5][seq_len(n)] }
  x <- kurse(n, spez = TRUE, pos = pos)
  w <- (z + 4) %% 7; wied <- w == 0 | w == 6
  for (i in which(wied)) if (i > 1) x[i] <- x[i - 1]
  d <- data.frame(date = as.Date(z, origin = "1970-01-01"), x = x)
  d$y <- yreihe(x)
  fl <- if (coin(0.4)) matrix(if (coin(0.8)) wied else runif(n) < 0.2, n, 1, dimnames = list(NULL, "x")) else NULL
  list(d = d, fl = fl)
}
signal_ruf <- c(sma = "signal_sma", ema = "signal_ema", crossover = "signal_crossover", momentum = "signal_momentum",
                drawdown = "signal_drawdown", threshold = "signal_threshold", cross = "signal_cross",
                volatility = "signal_volatility")
# zufälliger Signalvektor (logisch mit NA oder Zahlen 0/1 mit NA/NaN)
sigvek <- function(n, zahl) {
  v <- runif(n) < 0.5
  if (n && coin(0.5)) v[runif(n) < 0.25] <- NA
  if (zahl) { v <- as.numeric(v); if (n && coin(0.3)) v[sample.int(n, 1)] <- NaN }
  v
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("v", "v", "v", "v", "t", "t", "c", "c", "s", "o"))
  if (typ == "v") {
    fn <- pick(names(signal_ruf)); n <- pick(c(0, 1, 2, 5, 50, 400))
    x <- kurse(n, pos = fn == "volatility")
    tr <- handel(n); m <- if (is.null(tr)) n else sum(tr)
    a <- baustein(fn, n, m, x)
    inp <- list(x = x)
    ar <- a$r; ap <- a$py; aj <- a$jl
    if (fn == "cross") { inp$y <- yreihe(x); ar <- paste0("y = y, ", ar); ap <- paste0("y=vek(y), ", ap); aj <- paste0("y = vek(y), ", aj) }
    if (!is.null(tr)) { inp$tr <- tr; ar <- paste0(ar, ", trading = tr"); ap <- paste0(ap, ", trading=vek(tr)"); aj <- paste0(aj, ", trading = vek(tr)") }
    fuzz_case(sprintf("v%05d", kk),
      r = sprintf("%s(x, %s)", signal_ruf[[fn]], ar),
      py = paste0(PY, sprintf("result = SG.%s(vek(x), %s)", signal_ruf[[fn]], ap)),
      jl = paste0(JL, sprintf("result = SG.%s(vek(x); %s)", signal_ruf[[fn]], aj)),
      inputs = inp)
  } else if (typ == "t") {
    fn <- pick(names(signal_ruf)); n <- pick(c(1, 3, 30, 300))
    t <- tabelle(n, fn == "volatility")
    a <- baustein(fn, n, n, t$d$x)
    if (fn == "volatility" && coin(0.5)) { a$r <- sub(", ppy = 252", "", a$r); a$py <- sub(", ppy=252", "", a$py); a$jl <- sub(", ppy = 252", "", a$jl) }
    ar <- a$r; ap <- a$py; aj <- a$jl
    if (fn == "cross") { ar <- paste0("y = 'y', ", ar); ap <- paste0("y='y', ", ap); aj <- paste0("y = \"y\", ", aj) }
    inp <- if (is.null(t$fl)) list(d = t$d) else list(d = t$d, fl = as.data.frame(t$fl))
    fuzz_case(sprintf("t%05d", kk),
      r = sprintf("%s%s(data = d, column = 'x', %s)", if (is.null(t$fl)) "" else "attr(d, 'filled') <- as.matrix(fl); ",
                  signal_ruf[[fn]], ar),
      py = paste0(PY, if (is.null(t$fl)) "" else "d.attrs['filled'] = fl\n", sprintf("result = SG.%s(data=d, column='x', %s)", signal_ruf[[fn]], ap)),
      jl = paste0(JL, if (is.null(t$fl)) "" else "SL.attrs(d)[\"filled\"] = fl\n",
                  sprintf("result = SG.%s(; data = d, column = \"x\", %s)", signal_ruf[[fn]], aj)),
      inputs = inp)
  } else if (typ == "c") {
    k <- pick(1:4); n <- pick(c(0, 1, 3, 10, 60)); op <- pick(c("and", "or"))
    inp <- list(); rs <- character(0); ps <- character(0); js <- character(0); vor <- ""
    for (j in seq_len(k)) {
      b <- sigvek(n, coin(0.2)); s <- sigvek(n, coin(0.2))
      inp[[paste0("b", j)]] <- b; inp[[paste0("s", j)]] <- s
      if (n && is.logical(b) && coin(0.2)) vor <- paste0(vor, sprintf("names(b%d) <- paste0('z', seq_along(b%d)); ", j, j))
      if (n && is.logical(s) && coin(0.1)) vor <- paste0(vor, sprintf("names(s%d) <- rep('', length(s%d)); ", j, j))
      rs <- c(rs, sprintf("list(buy = b%d, sell = s%d)", j, j))
      ps <- c(ps, sprintf("{'buy': vek(b%d), 'sell': vek(s%d)}", j, j))
      js <- c(js, sprintf("SL.RList(\"buy\" => vek(b%d), \"sell\" => vek(s%d))", j, j))
    }
    fuzz_case(sprintf("c%05d", kk),
      r = sprintf("%ssignal_combine(%s, op = '%s')", vor, paste(rs, collapse = ", "), op),
      py = paste0(PY, sprintf("result = SG.signal_combine(%s, op='%s')", paste(ps, collapse = ", "), op)),
      jl = paste0(JL, sprintf("result = SG.signal_combine(%s; op = \"%s\")", paste(js, collapse = ", "), op)),
      inputs = inp)
  } else if (typ == "s") {
    n <- pick(c(0, 1, 2, 5, 40, 300)); ini <- coin(0.5)
    b <- sigvek(n, coin(0.25)); s <- sigvek(n, coin(0.25))
    fuzz_case(sprintf("s%05d", kk),
      r = sprintf("signal_state(list(buy = b, sell = s), initial = %s)", lg(ini)),
      py = paste0(PY, sprintf("result = T.signal_state({'buy': vek(b), 'sell': vek(s)}, initial=%s)", lg(ini, TRUE))),
      jl = paste0(JL, sprintf("result = T.signal_state(SL.RList(\"buy\" => vek(b), \"sell\" => vek(s)); initial = %s)", tolower(lg(ini)))),
      inputs = list(b = b, s = s))
  } else {
    n <- pick(c(1, 2, 5, 40)); lag <- pick(c(0, 1, 2, n - 1, n, n + 2))
    b <- sigvek(n, FALSE); s <- sigvek(n, FALSE)
    fuzz_case(sprintf("o%05d", kk),
      r = sprintf("SimLev:::.sig_out(b, s, %d)", lag),
      py = paste0(PY, sprintf("result = SG._sig_out(vek(b), vek(s), %d)", lag)),
      jl = paste0(JL, sprintf("result = SG._sig_out(vek(b), vek(s), %d)", lag)),
      inputs = list(b = b, s = s))
  }
}
ref_done(); ref_schreiben()

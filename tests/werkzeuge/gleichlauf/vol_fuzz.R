# tests/werkzeuge/gleichlauf/vol_fuzz.R – Fuzz der Volatilität von signal_volatility und der Rotation (seit 1.7.0 im
# geteilten Kern core/slk_ind_signal.h: Log-Renditen auf Handelstagen, rollierende Varianz bzw. gleitendes Mittel der
# quadrierten Renditen; bis 1.6.6 je Sprache eine Fassung).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/vol_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul vol_fuzz:
#   s  signal_volatility auf Vektoren (Länge 0 bis 400; NA, NaN, Inf, konstante Abschnitte, sehr kleine Änderungen;
#      n bis über die Länge; ppy fest oder Standard mit Hinweis; trading ohne, zufällig, alle oder ohne TRUE; lag; Band;
#      Schwelle genau auf einem Wert der Volatilität; Fehler bei Kurs <= 0, -Inf, n = 1, ppy <= 0, ppy ohne trading),
#   t  dieselbe auf Tabellen (data, column; Kalendertage mit Wochenenden oder Werktage, Attribut filled, ppy aus den
#      Handelstagen oder fest),
#   r  .rot_vol direkt (Kurse mit NA, NaN, 0, negativ, -Inf, Inf, führenden NA; filled; Fenster bis über die Länge;
#      Warnung "NaNs produced" bei negativem Kurs),
#   q  tactical_rotation(weighting = "inverse_vol") mit 1 bis 3 Anlagen, davon bis zu zwei mit negativem Kurs (eine
#      Warnung je Anlage), vol_window, canary, top, every; Abbruch ohne gültigen Termin, Hinweis auf ausgelassene Termine.
# Warnungen, Hinweise und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261131)
ref_bereich("vol_fuzz", alle = TRUE); ref_init("vol_fuzz")

PY <- paste0("from simlev import _ind_signals as SG, _gnu_dependence as DEP\nfrom namensraum import namensraum\nT = namensraum('_ind_tactical', '_tak_tactical')\n",
             "vek = lambda x: x if isinstance(x, pd.DataFrame) else np.atleast_1d(x)\n")
JL <- "SG = SL.Signals; T = SL.Tactical; IN = SL.Indicators; vek(x) = x isa AbstractVector ? x : [x]\n"
num <- function(x) format(x, digits = 17)
qr <- function(x) sprintf("c(%s)", paste0("'", x, "'", collapse = ", "))
qp <- function(x) sprintf("[%s]", paste0("'", x, "'", collapse = ", "))
qj <- function(x) sprintf("[%s]", paste0("\"", x, "\"", collapse = ", "))

# Kurse > 0 der Länge n (NA, NaN, Inf, konstante Abschnitte, sehr kleine Änderungen); fehler: ein Wert 0, -0, < 0 oder -Inf
kurse <- function(n, fehler = FALSE) {
  if (!n) return(numeric(0))
  x <- round(runif(1, 5, 300) * cumprod(1 + rnorm(n, 2e-4, pick(c(1e-6, 0.005, 0.02, 0.06)))), pick(c(2, 4, 8)))
  if (coin(0.2) && n > 2) { a <- sample.int(n, 1); b <- min(n, a + sample.int(30, 1)); x[a:b] <- x[a] }
  if (coin(0.05)) x[] <- x[1]
  if (n > 3 && coin(0.5)) {
    if (coin(0.4)) x[sample.int(n, max(1, n %/% 10))] <- NA
    if (coin(0.2)) x[seq_len(sample.int(n - 1, 1))] <- NA
    if (coin(0.15)) x[sample.int(n, 1)] <- NaN
    if (coin(0.1)) x[sample.int(n, 1)] <- Inf
  }
  if (fehler) x[sample.int(n, 1)] <- pick(c(0, -0, -1.5, -Inf))
  x
}
# Kurse für .rot_vol und die Rotation: auch 0, negativ, -Inf (neg: sicher ein negativer Wert)
kurse_r <- function(n, neg = FALSE) {
  x <- kurse(n)
  if (n > 3) {
    if (coin(0.1)) x[sample.int(n, 1)] <- 0
    if (coin(0.1)) x[sample.int(n, 1)] <- -Inf
    if (coin(0.05)) x[] <- NA
  }
  if (neg && n) x[sample.int(n, pick(c(1, 1, 3)), replace = TRUE)] <- -pick(c(1, 50, 1e-3))
  x
}
# Volatilität wie signal_volatility (nur zur Wahl einer Schwelle genau auf einem Wert; reine R-Rechnung ohne SimLev)
vwerte <- function(xm, n, ppy) {
  m <- length(xm); if (m <= n) return(numeric(0))
  r <- c(NA, diff(log(xm))); r[is.na(r)] <- 0
  pv <- function(w) { mu <- sum(w) / length(w); d <- w - mu; (sum(d * d) - sum(d)^2 / length(w)) / length(w) }
  v <- vapply((n + 1):m, function(k) 100 * sqrt(max(pv(r[(k - n + 1):k]), 0) * n / max(n - 1, 1) * ppy), 0)
  v[is.finite(v)]
}
handel <- function(n) {
  if (!n || coin(0.5)) return(NULL)
  switch(pick(1:4), runif(n) < 0.7, rep(TRUE, n), rep(FALSE, n), runif(n) < 0.3)
}
# Tage: Kalendertage (mit Sonntagen) oder Werktage
tage <- function(n) {
  z0 <- as.numeric(as.Date("1995-01-02")) + sample(0:9000, 1)
  if (coin(0.6)) return(z0 + seq_len(n) - 1)
  z <- z0 + seq_len(2 * n + 10) - 1
  z[(z + 4) %% 7 >= 1 & (z + 4) %% 7 <= 5][seq_len(n)]
}
# Tabelle mit den Spalten nm; am Wochenende der Vorwert; Attribut filled für einen Teil der Spalten oder NULL
tabelle <- function(n, nm, gen) {
  z <- tage(n)
  d <- data.frame(date = as.Date(z, origin = "1970-01-01"))
  w <- (z + 4) %% 7; wied <- w == 0 | w == 6
  for (a in nm) { x <- gen(a); for (i in which(wied)) if (i > 1) x[i] <- x[i - 1]; d[[a]] <- x }
  fl <- NULL
  if (coin(0.5)) {
    wahl <- nm[runif(length(nm)) < 0.7]; if (!length(wahl)) wahl <- nm[1]
    fl <- vapply(wahl, function(a) if (coin(0.8)) wied else runif(n) < 0.2, logical(n))
    fl <- matrix(fl, n, length(wahl), dimnames = list(NULL, wahl))
  }
  list(d = d, fl = fl)
}
attr_r <- function(t) if (is.null(t$fl)) "" else "attr(d, 'filled') <- as.matrix(fl); "
attr_py <- function(t) if (is.null(t$fl)) "" else "d.attrs['filled'] = fl\n"
attr_jl <- function(t) if (is.null(t$fl)) "" else "SL.attrs(d)[\"filled\"] = fl\n"
eing <- function(t) if (is.null(t$fl)) list(d = t$d) else list(d = t$d, fl = as.data.frame(t$fl))
# Argumente von signal_volatility als Texte (r, py, jl); ppy NA = nicht angegeben
argv <- function(k, th, band, ppy, lag) {
  pr <- if (is.na(ppy)) "" else sprintf(", ppy = %s", num(ppy))
  pp <- if (is.na(ppy)) "" else sprintf(", ppy=%s", num(ppy))
  list(r = sprintf("n = %d, threshold = %s, band = %s%s, lag = %d", k, num(th), num(band), pr, lag),
       py = sprintf("n=%d, threshold=%s, band=%s%s, lag=%d", k, num(th), num(band), pp, lag),
       jl = sprintf("n = %d, threshold = %s, band = %s%s, lag = %d", k, num(th), num(band), pr, lag))
}
schwelle <- function(v) if (length(v) && coin(0.4)) v[sample.int(length(v), 1)] else pick(c(0, 1, 5, 15, 25, 60, 1000))

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("s", "s", "s", "t", "t", "r", "r", "q", "q"))
  if (typ == "s") {
    n <- pick(c(0, 1, 2, 3, 30, 30, 400)); fehler <- n > 0 && coin(0.06)
    x <- kurse(n, fehler)
    tr <- handel(n); m <- if (is.null(tr)) n else sum(tr)
    k <- max(2, pick(c(2, 3, 5, 20, m - 1, m, m + 1, m + 5)))
    if (coin(0.03)) k <- 1
    ppy <- if (is.null(tr) && coin(0.4)) NA else pick(c(1, 12, 52, 252, 252, 365.25, 260.7))
    if (!is.null(tr) && coin(0.03)) ppy <- NA
    if (!is.na(ppy) && coin(0.03)) ppy <- pick(c(0, -1))
    band <- pick(c(0, 0, 0.5, 2)); lag <- max(0, pick(c(0, 0, 1, 2, m - 1, m, m + 3)))
    xm <- if (is.null(tr)) x else x[tr]
    th <- schwelle(if (fehler || k < 2) numeric(0) else vwerte(xm, k, if (is.na(ppy)) 365.25 else abs(ppy)))
    if (th > 0 && coin(0.2)) band <- min(band, th)
    a <- argv(k, th, if (band > th) 0 else band, ppy, lag)
    inp <- list(x = x); ar <- a$r; ap <- a$py; aj <- a$jl
    if (!is.null(tr)) { inp$tr <- tr; ar <- paste0(ar, ", trading = tr"); ap <- paste0(ap, ", trading=vek(tr)"); aj <- paste0(aj, ", trading = vek(tr)") }
    fuzz_case(sprintf("s%05d", kk),
      r = sprintf("signal_volatility(x, %s)", ar),
      py = paste0(PY, sprintf("result = SG.signal_volatility(vek(x), %s)", ap)),
      jl = paste0(JL, sprintf("result = SG.signal_volatility(vek(x); %s)", aj)),
      inputs = inp, conds = TRUE)
  } else if (typ == "t") {
    n <- pick(c(1, 3, 30, 300, 300)); fehler <- coin(0.05)
    t <- tabelle(n, "x", function(a) kurse(n, fehler))
    if (!is.null(t$fl)) colnames(t$fl) <- "x"
    k <- max(2, pick(c(2, 3, 5, 20, 63, n, n + 2)))
    ppy <- if (coin(0.5)) NA else pick(c(252, 365.25, 52))
    xm <- t$d$x
    th <- schwelle(if (fehler) numeric(0) else vwerte(xm[!is.na(xm)], k, if (is.na(ppy)) 252 else ppy))
    band <- pick(c(0, 0, 1)); lag <- pick(c(0, 1, 3))
    a <- argv(k, th, band, ppy, lag)
    fuzz_case(sprintf("t%05d", kk),
      r = sprintf("%ssignal_volatility(data = d, column = 'x', %s)", attr_r(t), a$r),
      py = paste0(PY, attr_py(t), sprintf("result = SG.signal_volatility(data=d, column='x', %s)", a$py)),
      jl = paste0(JL, attr_jl(t), sprintf("result = SG.signal_volatility(; data = d, column = \"x\", %s)", a$jl)),
      inputs = eing(t), conds = TRUE)
  } else if (typ == "r") {
    n <- pick(c(1, 2, 5, 40, 300, 1500)); nm <- c("a", "b")[seq_len(pick(1:2))]
    t <- tabelle(n, nm, function(a) kurse_r(n, a == "a" && coin(0.25)))
    w <- pick(c(1, 2, 5, 21, 63, n + 1))
    fuzz_case(sprintf("r%05d", kk),
      r = sprintf("%sSimLev:::.rot_vol(d, 'a', as.numeric(d$date), %d)", attr_r(t), w),
      py = paste0(PY, attr_py(t), sprintf("result = T._rot_vol(d, 'a', DEP._days(d['date']), %d)", w)),
      jl = paste0(JL, attr_jl(t), sprintf("result = T._rot_vol(d, \"a\", IN._tage(d.date), %d)", w)),
      inputs = eing(t), conds = TRUE)
  } else {
    n <- pick(c(120, 300, 700)); na <- pick(1:3); nm <- c("A", "B", "C")[seq_len(na)]
    negs <- nm[runif(na) < 0.3]
    t <- tabelle(n, c(nm, "CASH"), function(a) if (a == "CASH") 100 * cumprod(rep(1.0001, n)) else kurse_r(n, a %in% negs))
    w <- pick(c(5, 20, 63, n))
    top <- pick(seq_len(na)); ev <- pick(c("month", "week"))
    lb <- pick(list(1, c(1, 3)))
    can <- if (na > 1 && coin(0.3)) nm[na] else NULL
    abs_ <- coin(0.7)
    zr <- sprintf("top = %d, safe = 'CASH', absolute = %s, weighting = 'inverse_vol', vol_window = %d, lookbacks = %s, every = '%s'%s",
                  top, if (abs_) "TRUE" else "FALSE", w, sprintf("c(%s)", paste(lb, collapse = ", ")), ev,
                  if (is.null(can)) "" else sprintf(", canary = '%s'", can))
    zp <- sprintf("top=%d, safe='CASH', absolute=%s, weighting='inverse_vol', vol_window=%d, lookbacks=%s, every='%s'%s",
                  top, if (abs_) "True" else "False", w, sprintf("[%s]", paste(lb, collapse = ", ")), ev,
                  if (is.null(can)) "" else sprintf(", canary='%s'", can))
    zj <- sprintf("top = %d, safe = \"CASH\", absolute = %s, weighting = \"inverse_vol\", vol_window = %d, lookbacks = %s, every = \"%s\"%s",
                  top, if (abs_) "true" else "false", w, sprintf("[%s]", paste(lb, collapse = ", ")), ev,
                  if (is.null(can)) "" else sprintf(", canary = \"%s\"", can))
    fuzz_case(sprintf("q%05d", kk),
      r = sprintf("%stactical_rotation(d, %s, %s)", attr_r(t), qr(nm), zr),
      py = paste0(PY, attr_py(t), sprintf("result = T.tactical_rotation(d, %s, %s)", qp(nm), zp)),
      jl = paste0(JL, attr_jl(t), sprintf("result = T.tactical_rotation(d, %s; %s)", qj(nm), zj)),
      inputs = eing(t), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

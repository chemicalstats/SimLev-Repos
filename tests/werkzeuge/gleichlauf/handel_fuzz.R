# tests/werkzeuge/gleichlauf/handel_fuzz.R – Fuzz der Handelstag-Regeln (seit 1.7.0 an einer Stelle im Kern:
# trading_mask mit Zusatzregel und Mehrspaltenmaske in core/slk_ind_core.h, Ausführungszeilen sl_kal_termin in
# core/slc_gka_kal.cpp; bis 1.6.6 standen die Zusatzregeln neben der Maske in den Sprachen).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/handel_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul handel_fuzz auf
# Tabellen mit Kalendertagen (Wochenenden mit wiederholtem Kurs, Feiertage) oder Werktagen, 1 bis 3 Anlagen, NA/NaN,
# führenden NA, Kursen 0, negativ und Inf, Attribut filled für einen Teil der Anlagen (auch mit NA, fremder Spalte oder
# falscher Länge):
#   k  .ind_mask je Modus (auto, filled, all, vektor) mit und ohne filled und Tagesnummern,
#   d  .dep_trading (gemeinsame Handelstage mit Kurs),
#   m  momentum_score(unit = "days") (Handelstage je Anlage mit Kurs),
#   v  .rot_vol (Handelstage mit endlichem Log-Kurs; Warnung bei negativem Kurs),
#   s  tactical_simulation mit lag 1 bis 5 und Attribut filled (Ausführungszeilen),
#   a  signal_analysis (Handelstage der Zielreihe mit Kurs).
# Ohne zwei Stellen, an denen die Sprachen schon in 1.6.6 abwichen: tactical_simulation mit NA in filled (R bricht in der
# Vorbereitung der Simulation ab, Python und Julia nicht) und signal_analysis mit Kurs 0 oder negativ (Python warnt vor
# dem Abbruch zusätzlich "divide by zero").
# Warnungen und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261126)
ref_bereich("handel_fuzz", alle = TRUE); ref_init("handel_fuzz")

PY <- paste0("from simlev import _pz_ind as IN, _ind_analysis_tests as AT\nfrom namensraum import namensraum\nT = namensraum('_ind_tactical', '_tak_tactical')\nfrom namensraum import namensraum\nDEP = namensraum('_por_dependence', '_gnu_dependence')\n",
             "vek = lambda x: x if isinstance(x, pd.DataFrame) else np.atleast_1d(x)\n")
JL <- "T = SL.Tactical; DEP = SL.Dependence; IN = SL.Indicators; AT = SL.AnalysisTests; vek(x) = x isa AbstractVector ? x : [x]\n"
qr <- function(x) sprintf("c(%s)", paste0("'", x, "'", collapse = ", "))
qp <- function(x) sprintf("[%s]", paste0("'", x, "'", collapse = ", "))
qj <- function(x) sprintf("[%s]", paste0("\"", x, "\"", collapse = ", "))
vr <- function(x) sprintf("c(%s)", paste(x, collapse = ", "))
vp <- function(x) sprintf("[%s]", paste(x, collapse = ", "))

# Tage: Kalendertage (mit Sonntagen) oder Werktage, Jahre 1990 bis 2030
tage <- function(n) {
  z0 <- as.numeric(as.Date("1990-01-01")) + sample(0:14000, 1)
  if (coin(0.5)) return(z0 + seq_len(n) - 1)
  z <- z0 + seq_len(2 * n + 10) - 1
  z <- z[(z + 4) %% 7 >= 1 & (z + 4) %% 7 <= 5]
  z[seq_len(n)]
}
# Kurs einer Anlage zu den Tagen z; an Wochenenden und zufälligen Werktagen der Vorwert (aufgefüllte Tage)
kurs <- function(z, sauber = FALSE) {
  n <- length(z)
  p <- round(runif(1, 5, 300) * cumprod(1 + rnorm(n, 2e-4, 0.012)), pick(c(2, 4)))
  w <- (z + 4) %% 7
  wied <- (w == 0 | w == 6) & coin(0.8)
  if (coin(0.4)) wied <- wied | runif(n) < pick(c(0.02, 0.1))
  for (i in which(wied)) if (i > 1) p[i] <- p[i - 1]
  if (!sauber && n > 3) {
    if (coin(0.3)) p[sample.int(n, max(1, n %/% 10))] <- NA
    if (coin(0.15)) p[sample.int(n, 1)] <- NaN
    if (coin(0.15)) p[seq_len(sample.int(n - 1, 1))] <- NA
    if (coin(0.1)) p[sample.int(n, 1)] <- 0
    if (coin(0.1)) p[sample.int(n, 1)] <- -p[sample.int(n, 1)]
    if (coin(0.05)) p[sample.int(n, 1)] <- Inf
    if (coin(0.03)) p[] <- NA
  }
  list(p = p, wied = wied)
}
# Attribut filled (logische Matrix mit Spaltennamen) für einen Teil der Anlagen oder NULL
fuell <- function(n, nm, wied) {
  if (coin(0.35)) return(NULL)
  wahl <- nm[runif(length(nm)) < 0.7]
  if (!length(wahl)) wahl <- nm[1]
  f <- vapply(wahl, function(a) if (coin(0.8)) wied[[a]] else runif(n) < 0.2, logical(n))
  f <- matrix(f, n, length(wahl), dimnames = list(NULL, wahl))
  if (coin(0.1)) f <- cbind(f, fremd = runif(n) < 0.5)
  if (coin(0.08) && n > 2) f[sample.int(n, 1), 1] <- NA
  if (coin(0.05) && n > 2) f <- f[-1, , drop = FALSE]
  f
}
tabelle <- function(n, nm, sauber = FALSE) {
  z <- tage(n)
  d <- data.frame(date = as.Date(z, origin = "1970-01-01"))
  wied <- list()
  for (a in nm) { k <- kurs(z, sauber); d[[a]] <- k$p; wied[[a]] <- k$wied }
  list(d = d, fl = fuell(n, nm, wied))
}
# Zuweisung des Attributs in den drei Sprachen (fl als Tabelle: R Matrix, Python DataFrame, Julia RFrame wie series_align)
attr_r <- function(t) if (is.null(t$fl)) "" else "attr(d, 'filled') <- as.matrix(fl); "
attr_py <- function(t) if (is.null(t$fl)) "" else "d.attrs['filled'] = fl\n"
attr_jl <- function(t) if (is.null(t$fl)) "" else "SL.attrs(d)[\"filled\"] = fl\n"
eing <- function(t) if (is.null(t$fl)) list(d = t$d) else list(d = t$d, fl = as.data.frame(t$fl))

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("k", "k", "d", "d", "m", "m", "v", "s", "a"))
  if (typ == "k") {
    n <- pick(c(0, 1, 2, 3, 10, 60, 400))
    z <- if (n) tage(n) else numeric(0)
    x <- if (n) kurs(z) else list(p = numeric(0), wied = logical(0))
    mode <- pick(c("auto", "auto", "filled", "all", "vektor"))
    mitf <- mode == "filled" || (mode != "vektor" && coin(0.5))
    mitd <- mode != "vektor" && coin(0.8)
    f <- if (mitf) { v <- if (coin(0.7)) x$wied else runif(n) < 0.3; v } else NULL
    ar <- sprintf("x%s%s, mode = '%s'", if (mitf) ", filled = f" else "", if (mitd) ", day = dd" else "", mode)
    ap <- sprintf("vek(x)%s%s, mode='%s'", if (mitf) ", filled=vek(f)" else "", if (mitd) ", day=vek(dd)" else "", mode)
    aj <- sprintf("vek(x); %s%smode = \"%s\"", if (mitf) "filled = vek(f), " else "", if (mitd) "day = vek(dd), " else "", mode)
    fuzz_case(sprintf("k%05d", kk),
      r = sprintf("SimLev:::.ind_mask(%s)", ar),
      py = paste0(PY, sprintf("result = IN._ind_mask(%s)", ap)),
      jl = paste0(JL, sprintf("result = IN._ind_mask(%s)", aj)),
      inputs = c(list(x = x$p), if (mitf) list(f = f), if (mitd) list(dd = z)))
  } else if (typ == "d") {
    n <- pick(c(1, 2, 5, 40, 300, 1500)); nm <- c("a", "b", "c")[seq_len(pick(1:3))]
    t <- tabelle(n, nm)
    fuzz_case(sprintf("d%05d", kk),
      r = sprintf("%sSimLev:::.dep_trading(d, %s, as.numeric(d$date))", attr_r(t), qr(nm)),
      py = paste0(PY, attr_py(t), sprintf("result = DEP._dep_trading(d, %s, DEP._days(d['date']))", qp(nm))),
      jl = paste0(JL, attr_jl(t), sprintf("result = DEP._dep_trading(d, %s, IN._tage(d.date))", qj(nm))),
      inputs = eing(t))
  } else if (typ == "m") {
    n <- pick(c(1, 2, 30, 300, 1200)); nm <- c("a", "b", "c")[seq_len(pick(1:3))]
    t <- tabelle(n, nm)
    lb <- pick(list(c(5, 20), 1, c(1, 3, 10), 60, c(250, 21)))
    ty <- "average"
    fuzz_case(sprintf("m%05d", kk),
      r = sprintf("%smomentum_score(d, %s, lookbacks = %s, type = '%s', unit = 'days')", attr_r(t), qr(nm), vr(lb), ty),
      py = paste0(attr_py(t), sprintf("result = simlev.momentum_score(d, %s, lookbacks=%s, type='%s', unit='days')", qp(nm), vp(lb), ty)),
      jl = paste0(attr_jl(t), sprintf("result = SL.momentum_score(d, %s; lookbacks = %s, type = \"%s\", unit = \"days\")", qj(nm), vp(lb), ty)),
      inputs = eing(t))
  } else if (typ == "v") {
    n <- pick(c(1, 2, 5, 40, 300, 1500)); nm <- c("a", "b")[seq_len(pick(1:2))]
    t <- tabelle(n, nm)
    w <- pick(c(1, 2, 5, 21, 63))
    fuzz_case(sprintf("v%05d", kk),
      r = sprintf("%sSimLev:::.rot_vol(d, 'a', as.numeric(d$date), %d)", attr_r(t), w),
      py = paste0(PY, attr_py(t), sprintf("result = T._rot_vol(d, 'a', DEP._days(d['date']), %d)", w)),
      jl = paste0(JL, attr_jl(t), sprintf("result = T._rot_vol(d, \"a\", IN._tage(d.date), %d)", w)),
      inputs = eing(t))
  } else if (typ == "s") {
    n <- pick(c(20, 60, 250)); nm <- c("a", "b", "c")[seq_len(pick(2:3))]
    t <- tabelle(n, nm, sauber = TRUE)
    if (!is.null(t$fl)) t$fl[is.na(t$fl)] <- TRUE
    lag <- pick(c(1, 1, 2, 3, 5, n - 2, n + 3))
    rb <- pick(c("switch", "month"))
    fr <- sprintf("c(%s = 0.8, %s = 0.2)", nm[1], nm[2]); to <- sprintf("c(%s = 0.2, %s = 0.8)", nm[1], nm[2])
    frp <- sprintf("{'%s': 0.8, '%s': 0.2}", nm[1], nm[2]); top <- sprintf("{'%s': 0.2, '%s': 0.8}", nm[1], nm[2])
    frj <- sprintf("SL.named(\"%s\" => 0.8, \"%s\" => 0.2)", nm[1], nm[2]); toj <- sprintf("SL.named(\"%s\" => 0.2, \"%s\" => 0.8)", nm[1], nm[2])
    ev <- pick(c("month", "quarter"))
    fuzz_case(sprintf("s%05d", kk),
      r = sprintf("%sw <- tactical_glidepath(d, %s, %s, every = '%s'); res <- tactical_simulation(d, w, rebalance = '%s', lag = %d, asset_args = list(spread = 0)); list(tactical = res$tactical, worth = res$worth, dates = res$dates)",
                  attr_r(t), fr, to, ev, rb, lag),
      py = paste0(PY, attr_py(t), sprintf("w = T.tactical_glidepath(d, %s, %s, every='%s')\nres = T.tactical_simulation(d, w, rebalance='%s', lag=%d, asset_args={'spread': 0})\nresult = {'tactical': res.tactical, 'worth': res.worth, 'dates': res.dates}",
                  frp, top, ev, rb, lag)),
      jl = paste0(JL, attr_jl(t), sprintf("w = T.tactical_glidepath(d, %s, %s; every = \"%s\")\nres = T.tactical_simulation(d, w; rebalance = \"%s\", lag = %d, asset_args = (spread = 0,))\nresult = SL.RList(\"tactical\" => res.tactical, \"worth\" => res.worth, \"dates\" => res.dates)",
                  frj, toj, ev, rb, lag)),
      inputs = eing(t))
  } else {
    n <- pick(c(300, 800)); t <- tabelle(n, "a")
    t$d$a[!is.na(t$d$a) & t$d$a <= 0] <- 1
    t$d$sig <- round(rnorm(n), 3)
    if (coin(0.2)) t$d$sig[sample.int(n, 3)] <- NA
    h <- pick(c(1, 5, 10)); b <- pick(c(2, 3, 4))
    fuzz_case(sprintf("a%05d", kk),
      r = sprintf("%ssa <- signal_analysis(d, 'sig', 'a', horizon = %d, bins = %d); list(bins = sa$bins, overall = sa$overall, data = sa$data)", attr_r(t), h, b),
      py = paste0(PY, attr_py(t), sprintf("sa = AT.signal_analysis(d, 'sig', 'a', horizon=%d, bins=%d)\nresult = {'bins': sa['bins'], 'overall': sa['overall'], 'data': sa['data']}", h, b)),
      jl = paste0(JL, attr_jl(t), sprintf("sa = AT.signal_analysis(d, \"sig\", \"a\"; horizon = %d, bins = %d)\nresult = SL.RList(\"bins\" => sa[\"bins\"], \"overall\" => sa[\"overall\"], \"data\" => sa[\"data\"])", h, b)),
      inputs = eing(t))
  }
}
ref_done(); ref_schreiben()

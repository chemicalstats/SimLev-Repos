# tests/werkzeuge/gleichlauf/kal_fuzz.R – Fuzz der Kalender-, Füll- und Haltebausteine (seit 1.7.0 im Kern,
# core/slc_gka_kal.cpp; bis 1.6.6 je Sprache: .period_last/.date_key, .period_ends, .anniv_ends, .add_months, .fill_na,
# .hold_rows, .step_series und der Rückfallzweig von momentum_score).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/kal_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul kal_fuzz:
#   p  .period_last je Einheit und .period_ends (1 bis 3.000 Zeilen, Tage -700000 bis 2500000, Jahreswechsel mit
#      ISO-Woche 52/53/1, doppelte Tage, Länge 1),
#   a  .add_months (Tage -600000 bis 2400000, Monatsenden 28. bis 31., 29.02., k von -1200 bis 1200, NA in k und
#      in späteren Tagen, Recycling mit Länge 1; Ergebnisse in den Jahren 1 bis 9999) und .anniv_ends (Start am 29.02./31., alle drei Schrittweiten, Lücken),
#   f  .fill_na je Verfahren mit und ohne keep_leading (führende, innere und abschließende Lücken, NA neben NaN,
#      ein Wert, nur NA, ohne Lücke),
#   h  .hold_rows (Entscheidungszeilen vor, in und nach den Daten, NA in der Matrix) und .step_series (unsortiertes und
#      doppeltes from, Tage vor dem ersten und nach dem letzten from),
#   m  momentum_score mit Daten in den Jahren 100 bis 999 und 9001 bis 9990 (bis 1.6.6 Rückfallzweig der Sprachen).
# Ohne die zwei Stellen, die 1.7.0 vereinheitlicht (.period_last mit leerem Datum, .add_months mit NA an erster Stelle).
# Warnungen und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261125)
ref_bereich("kal_fuzz", alle = TRUE); ref_init("kal_fuzz")

# Eingaben der Länge 1 kommen als Einzelwert an; die Hilfen bekommen in den Sprachen immer Vektoren
PY <- paste0("from simlev import _pz_kon as DP, _idx_backcast as BC\nfrom namensraum import namensraum\nT = namensraum('_por_tactical', '_pz_por')\nfrom namensraum import namensraum\nW = namensraum('_pz_ent', '_ent_withdrawal')\nNA = simlev._r.fmt.NA_REAL\n",
             "vek = lambda x: x if isinstance(x, pd.DataFrame) else np.atleast_1d(x)\n")
JL <- "T = SL.Tactical; W = SL.Withdrawal; DP = SL.DataPrep; BC = SL.Backcast; vek(x) = x isa AbstractVector ? x : [x]\n"
qr <- function(x) sprintf("c(%s)", paste0("'", x, "'", collapse = ", "))
qp <- function(x) sprintf("[%s]", paste0("'", x, "'", collapse = ", "))
qj <- function(x) sprintf("[%s]", paste0("\"", x, "\"", collapse = ", "))
vr <- function(x) sprintf("c(%s)", paste(x, collapse = ", "))
vp <- function(x) sprintf("[%s]", paste(x, collapse = ", "))

# aufsteigende Tage: Start, Schritte (Kalender, Werktage, Lücken, doppelte Tage)
tage <- function(n, start) {
  step <- switch(pick(1:4), rep(1, n), sample(c(1, 1, 1, 1, 3), n, TRUE), sample(1:40, n, TRUE),
                 sample(c(0, 1, 1, 2, 7), n, TRUE))
  start + cumsum(step) - step[1]
}
zstart <- function() pick(list(
  sample(-700000:2400000, 1),                                          # weiter Bereich
  as.numeric(as.Date(sprintf("%d-12-%d", sample(1900:2100, 1), sample(20:31, 1)))),   # Jahreswechsel, ISO-Woche
  as.numeric(as.Date(sprintf("%d-02-%d", pick(c(2000, 2004, 2020, 2024, 1900, 2100)), pick(c(28, 29))), optional = TRUE)),
  sample(0:20000, 1)))
num <- function(x) if (is.na(x)) "NA" else format(x, digits = 17)

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("p", "p", "a", "a", "f", "f", "h", "m"))
  if (typ == "p") {
    n <- pick(c(1, 2, 3, 10, 60, 400, 3000))
    z0 <- zstart(); if (is.na(z0)) z0 <- 11016
    d <- as.Date(tage(n, z0), origin = "1970-01-01")
    fr <- pick(c("year", "quarter", "month"))
    fuzz_case(sprintf("p%05d", kk),
      r = sprintf("lapply(c('day', 'week', 'month', 'quarter', 'year'), function(u) SimLev:::.period_last(d, u))"),
      py = paste0(PY, "result = [T._period_last(vek(d), u) for u in ['day', 'week', 'month', 'quarter', 'year']]"),
      jl = paste0(JL, "result = [T._period_last(vek(d), u) for u in [\"day\", \"week\", \"month\", \"quarter\", \"year\"]]"),
      inputs = list(d = d))
    if (all(as.numeric(d) >= -719162 & as.numeric(d) <= 2932896))             # .period_ends über format(): Jahre 1 … 9999
      fuzz_case(sprintf("q%05d", kk),
        r = sprintf("SimLev:::.period_ends(d, '%s')", fr),
        py = paste0(PY, sprintf("result = W._period_ends(vek(d), '%s')", fr)),
        jl = paste0(JL, sprintf("result = W._period_ends(vek(d), \"%s\")", fr)),
        inputs = list(d = d))
  } else if (typ == "a") {
    if (coin(0.6)) {
      n <- pick(c(1, 2, 5, 40))
      z <- pick(list(sample(-600000:2400000, n, TRUE),
                     as.numeric(as.Date(sprintf("%d-%02d-%02d", sample(101:9899, n, TRUE), sample(1:12, n, TRUE),
                                                sample(28:31, n, TRUE)), optional = TRUE))))
      z[is.na(z)] <- as.numeric(as.Date("2000-02-29"))
      k <- if (coin(0.5)) sample(-1200:1200, n, TRUE) else sample(c(-1, 1, 12, -12, 0), pick(c(1, n)), TRUE)
      if (length(k) > 2 && coin(0.2)) k[sample(2:length(k), 1)] <- NA
      x <- as.Date(z, origin = "1970-01-01")
      xnum <- if (n > 2 && coin(0.15)) { j <- sample(2:n, 1); "x" } else ""
      if (nchar(xnum)) x[j] <- NA
      fuzz_case(sprintf("a%05d", kk),
        r = sprintf("SimLev:::.add_months(x, %s)", vr(vapply(k, num, ""))),
        py = paste0(PY, sprintf("result = DP._add_months(vek(x), %s)", vp(vapply(k, function(v) if (is.na(v)) "NA" else num(v), "")))),
        jl = paste0(JL, sprintf("result = DP._add_months(vek(x), %s)", vp(vapply(k, function(v) if (is.na(v)) "SL.NA" else num(v), "")))),
        inputs = list(x = x))
    } else {
      n <- pick(c(1, 2, 20, 300, 2000))
      z0 <- pick(list(as.numeric(as.Date(sprintf("%d-02-29", pick(c(1996, 2000, 2012, 2024))))),
                      as.numeric(as.Date(sprintf("%d-%02d-31", sample(1950:2050, 1), pick(c(1, 3, 5, 7, 8, 10, 12))))),
                      as.numeric(as.Date(sprintf("%d-%02d-30", sample(1950:2050, 1), pick(c(4, 6, 9, 11))))),
                      sample(-300000:1000000, 1)))
      d <- as.Date(tage(n, z0), origin = "1970-01-01")
      fr <- pick(c("year", "quarter", "month"))
      fuzz_case(sprintf("b%05d", kk),
        r = sprintf("SimLev:::.anniv_ends(d, '%s')", fr),
        py = paste0(PY, sprintf("result = W._anniv_ends(vek(d), '%s')", fr)),
        jl = paste0(JL, sprintf("result = W._anniv_ends(vek(d), \"%s\")", fr)),
        inputs = list(d = d))
    }
  } else if (typ == "f") {
    n <- pick(c(1, 2, 3, 8, 50, 500))
    v <- round(rnorm(n, 100, 20), pick(c(0, 3, 12)))
    pat <- pick(1:6)
    if (pat == 1) v[sample.int(n, max(1, n %/% 4))] <- NA
    if (pat == 2) { v[sample.int(n, max(1, n %/% 4))] <- NA; v[sample.int(n, max(1, n %/% 8))] <- NaN }
    if (pat == 3) v[seq_len(sample.int(n, 1))] <- NA
    if (pat == 4) { v[] <- NA; v[sample.int(n, 1)] <- 7.25 }
    if (pat == 5 && coin(0.5)) v[] <- NA
    if (pat == 6 && n > 2) v[c(1, n)] <- c(NaN, NA)
    if (n > 3 && coin(0.3)) v[(n - sample.int(n %/% 2, 1) + 1):n] <- NA
    m <- pick(c("locf", "locf", "linear", "stine", "none")); kl <- coin(0.5)
    fuzz_case(sprintf("f%05d", kk),
      r = sprintf("SimLev:::.fill_na(v, '%s', keep_leading = %s)", m, kl),
      py = paste0(PY, sprintf("result = BC._fill_na(vek(v), '%s', keep_leading=%s)", m, if (kl) "True" else "False")),
      jl = paste0(JL, sprintf("result = BC._fill_na(vek(v), \"%s\"; keep_leading = %s)", m, tolower(kl))),
      inputs = list(v = v))
  } else if (typ == "h") {
    if (coin(0.5)) {
      n <- pick(c(1, 5, 30, 400)); k <- pick(c(1, 2, 4))
      nr <- sample.int(min(n, 12) + 1, 1) - 1L
      rows <- sort(sample(seq_len(n + 3), min(nr, n + 3)))
      if (!length(rows)) rows <- 1L
      M <- matrix(round(runif(length(rows) * k), 3), length(rows), k, dimnames = list(NULL, paste0("w", seq_len(k))))
      if (coin(0.3)) M[sample.int(length(M), 1)] <- NA
      Md <- as.data.frame(M)
      fuzz_case(sprintf("h%05d", kk),
        r = sprintf("SimLev:::.hold_rows(%dL, %s, as.matrix(M))", n, vr(paste0(rows, "L"))),
        py = paste0(PY, sprintf("result = T._hold_rows(%d, %s, M)", n, vp(rows))),
        jl = paste0(JL, sprintf("result = T._hold_rows(%d, %s, M)", n, vp(rows))),
        inputs = list(M = Md))
    } else {
      nf <- pick(c(1, 2, 5, 30)); nd <- pick(c(1, 10, 200))
      z0 <- sample(-20000:30000, 1)
      from <- as.Date(z0 + sample(0:400, nf, TRUE), origin = "1970-01-01")
      if (nf > 2 && coin(0.4)) from[2] <- from[1]
      val <- round(rnorm(nf), 4); if (nf > 1 && coin(0.2)) val[2] <- NA
      dd <- as.Date(z0 - 50 + sort(sample(0:500, nd, TRUE)), origin = "1970-01-01")
      fuzz_case(sprintf("s%05d", kk),
        r = "SimLev:::.step_series(from, val, dd)",
        py = paste0(PY, "result = BC._step_series(vek(from_), vek(val), vek(dd))"),
        jl = paste0(JL, "result = BC._step_series(vek(from), vek(val), vek(dd))"),
        inputs = list(from = from, from_ = from, val = val, dd = dd))
    }
  } else {
    n <- pick(c(1, 2, 30, 300))
    z0 <- pick(list(as.numeric(as.Date(sprintf("%04d-%02d-%02d", sample(100:990, 1), sample(1:12, 1), pick(c(1, 28, 29, 30, 31))),
                                       optional = TRUE)),
                    as.numeric(as.Date(sprintf("%04d-%02d-%02d", sample(9001:9900, 1), sample(1:12, 1), pick(c(1, 28, 29, 30, 31))),
                                       optional = TRUE))))
    if (is.na(z0)) z0 <- as.numeric(as.Date("0400-02-29"))
    step <- switch(pick(1:3), rep(1, n), sample(c(1, 1, 1, 3), n, TRUE), sample(1:12, n, TRUE))
    d <- data.frame(date = as.Date(z0 + cumsum(step) - step[1], origin = "1970-01-01"))
    na <- pick(1:2); nm <- c("a", "b")[seq_len(na)]
    for (a in nm) {
      p <- round(runif(1, 1, 300) * cumprod(1 + rnorm(n, 2e-4, 0.015)), 4)
      if (n > 3 && coin(0.3)) p[sample.int(n, max(1, n %/% 8))] <- NA
      d[[a]] <- p
    }
    lb <- pick(list(c(1, 3, 6, 12), 1, c(12, 1, 3), c(24, 36)))
    ty <- pick(c("average", "average", "13612w"))
    fuzz_case(sprintf("m%05d", kk),
      r = sprintf("momentum_score(d, %s, lookbacks = %s, type = '%s')", qr(nm), vr(lb), ty),
      py = sprintf("result = simlev.momentum_score(d, %s, lookbacks=%s, type='%s')", qp(nm), vp(lb), ty),
      jl = sprintf("result = SL.momentum_score(d, %s; lookbacks = %s, type = \"%s\")", qj(nm), vp(lb), ty),
      inputs = list(d = d))
  }
}
ref_done(); ref_schreiben()

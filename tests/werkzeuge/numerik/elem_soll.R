# tests/werkzeuge/numerik/elem_soll.R – Sollwerte der Elementarfunktionen mit Rmpfr (MPFR, 200 Bit)
#
#   Rscript tests/werkzeuge/numerik/elem_soll.R FUNKTION EIN.bin AUS.bin
#
# FUNKTION: exp, log, log1p, expm1, sin, cos, tan, atan, asin, tanh, log10, log2 (EIN: Punkte als double, little
# endian, tests/werkzeuge/numerik/elem_punkte.py --bin) oder pow, hypot (EIN: Paare x, y). AUS: je Punkt zwei double,
# hi = Wert auf double gerundet (mpfr_get_d, nächste Zahl) und q = (Wert - hi)/ulp(hi) mit ulp(hi) = 2^(e - 52) für
# 2^e <= |hi| < 2^(e+1), 2^-1074 unter 2^-1022 (in MPFR gerechnet, daher ohne Unterlauf auch bei subnormalem hi; 0 bei
# nicht endlichem hi). Aufgerufen von elem_abnahme.py --schreiben und --gross; in Teilen zu 50 000 Punkten. MPFR rundet
# jede Funktion korrekt (auch die Bereichsreduktion großer Argumente von sin, cos, tan); 200 Bit reichen für hi und q.
suppressMessages(library(Rmpfr))
a <- commandArgs(TRUE); f <- a[1]
eins <- c("exp", "log", "log1p", "expm1", "sin", "cos", "tan", "atan", "asin", "tanh", "log10", "log2")
zwei <- c("pow", "hypot")
stopifnot(f %in% c(eins, zwei))
k <- if (f %in% zwei) 2 else 1
ulp_ <- function(h) {                      # 2^(e - 52) mit 2^e <= |h| < 2^(e+1); 2^-1074 unter 2^-1022
  a <- abs(h); u <- rep(2^-1074, length(h)); n <- a >= 2^-1022
  e <- floor(log2(a[n]))
  e <- ifelse(2^e > a[n], e - 1, ifelse(2^(e + 1) <= a[n], e + 1, e))
  u[n] <- 2^(e - 52)
  u
}
n <- file.size(a[2]) / 8 / k
ein <- file(a[2], "rb"); aus <- file(a[3], "wb")
gesamt <- 0
while (gesamt < n) {
  m <- min(50000, n - gesamt)
  x <- readBin(ein, "double", n = m * k, size = 8, endian = "little")
  if (k == 1) {
    y <- get(f)(mpfr(x, 200))
  } else {
    u <- mpfr(x[c(TRUE, FALSE)], 200); v <- mpfr(x[c(FALSE, TRUE)], 200)
    y <- if (f == "pow") u^v else hypot(u, v)
  }
  hi <- asNumeric(y)
  q <- rep(0, m)
  ok <- is.finite(hi)
  if (any(ok)) q[ok] <- asNumeric((y[ok] - mpfr(hi[ok], 200)) / mpfr(ulp_(hi[ok]), 200))
  writeBin(as.vector(rbind(hi, q)), aus, size = 8, endian = "little")
  gesamt <- gesamt + m
}
close(ein); close(aus)
cat(f, gesamt, "Punkte, Rmpfr", format(packageVersion("Rmpfr")), "MPFR", format(Rmpfr::mpfrVersion()), "\n")

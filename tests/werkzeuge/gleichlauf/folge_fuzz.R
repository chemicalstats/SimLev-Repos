# tests/werkzeuge/gleichlauf/folge_fuzz.R – Fuzz der R-Nachbildungen für Folgen, Einteilen und Datum in Python und
# Julia (seit 1.6.7 im Kern: core/slc_rbase_vec.cpp sl_r_seq_colon, sl_r_seq_out, sl_r_seq_by, sl_r_cut_n;
# core/slc_kal.cpp sl_kal_seq_month; Kalender über sl_r_civil_from_days/sl_r_days_from_civil; bis 1.6.6 je Sprache).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/folge_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul folge_fuzz. R rechnet
# mit Basis-R, Python und Julia mit ihren Nachbildungen:
#   c  seq(a, b) (`:`) ↔ withdrawal._seq_from_to: ganze und gebrochene a, Abstand knapp unter/über einer ganzen Zahl
#      (auch im Band von FLT_EPSILON), absteigend, a = b, |a| über 2^31,
#   l  seq(a, b, length.out = n) ↔ dependence._seq_len_out (n >= 1, endliche Differenz) und param_search._seq_len_out
#      (n 0 bis 50 und gebrochen; a = b, ±0, Differenz mit Überlauf),
#   b  seq(a, b, by = s) ↔ param_search._seq_by (Differenz 0, relative Spanne unter 100 eps, Überlauf, falsches
#      Vorzeichen),
#   k  cut(x, k, labels = FALSE) ↔ dependence._cut_n (NA, ±0, konstant, k 2 bis 10; NA als 0 umgesetzt),
#   d  seq.Date(s, by = "<k> months|years", length.out = 2)[2] ↔ sensitivity._seq_date_2nd (Monatsenden 28. bis 31.,
#      29.02., k von -1200 bis 1200 Monaten; Jahre 101 bis 9899),
#   v  (Jahr, Monat, Tag) eines Tages ↔ data_prep._days_to_civil und zurück ↔ data_prep._civil_to_days.
# Warnungen und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261128)
ref_bereich("folge_fuzz", alle = TRUE); ref_init("folge_fuzz")

PY <- paste0("import math\nfrom simlev import dependence as DEP, param_search as PS, sensitivity as SE, data_prep as DP, withdrawal as W\n",
             "NA = simlev._r.fmt.NA_REAL\nvek = lambda x: np.atleast_1d(np.asarray(x, dtype=np.float64))\n")
JL <- paste0("DEP = SL.Dependence; PS = SL.ParamSearch; SE = SL.Sensitivity; DP = SL.DataPrep; W = SL.Withdrawal\n",
             "vek(x) = x isa AbstractVector ? collect(Float64, x) : [Float64(x)]\n")
num <- function(v) if (is.na(v)) "NA" else if (v == 0 && 1 / v < 0) "-0" else sprintf("%.17g", v)
pnum <- function(v) if (v == 0 && 1 / v < 0) "-0.0" else if (is.infinite(v)) (if (v > 0) "math.inf" else "-math.inf") else sprintf("float('%.17g')", v)
jnum <- function(v) if (v == 0 && 1 / v < 0) "-0.0" else if (is.infinite(v)) (if (v > 0) "Inf" else "-Inf") else sprintf("%.17g", v)
ganz <- function(v) sprintf("%.0f", v)

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("c", "l", "l", "b", "k", "k", "d", "d", "v"))
  if (typ == "c") {
    a <- pick(list(sample(-50:150, 1), round(runif(1, -50, 50), pick(1:3)), pick(c(2^31 + 3, -2^31 - 7.5, 1e10))))
    d <- sample(0:60, 1) + pick(c(0, 0, -1e-9, 1e-9, -1e-7, -1.3e-7, 1e-7, 0.5, -0.25))
    if (d < 0) d <- 0
    b <- a + if (coin(0.3)) -d else d
    fuzz_case(sprintf("c%05d", kk),
      r = sprintf("as.numeric(seq(%s, %s))", num(a), num(b)),
      py = paste0(PY, sprintf("result = W._seq_from_to(%s, %s)", pnum(a), pnum(b))),
      jl = paste0(JL, sprintf("result = W._seq_from_to(%s, %s)", jnum(a), jnum(b))),
      inputs = list())
  } else if (typ == "l") {
    a <- pick(list(runif(1, -10, 10), 0, -0, 1, round(rnorm(1) * 100), 1e-300, 1e308, -1.5e308))
    b <- pick(list(runif(1, -10, 10), a, 0, -0, 1, 1.7e308, -1e308, 2^53))
    fin <- is.finite(b - a)
    if (coin(0.4) && fin) {
      n <- pick(c(1, 2, 3, 4, 7, 10, 50))
      fuzz_case(sprintf("l%05d", kk),
        r = sprintf("as.numeric(seq(%s, %s, length.out = %s))", num(a), num(b), ganz(n)),
        py = paste0(PY, sprintf("result = vek(DEP._seq_len_out(%s, %s, %s))", pnum(a), pnum(b), ganz(n))),
        jl = paste0(JL, sprintf("result = vek(DEP._seq_len_out(Float64(%s), Float64(%s), %s))", jnum(a), jnum(b), ganz(n))),
        inputs = list())
    } else {
      n <- pick(c(0, 1, 2, 3, 4, 7, 10, 50, 2.5, 6.01))
      fuzz_case(sprintf("m%05d", kk),
        r = sprintf("as.numeric(seq(%s, %s, length.out = %s))", num(a), num(b), num(n)),
        py = paste0(PY, sprintf("result = vek(PS._seq_len_out(%s, %s, %s))", pnum(a), pnum(b), pnum(n))),
        jl = paste0(JL, sprintf("result = vek(PS._seq_len_out(%s, %s, %s))", jnum(a), jnum(b), jnum(n))),
        inputs = list())
    }
  } else if (typ == "b") {
    v <- pick(1:6)
    if (v == 1) { a <- round(runif(1, -100, 100), 2); s <- pick(c(0.1, 0.25, 1, 3, 0.3)); b <- a + s * sample(0:40, 1) + pick(c(0, 1e-12, -1e-12, 0.05)) }
    if (v == 2) { a <- pick(c(0, -0, 5)); b <- a; s <- pick(c(1, 0.5)) }
    if (v == 3) { a <- 1e15; b <- a + pick(c(0.05, 0.1)); s <- 0.01 }
    if (v == 4) { a <- -1.5e308; b <- 1.6e308; s <- pick(c(1e307, 3e307)) }
    if (v == 5) { a <- round(runif(1, 0, 10), 1); b <- a - pick(c(1, 3.5)); s <- -pick(c(0.5, 1, 0.3)) }
    if (v == 6) { a <- 1; b <- pick(c(5, -5)); s <- pick(c(-1, 1)); if (sign(b - a) == sign(s)) s <- -s }
    fuzz_case(sprintf("b%05d", kk),
      r = sprintf("as.numeric(seq(%s, %s, by = %s))", num(a), num(b), num(s)),
      py = paste0(PY, sprintf("result = vek(PS._seq_by(%s, %s, %s))", pnum(a), pnum(b), pnum(s))),
      jl = paste0(JL, sprintf("result = vek(PS._seq_by(%s, %s, %s))", jnum(a), jnum(b), jnum(s))),
      inputs = list())
  } else if (typ == "k") {
    n <- pick(c(1, 2, 5, 30, 300))
    x <- switch(pick(1:5), rnorm(n), round(rnorm(n, 0, 3)), as.numeric(rank(round(rnorm(n), 1))), rep(pick(c(0, -0, 2.5, -1e5)), n),
                sample(c(-1, 0, -0, 1, 2), n, TRUE))
    if (n > 1 && coin(0.3)) x[sample.int(n, max(1L, n %/% 5L))] <- NA
    if (all(is.na(x))) x[1] <- 1
    k <- pick(2:10)
    fuzz_case(sprintf("k%05d", kk),
      r = sprintf("as.numeric(cut(x, %d, labels = FALSE))", k),
      py = paste0(PY, sprintf("r = DEP._cut_n(vek(x), %d)\nresult = np.where(r == 0, NA, r.astype(np.float64))", k)),
      jl = paste0(JL, sprintf("r = DEP._cut_n(vek(x), %d)\nresult = [c == 0 ? SL.NA : Float64(c) for c in r]", k)),
      inputs = list(x = x))
  } else if (typ == "d") {
    z <- pick(list(
      as.numeric(as.Date(sprintf("%04d-%02d-%02d", sample(101:9800, 1), sample(1:12, 1), sample(28:31, 1)), optional = TRUE)),
      as.numeric(as.Date(sprintf("%04d-02-29", pick(c(1996, 2000, 2012, 2024, 400, 1600))))),
      as.numeric(as.Date(sprintf("%d-%02d-01", sample(1900:2100, 1), sample(1:12, 1)))),
      sample(-600000:2400000, 1)))
    if (is.na(z)) z <- as.numeric(as.Date("2001-01-31"))
    if (coin(0.6)) { k <- pick(list(sample(-1200:1200, 1), pick(c(1, -1, 12, -12, 0, 6, 13)))); u <- pick(c("months", "month")) }
    else { k <- pick(list(sample(-90:90, 1), pick(c(1, -1, 10, -10, 4)))); u <- pick(c("years", "year")) }
    by <- if (abs(k) == 1 && coin(0.3)) (if (k > 0) u else paste0("-1 ", u)) else paste(k, u)
    fuzz_case(sprintf("d%05d", kk),
      r = sprintf("as.numeric(seq.Date(as.Date(%s, origin = '1970-01-01'), by = '%s', length.out = 2)[2])", ganz(z), by),
      py = paste0(PY, sprintf("r = SE._seq_date_2nd(np.datetime64(%s, 'D'), '%s')\nresult = float((r - np.datetime64(0, 'D')).astype(np.int64))", ganz(z), by)),
      jl = paste0(JL, sprintf("result = DP._day_of(SE._seq_date_2nd(DP._date_of(%s), \"%s\"))", ganz(z), by)),
      inputs = list())
  } else {
    n <- pick(c(1, 2, 10, 50))
    z <- pick(list(sample(-1000000:3000000, n, TRUE), sample(-800:800, n, TRUE),
                   as.numeric(as.Date(sprintf("%04d-%02d-%02d", sample(1:9999, n, TRUE), sample(1:12, n, TRUE), sample(1:28, n, TRUE))))))
    lt <- as.POSIXlt(as.Date(z, origin = "1970-01-01"))
    y <- lt$year + 1900; m <- lt$mon + 1; d <- lt$mday
    zs <- paste(ganz(z), collapse = ", ")
    fuzz_case(sprintf("v%05d", kk),
      r = sprintf("lt <- as.POSIXlt(as.Date(c(%s), origin = '1970-01-01')); list(as.numeric(lt$year + 1900), as.numeric(lt$mon + 1), as.numeric(lt$mday))", zs),
      py = paste0(PY, sprintf("y, m, d = DP._days_to_civil(np.array([%s], dtype=np.int64))\nresult = [y.astype(np.float64), m.astype(np.float64), d.astype(np.float64)]", zs)),
      jl = paste0(JL, sprintf("t = [DP._days_to_civil(v) for v in Int64[%s]]\nresult = [Float64[e[1] for e in t], Float64[e[2] for e in t], Float64[e[3] for e in t]]", zs)),
      inputs = list())
    if (all(y >= 1 & y <= 9999)) {
      ys <- paste(ganz(y), collapse = ", "); ms <- paste(ganz(m), collapse = ", "); ds <- paste(ganz(d), collapse = ", ")
      fuzz_case(sprintf("w%05d", kk),
        r = sprintf("as.numeric(c(%s))", zs),
        py = paste0(PY, sprintf("result = np.asarray(DP._civil_to_days(np.array([%s]), np.array([%s]), np.array([%s])), dtype=np.float64)", ys, ms, ds)),
        jl = paste0(JL, sprintf("yy = Int64[%s]; mm = Int64[%s]; dd = Int64[%s]\nresult = Float64[DP._civil_to_days(yy[i], mm[i], dd[i]) for i in eachindex(yy)]", ys, ms, ds)),
        inputs = list())
    }
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/da_fuzz.R – Fuzz der Auswertung (seit 1.7.0 im Kern: core/slc_aus_da.cpp, die gemeinsamen
# Kennzahlformeln in core/slc_gnu_num.h und research_vec op 38 in core/slk_iba_verteiler.h; bis 1.6.6 rechneten die
# Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/da_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul da_fuzz; der erste
# Buchstabe der Kennung nennt die Art. Die Reihen entstehen über .da_series aus data.frame(date, value) mit inneren NA
# (aufgefüllte Tage), Kalendertagen, Werktagen oder Lücken bis 30 Tage, Jahren 1900 bis 2090:
#   r  .da_rf: Zins als Reihe (auch negativ, mit Stufen), mit und ohne Deflator, Zeilen kk mit Lücken;
#   p  .da_period_values (Monat, Jahr) und .da_monthly_table: Jahres- und Monatswechsel, ein Monat;
#   d  .da_drawdowns: zufällig, konstant, steigend, offener Drawdown, gleiche Tiefen, top 0, 1, 3, 10, Inf;
#   m  .da_metrics: Längen 2 bis 3000, aufgefüllte Tage 0 bis 60 %, konstant, Rauschen, steigend, Crash, Stufen von
#      var_levels, Zins und Deflator;
#   o  .da_rolling: Fenster 2 bis 36, ohne Benchmark, später beginnender und früh endender Benchmark, Benchmark ohne
#      Schwankung;
#   s  calculate_skewness und calculate_kurtosis: n 0 bis 8, NA, NaN, ±Inf, konstant, Rauschen, sehr große Abstände,
#      excess, na.rm = FALSE.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261146)
ref_bereich("da_fuzz", alle = TRUE); ref_init("da_fuzz")

PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom simlev import _aus_deep_analysis as DA\nfrom namensraum import namensraum\n_sb = namensraum('_sim_base', '_pz_sim')\n"
JL <- "DA = SL.DeepAnalysis\n"
vpy <- function(...) paste0(PY, paste0(sprintf("%s = np.atleast_1d(np.asarray(%s, dtype=np.float64))\n", c(...), c(...)), collapse = ""))
vjl <- function(...) paste0(JL, paste0(sprintf("%s = %s isa AbstractVector ? collect(Float64, %s) : [Float64(%s)]\n", c(...), c(...), c(...), c(...)), collapse = ""))
num <- function(v) sprintf("%.17g", v)

# Kalender: Kalendertage, Werktage oder Lücken
tage <- function(n) {
  d0 <- as.Date(pick(c("1900-01-01", "1969-12-30", "1999-12-20", "2016-02-27", "2023-11-28", "2089-06-30"))) + sample.int(400, 1)
  art <- pick(c("tag", "tag", "werk", "luecke"))
  if (art == "tag") return(d0 + 0:(n - 1))
  if (art == "werk") { d <- d0 + 0:(2 * n + 10); d <- d[as.integer(format(d, "%u")) < 6]; return(d[seq_len(n)]) }
  d0 + cumsum(c(0, sample(c(1, 1, 1, 2, 3, 7, 30), n - 1, replace = TRUE)))
}
# Wertreihe einer Form
werte <- function(n, form = pick(c("zufall", "zufall", "zufall", "konstant", "rauschen", "steigend", "crash", "stufen", "offen"))) {
  v <- switch(form,
    zufall = 100 * cumprod(1 + rnorm(n, pick(c(0, 3e-4, -2e-4)), pick(c(0.002, 0.01, 0.03)))),
    konstant = rep(pick(c(1, 100, 123.45, 0.1)), n),
    rauschen = 100 * 1.0001^(0:(n - 1)),
    steigend = 50 * cumprod(1 + abs(rnorm(n, 0, 0.004))),
    crash = { x <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.01)); k <- sample.int(n, 1); x[k:n] <- x[k:n] * pick(c(0.5, 0.1, 1e-3)); x },
    stufen = c(100, 110, 99, 120)[sample.int(4, n, replace = TRUE)],
    offen = c(100, 110, 99, 110, 99, 115, rep(120, max(0, n - 6)))[seq_len(n)] * c(rep(1, max(1, n - 3)), rep(0.9, min(3, n - 1)))[seq_len(n)])
  if (length(v) < n) v <- rep_len(v, n)
  v
}
reihe <- function(n, form = NULL, na = pick(c(0, 0, 0.05, 0.3, 0.6))) {
  v <- if (is.null(form)) werte(n) else werte(n, form)
  if (na > 0 && n > 2) { k <- 2:(n - 1); v[k[runif(length(k)) < na]] <- NA }
  data.frame(date = tage(n), value = v)
}
SER_R <- "s <- SimLev:::.da_series(x, 'A')\n"
SER_PY <- "s = DA._da_series(x, 'A')\n"
SER_JL <- "s = DA._da_series(x, \"A\")\n"
RATE_R <- "rate <- rr[seq_along(s$date)]\n"
RATE_PY <- "rate = np.asarray(rr, dtype=np.float64)[:len(s['date'])]\n"
RATE_JL <- "rate = collect(Float64, rr)[1:length(s.date)]\n"
zins <- function(n) {
  z <- pick(list(rep(0, n), rep(pick(c(1, 3, -0.5, 12)), n), round(cumsum(rnorm(n, 0, 0.02)) + 2, 4)))
  if (coin(0.2)) z[sample.int(n, 1):n] <- pick(c(0, 5, -1))
  z
}

arten <- c(rep("r", 12), rep("p", 10), rep("d", 18), rep("m", 32), rep("o", 16), rep("s", 12))
for (k in seq_len(N)) {
  set.seed(seed0 + k)
  art <- pick(arten)
  id <- sprintf("%s%05d", art, k)
  if (art == "r") {
    n <- pick(c(2, 3, 10, 60, 400, 1500)); x <- reihe(n); rr <- zins(n)
    defl <- coin(0.4)
    kk <- sort(unique(c(1L, sample.int(n, max(1, round(n * runif(1)))))))
    in_ <- list(x = x, rr = rr, kk = as.numeric(kk))
    if (defl) in_$df <- 100 * cumprod(1 + rnorm(n, 2e-4, 1e-3))
    dr <- if (defl) "df[seq_along(s$date)]" else "NULL"
    dp <- if (defl) "np.asarray(df, dtype=np.float64)[:len(s['date'])]" else "None"
    dj <- if (defl) "collect(Float64, df)[1:length(s.date)]" else "nothing"
    fuzz_case(id,
      r = paste0(SER_R, RATE_R, sprintf("kk <- kk[kk <= length(s$date)]\nz <- SimLev:::.da_rf(s$date, rate, kk, %s)\nlist(z$r, z$ann, z$cum)", dr)),
      py = paste0(PY, SER_PY, RATE_PY, sprintf("kk = np.asarray(kk, dtype=np.int64); kk = kk[kk <= len(s['date'])] - 1\nz = DA._da_rf(s['date'], rate, kk, %s)\nresult = [z['r'], z['ann'], z['cum']]", dp)),
      jl = paste0(JL, SER_JL, RATE_JL, sprintf("kk = Int[Int(v) for v in kk if v <= length(s.date)]\nz = DA._da_rf(s.date, rate, kk, %s)\nresult = [z[\"r\"], z[\"ann\"], z[\"cum\"]]", dj)),
      inputs = in_, conds = TRUE)
  } else if (art == "p") {
    n <- pick(c(2, 5, 31, 70, 400, 1200)); x <- reihe(n, na = 0)
    unit <- pick(c("month", "year"))
    if (coin(0.5)) {
      fuzz_case(id,
        r = paste0(SER_R, sprintf("p <- SimLev:::.da_period_values(s$date, s$value, '%s')\nlist(as.numeric(p$date), p$value, p$start_value, as.numeric(p$start_date))", unit)),
        py = paste0(PY, SER_PY, sprintf("p = DA._da_period_values(s['date'], s['value'], '%s')\nresult = [np.asarray(p['date'], dtype=np.float64), np.asarray(p['value'], dtype=np.float64), p['start_value'], p['start_date']]", unit)),
        jl = paste0(JL, SER_JL, sprintf("p = DA._da_period_values(s.date, s.value, \"%s\")\nresult = [p.date, p.value, p.start_value, p.start_date]", unit)),
        inputs = list(x = x), conds = TRUE)
    } else {
      fuzz_case(id,
        r = paste0(SER_R, "SimLev:::.da_monthly_table(s)"),
        py = paste0(PY, SER_PY, "result = DA._da_monthly_table(s)"),
        jl = paste0(JL, SER_JL, "result = DA._da_monthly_table(s)"),
        inputs = list(x = x), conds = TRUE)
    }
  } else if (art == "d") {
    n <- pick(c(2, 3, 8, 40, 300, 2000)); x <- reihe(n, na = 0)
    top <- pick(c(0, 1, 3, 10, Inf))
    tr <- if (is.finite(top)) num(top) else "Inf"; tp <- if (is.finite(top)) num(top) else "float('inf')"
    fuzz_case(id,
      r = paste0(SER_R, sprintf("SimLev:::.da_drawdowns(s$date, s$value, %s)", tr)),
      py = paste0(PY, SER_PY, sprintf("result = DA._da_drawdowns(s['date'], s['value'], %s)", tp)),
      jl = paste0(JL, SER_JL, sprintf("result = DA._da_drawdowns(s.date, s.value, %s)", tr)),
      inputs = list(x = x), conds = TRUE)
  } else if (art == "m") {
    n <- pick(c(2, 3, 5, 30, 90, 400, 1500, 3000)); x <- reihe(n); rr <- zins(n)
    lev <- pick(list(c(0.01, 0.05, 0.1), 0.05, c(0.5, 0.25), c(0.001, 0.2, 0.3, 0.9)))
    ppy <- pick(c(252, 365.25, 12, 52, 260.7))
    in_ <- list(x = x, rr = rr, lev = lev, ppy = ppy)
    fuzz_case(id,
      r = paste0(SER_R, RATE_R, "unname(SimLev:::.da_metrics(s, rate, ppy, lev))"),
      py = paste0(vpy("lev"), SER_PY, RATE_PY, "result = DA._da_metrics(s, rate, float(ppy), list(lev)).to_numpy()"),
      jl = paste0(vjl("lev"), SER_JL, RATE_JL, "result = DA._da_metrics(s, rate, Float64(ppy), lev)[2]"),
      inputs = in_, conds = TRUE)
  } else if (art == "o") {
    n <- pick(c(40, 90, 400, 1200, 2500)); x <- reihe(n); rr <- zins(n)
    w <- pick(c(2, 3, 6, 12, 24, 36))
    bart <- pick(c("ohne", "ohne", "spaet", "frueh", "konstant", "gleich"))
    in_ <- list(x = x, rr = rr, w = w)
    br <- "NULL"; bp <- "None"; bj <- "nothing"
    if (bart != "ohne") {
      b <- x; b$value <- werte(n, if (bart == "konstant") "konstant" else "zufall")
      if (bart == "spaet") b <- b[-seq_len(sample.int(n %/% 2, 1)), ]
      if (bart == "frueh") b <- b[seq_len(n - sample.int(n %/% 2, 1)), ]
      if (bart == "gleich" && coin(0.5)) b$value[sample.int(nrow(b), 1)] <- NA
      if (nrow(b) >= 2 && !is.na(b$value[1]) && !is.na(b$value[nrow(b)])) {
        in_$bx <- b
        br <- "SimLev:::.da_series(bx, 'B')"; bp <- "DA._da_series(bx, 'B')"; bj <- "DA._da_series(bx, \"B\")"
      }
    }
    fuzz_case(id,
      r = paste0(SER_R, RATE_R, sprintf("SimLev:::.da_rolling(s, %s, w, SimLev:::.da_rf(s$date, rate, 1L, s$defl)$cum)", br)),
      py = paste0(PY, SER_PY, RATE_PY, sprintf("result = DA._da_rolling(s, %s, int(w), DA._da_rf(s['date'], rate, [0], s.get('defl'))['cum'])", bp)),
      jl = paste0(JL, SER_JL, RATE_JL, sprintf("result = DA._da_rolling(s, %s, Int(w), DA._da_rf(s.date, rate, [1], s.defl)[\"cum\"])", bj)),
      inputs = in_, conds = TRUE)
  } else {
    n <- pick(0:8)
    v <- pick(list(rnorm(n), rep(3, n), 100 * 1.0001^(0:(max(n, 1) - 1))[seq_len(n)], rnorm(n) * 1e103, round(rnorm(n), 1)))
    if (n > 0 && coin(0.25)) v[sample.int(n, 1)] <- pick(c(NA, NaN, Inf, -Inf))
    nr <- coin(0.8); ex <- coin(0.7)
    lr <- if (nr) "TRUE" else "FALSE"; lp <- if (nr) "True" else "False"; lj <- if (nr) "true" else "false"
    er <- if (ex) "TRUE" else "FALSE"; ep <- if (ex) "True" else "False"; ej <- if (ex) "true" else "false"
    fuzz_case(id,
      r = sprintf("v <- as.numeric(v)\nc(as.numeric(SimLev:::calculate_skewness(v, na.rm = %s)), as.numeric(SimLev:::calculate_kurtosis(v, na.rm = %s, excess = %s)))", lr, lr, er),
      py = paste0(vpy("v"), sprintf("result = np.array([_sb.calculate_skewness(v, na_rm=%s), _sb.calculate_kurtosis(v, na_rm=%s, excess=%s)], dtype=np.float64)", lp, lp, ep)),
      jl = paste0(vjl("v"), sprintf("result = Float64[SL.calculate_skewness(v; na_rm = %s), SL.calculate_kurtosis(v; na_rm = %s, excess = %s)]", lj, lj, ej)),
      inputs = list(v = v), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

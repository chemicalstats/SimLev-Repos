# tests/werkzeuge/gleichlauf/dab_fuzz.R – Fuzz der Benchmark-Kennzahlen, Korrelationen und Aufbereitung der Reihen von
# result_analysis() (seit 1.7.0 im Kern: core/slc_aus_da.cpp, sl_da_benchmark, sl_da_cor, sl_da_reihe; bis 1.6.6 rechneten
# die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/dab_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul dab_fuzz; der erste
# Buchstabe der Kennung nennt die Art. Die Reihen liegen auf einem gemeinsamen Grundkalender (Jahre 1900 bis 2090) als
# Kalendertage, Werktage, Lücken oder Ausschnitt, mit inneren NA (aufgefüllte Tage):
#   b  result_analysis() mit 2 bis 4 Reihen, Benchmark als Name oder eigene Tabelle (auch mit Attribut filled aus
#      series_align), risk_free als Zahl oder Reihe, inflation als Zahl oder Preisindex;
#   d  .da_benchmark direkt: Benchmark konstant, nur steigend, nur fallend, wenige gemeinsame Tage, gleich der Reihe,
#      Deflator, ppy 12 bis 365,25;
#   c  Korrelationen von result_analysis(): 2 bis 4 Reihen mit 20 bis 130 gemeinsamen Tagen über Monatsgrenzen, konstante
#      und gleiche Spalten;
#   s  .da_series direkt: unsortierte Zeilen, doppelte Daten (letzter Wert auch NA), Zeilen ohne Datum, NA am Rand,
#      Attribut filled aus series_align.
# Ausgegeben werden nur benchmark_metrics und correlation bzw. die Ergebnisse der direkt gerufenen Funktion, dazu
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261147)
ref_bereich("dab_fuzz", alle = TRUE); ref_init("dab_fuzz")

PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom simlev import _aus_deep_analysis as DA\nfrom simlev._kon_data_prep import series_align\n"
JL <- "DA = SL.DeepAnalysis\n"
num <- function(v) sprintf("%.17g", v)

# Grundkalender: n Kalendertage ab einem Start
grund <- function(n) as.Date(pick(c("1900-01-01", "1969-12-30", "1999-12-20", "2016-02-27", "2023-11-28", "2089-06-30"))) +
  sample.int(400, 1) + 0:(n - 1)
# Teilkalender einer Reihe aus dem Grundkalender
teil_tage <- function(g) {
  n <- length(g)
  art <- pick(c("alle", "alle", "werk", "luecke", "ausschnitt"))
  d <- switch(art,
    alle = g,
    werk = g[as.integer(format(g, "%u")) < 6],
    luecke = g[sort(sample.int(n, max(3, round(n * runif(1, 0.4, 0.9)))))],
    ausschnitt = { a <- sample.int(max(1, n %/% 3), 1); g[a:min(n, a + max(5, round(n * runif(1, 0.3, 1))))] })
  if (length(d) < 3) d <- g[1:min(n, 3)]
  d
}
werte <- function(n, form = pick(c("zufall", "zufall", "zufall", "konstant", "steigend", "fallend", "crash"))) {
  switch(form,
    zufall = pick(c(1, 50, 100, 1234.5)) * cumprod(1 + rnorm(n, pick(c(0, 3e-4, -2e-4)), pick(c(0.002, 0.01, 0.03)))),
    konstant = rep(pick(c(1, 100, 7.5)), n),
    steigend = 50 * cumprod(1 + 1e-5 + abs(rnorm(n, 0, 0.004))),
    fallend = 50 * cumprod(1 - 1e-5 - abs(rnorm(n, 0, 0.004))),
    crash = { x <- 100 * cumprod(1 + rnorm(n, 2e-4, 0.01)); k <- sample.int(n, 1); x[k:n] <- x[k:n] * pick(c(0.5, 0.1)); x })
}
reihe <- function(d, form = NULL, na = pick(c(0, 0, 0.05, 0.3))) {
  n <- length(d)
  v <- if (is.null(form)) werte(n) else werte(n, form)
  if (na > 0 && n > 3) { k <- 2:(n - 1); v[k[runif(length(k)) < na]] <- NA }
  data.frame(date = d, value = v)
}
zins <- function(n) {
  z <- pick(list(rep(0, n), rep(pick(c(1, 3, -0.5, 12)), n), round(cumsum(rnorm(n, 0, 0.02)) + 2, 4)))
  if (coin(0.2)) z[sample.int(n, 1):n] <- pick(c(0, 5, -1))
  z
}
qs <- function(v) paste0("'", v, "'")
lr <- function(nm) sprintf("list(%s)", paste(sprintf("%s = %s", nm, nm), collapse = ", "))
lp <- function(nm) sprintf("{%s}", paste(sprintf("'%s': %s", nm, nm), collapse = ", "))
lj <- function(nm) sprintf("SL.RList(%s)", paste(sprintf("\"%s\" => %s", nm, nm), collapse = ", "))
AUS_R <- "list(r$benchmark_metrics, r$correlation$daily, r$correlation$monthly)"
AUS_PY <- "result = [r['benchmark_metrics'], r['correlation']['daily'], r['correlation']['monthly']]"
AUS_JL <- "result = Any[r[\"benchmark_metrics\"], r[\"correlation\"][\"daily\"], r[\"correlation\"][\"monthly\"]]"

arten <- c(rep("b", 40), rep("d", 30), rep("c", 18), rep("s", 12))
for (k in seq_len(N)) {
  set.seed(seed0 + k)
  art <- pick(arten)
  id <- sprintf("%s%05d", art, k)
  if (art == "b" || art == "c") {
    ng <- if (art == "b") pick(c(40, 120, 400, 1200)) else pick(c(20, 31, 32, 45, 59, 62, 70, 95, 130))
    g <- grund(ng)
    ks <- pick(c(2, 2, 3, 4))
    nm <- c("a", "b", "c", "d")[seq_len(ks)]
    in_ <- list()
    for (j in seq_len(ks)) {
      d <- if (art == "c" && coin(0.6)) g else teil_tage(g)
      x <- reihe(d, form = if (art == "c" && coin(0.15)) pick(c("konstant", "zufall")) else NULL)
      if (art == "c" && j == 2 && coin(0.1)) x <- in_[[1]]
      in_[[nm[j]]] <- x
    }
    bspec <- pick(c("ohne", "name", "eigen", "eigen_al"))
    if (art == "c") bspec <- pick(c("ohne", "ohne", "name"))
    rf <- pick(c("0", "zahl", "reihe"))
    infl <- pick(c("ohne", "ohne", "zahl", "index"))
    ar <- ""; ap <- ""; aj <- ""
    if (bspec == "name") { b <- pick(nm); ar <- sprintf(", benchmark = '%s'", b); ap <- sprintf(", benchmark='%s'", b); aj <- sprintf(", benchmark = \"%s\"", b) }
    pre_r <- ""; pre_p <- ""; pre_j <- ""
    if (bspec %in% c("eigen", "eigen_al")) {
      bx <- reihe(teil_tage(g), form = pick(c("zufall", "zufall", "konstant", "steigend", "fallend")))
      in_$bx <- bx
      if (bspec == "eigen") { ar <- ", benchmark = bx"; ap <- ", benchmark=bx"; aj <- ", benchmark = bx" }
      else { ar <- ", benchmark = series_align(value = bx)"; ap <- ", benchmark=series_align(value=bx)"; aj <- ", benchmark = SL.DataPrep.series_align(value = bx)" }
    }
    if (rf == "zahl") { z <- pick(c(1, 2.5, -0.5)); ar <- paste0(ar, ", risk_free = ", num(z)); ap <- paste0(ap, ", risk_free=", num(z)); aj <- paste0(aj, ", risk_free = ", num(z)) }
    if (rf == "reihe") {
      tg <- sort(unique(c(1, sample.int(ng, 3))))
      in_$rfx <- data.frame(date = g[tg], rate = round(runif(length(tg), -1, 6), 2))
      ar <- paste0(ar, ", risk_free = rfx"); ap <- paste0(ap, ", risk_free=rfx"); aj <- paste0(aj, ", risk_free = rfx")
    }
    if (infl == "zahl") { z <- pick(c(2, 0.5, 8)); ar <- paste0(ar, ", inflation = ", num(z)); ap <- paste0(ap, ", inflation=", num(z)); aj <- paste0(aj, ", inflation = ", num(z)) }
    if (infl == "index") {
      in_$cpi <- data.frame(date = c(g[1] - 40, g[1] + seq(0, ng, by = 30)), value = round(100 * cumprod(1 + runif(2 + ng %/% 30, 0, 0.004)), 3))
      ar <- paste0(ar, ", inflation = cpi"); ap <- paste0(ap, ", inflation=cpi"); aj <- paste0(aj, ", inflation = cpi")
    }
    ry <- pick(c(0.25, 0.5, 1)); ar <- paste0(ar, ", rolling_years = ", num(ry)); ap <- paste0(ap, ", rolling_years=", num(ry)); aj <- paste0(aj, ", rolling_years = ", num(ry))
    fuzz_case(id,
      r = sprintf("r <- result_analysis(%s%s)\n%s", lr(nm), ar, AUS_R),
      py = paste0(PY, sprintf("r = DA.result_analysis(%s%s)\n%s", lp(nm), ap, AUS_PY)),
      jl = paste0(JL, sprintf("r = DA.result_analysis(%s; %s)\n%s", lj(nm), sub("^, ", "", aj), AUS_JL)),
      inputs = in_, conds = TRUE)
  } else if (art == "d") {
    ng <- pick(c(6, 20, 90, 400, 1500)); g <- grund(ng)
    x <- reihe(teil_tage(g))
    bart <- pick(c("zufall", "zufall", "konstant", "steigend", "fallend", "wenig", "gleich"))
    bx <- if (bart == "gleich") x else if (bart == "wenig") reihe(g[sort(sample.int(ng, pick(c(3, 4, 5))))], na = 0)
          else reihe(teil_tage(g), form = if (bart == "zufall") NULL else bart)
    ppy <- pick(c(12, 52, 250, 252, 365.25, 260.7))
    cs <- round(runif(1, -0.2, 0.3), 4); cb <- round(runif(1, -0.2, 0.3), 4)
    defl <- pick(c("ohne", "ohne", "zahl", "index"))
    in_ <- list(x = x, bx = bx, rr = zins(nrow(x)), ppy = ppy, cs = cs, cb = cb)
    dr <- ""; dp <- ""; dj <- ""
    if (defl == "zahl") { z <- pick(c(2, -1, 7)); dr <- sprintf("s <- SimLev:::.da_deflate(s, %s)\n", num(z)); dp <- sprintf("s = DA._da_deflate(s, %s)\n", num(z)); dj <- sprintf("s = DA._da_deflate(s, %s)\n", num(z)) }
    if (defl == "index") {
      in_$cpi <- data.frame(date = c(g[1] - 40, g[1] + seq(0, ng, by = 30)), value = round(100 * cumprod(1 + runif(2 + ng %/% 30, -0.002, 0.004)), 3))
      dr <- "s <- SimLev:::.da_deflate(s, cpi)\n"; dp <- "s = DA._da_deflate(s, cpi)\n"; dj <- "s = DA._da_deflate(s, cpi)\n"
    }
    fuzz_case(id,
      r = paste0("s <- SimLev:::.da_series(x, 'A'); b <- SimLev:::.da_series(bx, 'B')\n", dr,
                 "unname(SimLev:::.da_benchmark(s, b, rr[seq_along(s$date)], ppy, cs, cb))"),
      py = paste0(PY, "s = DA._da_series(x, 'A'); b = DA._da_series(bx, 'B')\n", dp,
                  "result = DA._da_benchmark(s, b, np.asarray(rr, dtype=np.float64)[:len(s['date'])], float(ppy), float(cs), float(cb))"),
      jl = paste0(JL, "s = DA._da_series(x, \"A\"); b = DA._da_series(bx, \"B\")\n", dj,
                  "result = DA._da_benchmark(s, b, collect(Float64, rr)[1:length(s.date)], Float64(ppy), Float64(cs), Float64(cb))"),
      inputs = in_, conds = TRUE)
  } else {
    ng <- pick(c(3, 5, 12, 40, 200)); g <- grund(ng)
    d <- teil_tage(g); n <- length(d)
    v <- werte(n, pick(c("zufall", "konstant", "steigend")))
    if (coin(0.5)) v[runif(n) < 0.25] <- NA
    if (coin(0.3)) v[1:min(n, sample.int(3, 1))] <- NA
    if (coin(0.3)) v[max(1, n - sample.int(3, 1) + 1):n] <- NA
    x <- data.frame(date = d, value = v)
    if (coin(0.4) && n > 2) { j <- sample.int(n, min(n, sample.int(4, 1))); x <- rbind(x, data.frame(date = x$date[j], value = pick(list(NA_real_, x$value[j] * 1.01)))) }
    if (coin(0.25)) x$date[sample.int(nrow(x), 1)] <- NA
    if (coin(0.6)) x <- x[sample.int(nrow(x)), ]
    rownames(x) <- NULL
    al <- coin(0.3)
    xr <- if (al) "series_align(value = x)" else "x"; xp <- if (al) "series_align(value=x)" else "x"
    xj <- if (al) "SL.DataPrep.series_align(value = x)" else "x"
    fuzz_case(id,
      r = sprintf("s <- SimLev:::.da_series(%s, 'A')\nlist(as.numeric(s$date), s$value, s$filled)", xr),
      py = paste0(PY, sprintf("s = DA._da_series(%s, 'A')\nresult = [np.asarray(s['date'], dtype=np.float64), s['value'], s['filled']]", xp)),
      jl = paste0(JL, sprintf("s = DA._da_series(%s, \"A\")\nresult = Any[s.date, s.value, s.filled]", xj)),
      inputs = list(x = x), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/aufb_fuzz.R – Fuzz der Datenaufbereitung (seit 1.7.0 im Kern, core/slc_gka_kal.cpp, core/slc_kon_kal.cpp: Kalender und
# Spaltenschritt von series_align, series_align_macro, series_splice, Umrechnen in series_deflate und
# series_convert_currency; bis 1.6.6 je Sprache eine Fassung).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/aufb_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul aufb_fuzz:
#   a  series_align: 1 bis 4 Quellen (Tabelle mit einer oder zwei Wertspalten, benannter Vektor), ganzzahlige und
#      double-Spalten, NA/NaN, Quelle oder Spalte nur NA, doppelte und unsortierte Daten (Hinweis); calendar, range und
#      fill in allen Kombinationen, max_gap 0 bis 7 und Inf, start/end; Fehler (keine Überlappung, doppelter
#      Spaltenname, linear mit einem Wert); Ergebnis und Attribut filled,
#   m  series_align_macro: Transformationen, periods NULL/1/2/4/12/52/252, Monats-, Quartals-, Jahres-, Wochen- und
#      Tagesreihen mit Lücken im Schlüssel, Monatsenden, doppelte Verfügbarkeit, lag in Tagen und Monaten, Daten vor dem
#      ersten Wert, ganzzahlige Werte, NA/NaN in den Werten, macro als Tabelle oder benannter Vektor, data als Tabelle
#      oder Datumsvektor,
#   s  series_splice: 2 bis 4 Tabellen (gefüllte Läufe von 3 bis 6 Tagen, andere Quellen mit echten oder gefüllten
#      Werten), Vektoren mit dates, erste Reihe ganz NA, Abbruch der Rückwärtskette, Wert <= 0 oder Inf (Fehler),
#   d  series_deflate mit cpi als Spalte, Stufentabelle, benanntem Vektor, Vektor und Zahl, base_date, führende NA,
#      spät endender Preisindex (Warnung),
#   c  series_convert_currency mit fx als Spalte, Stufentabelle, benanntem Vektor, Vektor und Zahl, divide/multiply.
# Warnungen und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R, dazu alle Meldungen in Reihenfolge (r_conds, Hinweise).
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261130)
ref_bereich("aufb_fuzz", alle = TRUE); ref_init("aufb_fuzz")

PY <- paste0("from simlev import _kon_data_prep as DP\n",
             "vek = lambda x: np.atleast_1d(np.asarray(x, dtype=np.float64))\n")
JL <- paste0("DP = SL.DataPrep\n",
             "vek(x) = x isa AbstractVector ? collect(Float64, x) : [Float64(x)]\n")
num <- function(v) if (v == 0 && 1 / v < 0) "-0" else sprintf("%.17g", v)
jnum <- function(v) { s <- num(v); if (grepl("^-?[0-9]+$", s)) paste0(s, ".0") else s }
pnum <- function(v) paste0("float(", jnum(v), ")")
D0 <- as.numeric(as.Date("2003-01-01"))
dtext <- function(z) format(as.Date(z, origin = "1970-01-01"))
opt <- function(r, py, jl) list(r = r, py = py, jl = jl)
args3 <- function(a) { a <- a[!vapply(a, is.null, TRUE)]
  list(r = paste(vapply(a, `[[`, "", "r"), collapse = ", "), py = paste(vapply(a, `[[`, "", "py"), collapse = ", "),
       jl = paste(vapply(a, `[[`, "", "jl"), collapse = ", ")) }
txt <- function(name, s) opt(sprintf("%s = '%s'", name, s), sprintf("%s='%s'", name, s), sprintf("%s = \"%s\"", name, s))

# Kursniveaus (positiv) mit Lücken; ganz: ganzzahlig ohne NA
werte <- function(n, ganz = FALSE, na = TRUE) {
  x <- round(runif(1, 5, 300) * cumprod(1 + rnorm(n, 2e-4, pick(c(0.005, 0.02)))), pick(c(1, 2, 6)))
  if (ganz) return(as.integer(round(x)))
  if (na && coin(0.4)) x[sample.int(n, max(1, n %/% 6))] <- NA
  if (na && n > 1 && coin(0.15)) x[seq_len(sample.int(n - 1, 1))] <- NA
  if (na && n > 1 && coin(0.15)) x[n - seq_len(sample.int(n - 1, 1)) + 1] <- NA
  if (na && coin(0.1)) x[sample.int(n, 1)] <- NaN
  if (na && coin(0.04)) x[] <- NA
  x
}
# Tage einer Quelle: aufsteigend mit Lücken
tage <- function(n, z0) z0 + cumsum(c(0, sample(pick(list(1, c(1, 1, 1, 3), c(1, 2, 5), c(1, 7, 30))), n - 1, TRUE)))

# eine Quelle für series_align: Tabelle (eine oder zwei Wertspalten) oder benannter Vektor
quelle <- function(nm, z0, inp) {
  n <- pick(c(1, 2, 5, 30, 30, 120)); z <- tage(n, z0)
  if (n > 2 && coin(0.08)) z[sample.int(n, 1)] <- z[sample.int(n, 1)]                 # doppeltes Datum (Hinweis)
  z <- sort(z)
  form <- if (coin(0.15)) "benannt" else if (coin(0.25)) "zwei" else "eine"
  if (form == "benannt") {
    z <- unique(z); v <- werte(length(z), na = FALSE); v[is.na(v)] <- 1
    ds <- dtext(z)
    return(list(inp = inp,
      r = sprintf("%s = setNames(c(%s), c(%s))", nm, paste(sapply(v, num), collapse = ", "), paste0("'", ds, "'", collapse = ", ")),
      py = sprintf("%s=pd.Series([%s], index=[%s])", nm, paste(sapply(v, pnum), collapse = ", "), paste0("'", ds, "'", collapse = ", ")),
      jl = sprintf("%s = SL.named(%s)", nm, paste(sprintf("\"%s\" => %s", ds, sapply(v, jnum)), collapse = ", ")), cols = nm))
  }
  d <- data.frame(date = as.Date(z, origin = "1970-01-01"))
  cols <- if (form == "zwei") paste0(nm, c("x", "y")) else "value"
  for (k in cols) d[[k]] <- werte(n, ganz = coin(0.2))
  if (n > 2 && coin(0.1)) d <- d[sample.int(n), , drop = FALSE]                        # unsortiert
  rownames(d) <- NULL
  inp[[nm]] <- d
  list(inp = inp, r = sprintf("%s = %s", nm, nm), py = sprintf("%s=%s", nm, nm), jl = sprintf("%s = %s", nm, nm),
       cols = if (form == "zwei") cols else nm)
}

# Makroreihe: Daten nach Frequenz, Lücken im Schlüssel, Werte (ganz/NA/NaN)
makro <- function() {
  f <- pick(c("m", "m", "me", "q", "y", "w", "d"))
  k <- pick(c(2, 3, 14, 30, 60)); y0 <- sample(1995:2015, 1)
  z <- switch(f,
    m = as.numeric(seq(as.Date(sprintf("%d-%02d-01", y0, sample(1:12, 1))), by = "month", length.out = k)) + pick(c(0, 0, 14)),
    me = as.numeric(seq(as.Date(sprintf("%d-%02d-01", y0, sample(1:12, 1))), by = "month", length.out = k + 1))[-1] - 1,
    q = as.numeric(seq(as.Date(sprintf("%d-%02d-01", y0, pick(c(1, 4, 7, 10)))), by = "3 months", length.out = k)),
    y = as.numeric(seq(as.Date(sprintf("%d-06-30", y0)), by = "year", length.out = k)),
    w = as.numeric(as.Date(sprintf("%d-01-04", y0))) + 7 * (seq_len(k) - 1),
    d = as.numeric(as.Date(sprintf("%d-01-01", y0))) + cumsum(c(0, sample(c(1, 1, 1, 3), k - 1, TRUE))))
  if (k > 3 && coin(0.5)) z <- z[-sample.int(k, sample.int(max(1, k %/% 5), 1))]       # Lücken im Schlüssel
  if (length(z) > 2 && coin(0.05)) z[2] <- z[1]                                          # doppelt (Hinweis)
  n <- length(z)
  v <- if (coin(0.15)) as.integer(round(runif(n, -50, 500))) else round(100 + cumsum(rnorm(n, 0.2, 1)), pick(c(1, 3, 8)))
  if (is.double(v)) {
    if (coin(0.2)) v[sample.int(n, 1)] <- NA
    if (coin(0.1)) v[sample.int(n, 1)] <- NaN
    if (coin(0.08)) v[sample.int(n, 1)] <- 0
  }
  list(z = z, v = v, f = f)
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("a", "a", "a", "a", "m", "m", "m", "s", "s", "d", "c"))
  if (typ == "a") {
    nq <- pick(c(1, 2, 2, 3, 4)); z0 <- D0 + sample(0:4000, 1); inp <- list(); qs <- list(); cols <- character(0)
    for (j in seq_len(nq)) {
      q <- quelle(c("qa", "qb", "qc", "qd")[j], z0 + pick(c(0, 0, 0, 2, 5, -10, 60)), inp); inp <- q$inp
      qs[[j]] <- q; cols <- c(cols, q$cols)
    }
    if (nq > 1 && coin(0.03) && is.data.frame(inp[[1]])) {                 # doppelter Spaltenname (Fehler)
      nm2 <- names(inp)[length(inp)]
      if (is.data.frame(inp[[nm2]]) && nm2 != names(inp)[1]) names(inp[[nm2]])[2] <- names(inp[[1]])[2]
    }
    a <- list(opt(paste(vapply(qs, `[[`, "", "r"), collapse = ", "), paste(vapply(qs, `[[`, "", "py"), collapse = ", "),
                  paste(vapply(qs, `[[`, "", "jl"), collapse = ", ")))
    if (coin(0.7)) a <- c(a, list(txt("calendar", pick(c("day", "union", "intersect")))))
    if (coin(0.6)) a <- c(a, list(txt("range", pick(c("common", "all")))))
    if (coin(0.7)) a <- c(a, list(txt("fill", pick(c("locf", "linear", "none")))))
    if (coin(0.5)) { g <- pick(c(0, 1, 2, 3, 6, 7, 30.5))
      a <- c(a, list(opt(sprintf("max_gap = %s", num(g)), sprintf("max_gap=%s", pnum(g)), sprintf("max_gap = %s", jnum(g))))) }
    if (coin(0.15)) { s <- dtext(z0 + pick(c(-5, 2, 10, 40)))
      a <- c(a, list(opt(sprintf("start = '%s'", s), sprintf("start='%s'", s), sprintf("start = \"%s\"", s)))) }
    if (coin(0.15)) { e <- dtext(z0 + pick(c(5, 30, 100, 300)))
      a <- c(a, list(opt(sprintf("end = '%s'", e), sprintf("end='%s'", e), sprintf("end_ = \"%s\"", e)))) }
    o <- args3(a)
    fuzz_case(sprintf("a%05d", kk),
      r = sprintf("{ x <- series_align(%s); list(df = x, filled = attr(x, 'filled')) }", o$r),
      py = paste0(PY, sprintf("x = DP.series_align(%s)\nresult = dict(df=x, filled=x.attrs['filled'])", o$py)),
      jl = paste0(JL, sprintf("x = DP.series_align(; %s)\nresult = SL.RList(\"df\" => x, \"filled\" => SL.attrs(x)[\"filled\"])", o$jl)),
      inputs = inp, conds = TRUE)
  } else if (typ == "m") {
    mk <- makro(); inp <- list()
    lo <- min(mk$z) - pick(c(0, 10, 60, 400)); hi <- max(mk$z) + pick(c(0, 20, 100, 500))
    dts <- sort(sample(seq(lo, hi), min(pick(c(1, 5, 40, 200)), hi - lo + 1)))
    if (coin(0.05)) dts[sample.int(length(dts), 1)] <- NA
    if (coin(0.1)) dts <- rev(dts)
    if (coin(0.2)) {
      mp <- sprintf("pd.Series(vek(mm), index=[%s])", paste0("'", dtext(mk$z), "'", collapse = ", "))
      mj <- sprintf("SL.named(%s)", paste(sprintf("\"%s\" => mm[%d]", dtext(mk$z), seq_along(mk$z)), collapse = ", "))
      inp$mm <- as.numeric(mk$v); mr <- sprintf("setNames(mm, c(%s))", paste0("'", dtext(mk$z), "'", collapse = ", ")) }
    else { inp$mm <- data.frame(date = as.Date(mk$z, origin = "1970-01-01"), value = mk$v); mr <- "mm"; mp <- "mm"; mj <- "mm" }
    a <- list()
    if (coin(0.8)) a <- c(a, list(txt("transform", pick(c("level", "yoy", "mom", "diff", "yoy_diff")))))
    if (coin(0.5)) { p <- pick(c(1, 2, 4, 12, 52, 252))
      a <- c(a, list(opt(sprintf("periods = %d", p), sprintf("periods=%d", p), sprintf("periods = %d", p)))) }
    if (coin(0.6)) { u <- pick(c("day", "month")); l <- if (u == "day") pick(c(0, 1, 14, 45, 400)) else pick(c(0, 1, 2, 13))
      a <- c(a, list(opt(sprintf("lag = %d", l), sprintf("lag=%d", l), sprintf("lag = %d", l))))
      if (coin(0.8)) a <- c(a, list(txt("lag_unit", u))) }
    o <- args3(a); sep <- if (length(a)) ", " else ""
    inp$dv <- as.Date(dts, origin = "1970-01-01")
    if (coin(0.4) && !anyNA(dts)) {
      inp$dd <- data.frame(date = inp$dv, x = seq_along(dts) * 1.5)
      fuzz_case(sprintf("m%05d", kk),
        r = sprintf("series_align_macro(dd, %s, 'mk'%s%s)", mr, sep, o$r),
        py = paste0(PY, sprintf("result = DP.series_align_macro(dd, %s, name='mk'%s%s)", mp, sep, o$py)),
        jl = paste0(JL, sprintf("result = DP.series_align_macro(dd, %s; name = \"mk\"%s%s)", mj, sep, o$jl)),
        inputs = inp, conds = TRUE)
    } else {
      fuzz_case(sprintf("m%05d", kk),
        r = sprintf("series_align_macro(dv, %s%s%s)", mr, sep, o$r),
        py = paste0(PY, sprintf("result = DP.series_align_macro(dv, %s%s%s)", mp, sep, o$py)),
        jl = paste0(JL, sprintf("result = DP.series_align_macro(dv, %s%s%s)", mj, if (length(a)) "; " else "", o$jl)),
        inputs = inp, conds = TRUE)
    }
  } else if (typ == "s") {
    nq <- pick(c(2, 2, 3, 4)); z0 <- D0 + sample(0:4000, 1); inp <- list()
    vektor <- coin(0.25)
    if (vektor) {
      n <- pick(c(1, 2, 5, 40)); z <- tage(n, z0)
      for (j in seq_len(nq)) { v <- werte(n); if (j == 1 && n > 2 && coin(0.6)) v[seq_len(sample.int(n - 1, 1))] <- NA
        if (coin(0.04)) v[sample.int(n, 1)] <- pick(c(0, -1, Inf)); inp[[paste0("v", j)]] <- v }
      inp$dt <- as.Date(z, origin = "1970-01-01")
      nm <- paste0("v", seq_len(nq))
      fuzz_case(sprintf("s%05d", kk),
        r = sprintf("series_splice(%s, dates = dt)", paste(sprintf("%s = %s", nm, nm), collapse = ", ")),
        py = paste0(PY, sprintf("result = DP.series_splice(%s, dates=dt)", paste(sprintf("%s=vek(%s)", nm, nm), collapse = ", "))),
        jl = paste0(JL, sprintf("result = DP.series_splice(; %s, dates = dt)", paste(sprintf("%s = vek(%s)", nm, nm), collapse = ", "))),
        inputs = inp, conds = TRUE)
    } else {
      for (j in seq_len(nq)) {
        n <- pick(c(1, 3, 20, 80)); st <- if (j == 1) z0 + pick(c(0, 10, 30)) else z0 + pick(c(-40, -5, 0, 3))
        z <- tage(n, st)
        if (j == 1 && n > 8 && coin(0.6)) { a1 <- sample.int(n - 6, 1); z <- z[-(a1 + seq_len(pick(c(3, 4, 5, 6))))] }   # Lauf ohne Werte
        v <- werte(length(z), na = coin(0.5))
        if (j == 1 && coin(0.05)) v[] <- NA
        if (coin(0.04)) v[sample.int(length(v), 1)] <- pick(c(0, -2, Inf))
        inp[[paste0("q", j)]] <- data.frame(date = as.Date(z, origin = "1970-01-01"), value = v)
      }
      nm <- paste0("q", seq_len(nq))
      fuzz_case(sprintf("s%05d", kk),
        r = sprintf("series_splice(%s)", paste(sprintf("%s = %s", nm, nm), collapse = ", ")),
        py = paste0(PY, sprintf("result = DP.series_splice(%s)", paste(sprintf("%s=%s", nm, nm), collapse = ", "))),
        jl = paste0(JL, sprintf("result = DP.series_splice(; %s)", paste(sprintf("%s = %s", nm, nm), collapse = ", "))),
        inputs = inp, conds = TRUE)
    }
  } else {
    n <- pick(c(1, 3, 40, 200)); z <- tage(n, D0 + sample(0:4000, 1))
    d <- data.frame(date = as.Date(z, origin = "1970-01-01"), A = werte(n), B = werte(n, ganz = coin(0.3)))
    fx <- if (typ == "c") round(runif(n, 0.8, 1.3), 4) else round(100 * cumprod(1 + rnorm(n, 0.001, 0.003)), 3)
    if (typ == "d" && n > 1 && coin(0.3)) fx[seq_len(sample.int(n - 1, 1))] <- NA
    if (coin(0.2)) fx[sample.int(n, 1)] <- NA
    if (coin(0.03)) fx[sample.int(n, 1)] <- pick(c(0, -1, Inf))
    d$f <- fx; inp <- list(d = d)
    f <- pick(c("spalte", "spalte", "tabelle", "benannt", "vektor", "zahl"))
    if (f == "spalte") fa <- opt("'f'", "'f'", "\"f\"")
    else if (f == "vektor") { inp$fv <- fx; fa <- opt("fv", "vek(fv)", "vek(fv)") }
    else if (f == "zahl") { v <- fx[is.finite(fx)]; v <- if (length(v)) v[1] else 1.1; fa <- opt(num(v), pnum(v), jnum(v)) }
    else {
      k <- min(pick(c(1, 2, 5)), n); td <- sort(sample(z, k)); if (coin(0.25)) td[1] <- td[1] + pick(c(1, 40))
      if (coin(0.15)) td[k] <- td[1] - pick(c(100, 400))
      td <- sort(unique(td)); tv <- round(runif(length(td), 0.8, 130), 3)
      if (f == "tabelle") { inp$ft <- data.frame(date = as.Date(td, origin = "1970-01-01"), value = tv); fa <- opt("ft", "ft", "ft") }
      else { ds <- dtext(td)
        fa <- opt(sprintf("setNames(c(%s), c(%s))", paste(sapply(tv, num), collapse = ", "), paste0("'", ds, "'", collapse = ", ")),
                  sprintf("pd.Series([%s], index=[%s])", paste(sapply(tv, pnum), collapse = ", "), paste0("'", ds, "'", collapse = ", ")),
                  sprintf("SL.named(%s)", paste(sprintf("\"%s\" => %s", ds, sapply(tv, jnum)), collapse = ", "))) }
    }
    cs <- pick(list("A", c("A", "B"), "B"))
    cr <- sprintf("c(%s)", paste0("'", cs, "'", collapse = ", ")); cp <- sprintf("[%s]", paste0("'", cs, "'", collapse = ", "))
    cj <- sprintf("[%s]", paste0("\"", cs, "\"", collapse = ", "))
    if (typ == "d") {
      a <- list()
      if (coin(0.3)) { b <- dtext(z[sample.int(n, 1)] + pick(c(0, 0, 3, -2)))
        a <- c(a, list(opt(sprintf("base_date = '%s'", b), sprintf("base_date='%s'", b), sprintf("base_date = \"%s\"", b)))) }
      if (coin(0.3)) a <- c(a, list(txt("suffix", "_r")))
      o <- args3(a); sep <- if (length(a)) ", " else ""
      fuzz_case(sprintf("d%05d", kk),
        r = sprintf("series_deflate(d, %s, %s%s%s)", cr, fa$r, sep, o$r),
        py = paste0(PY, sprintf("result = DP.series_deflate(d, %s, %s%s%s)", cp, fa$py, sep, o$py)),
        jl = paste0(JL, sprintf("result = DP.series_deflate(d, %s, %s%s%s)", cj, fa$jl, if (length(a)) "; " else "", o$jl)),
        inputs = inp, conds = TRUE)
    } else {
      a <- list()
      if (coin(0.5)) a <- c(a, list(txt("method", pick(c("divide", "multiply")))))
      if (coin(0.5)) a <- c(a, list(txt("suffix", "_eur")))
      o <- args3(a); sep <- if (length(a)) ", " else ""
      fuzz_case(sprintf("c%05d", kk),
        r = sprintf("series_convert_currency(d, %s, %s%s%s)", cr, fa$r, sep, o$r),
        py = paste0(PY, sprintf("result = DP.series_convert_currency(d, %s, %s%s%s)", cp, fa$py, sep, o$py)),
        jl = paste0(JL, sprintf("result = DP.series_convert_currency(d, %s, %s%s%s)", cj, fa$jl, if (length(a)) "; " else "", o$jl)),
        inputs = inp, conds = TRUE)
    }
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/idx_fuzz.R – Fuzz der Indexreihen (seit 1.7.0 im Kern, core/slc_idx_idx.cpp, core/slc_kon_idx.cpp: index_bond,
# index_money_market, index_currency_hedged, index_total_return, series_leverage; bis 1.6.6 je Sprache eine Fassung).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/idx_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul idx_fuzz:
#   b  index_bond (exact, duration): Renditen normal, um 1e-6 %, gerundet, 0 und -0, NA/NaN einzeln oder überall,
#      an der Grenze -100 % je Kuponperiode (Fehler); Laufzeit 0.25 bis 30, Kupons 0.5 bis 12 je Jahr; Index, duration,
#      convexity,
#   m  index_money_market: Zins mit Abschlag, Basis 360/365, nicht positiver Tagesfaktor und Lücke (Fehler),
#   h  index_currency_hedged: Kurse mit Lücken (auch führend, alle), nicht positive Kurse (Fehler), NA/NaN in beiden
#      Zinsen, Kosten, start,
#   t  index_total_return: Dividenden mit NA/NaN/Inf, yield als Zahl oder Vektor, Quellensteuer bis 100 %, dates (auch
#      unsortiert), start, Kurse mit Lücken (auch führend, alle), n = 1,
#   l  series_leverage: Hebel 2, 3, 0.5, 1, 0, -1, -2, 40 (Knock-out), Kosten, Spread, start, Index mit Lücken.
# Zinsen als Spalte, Vektor, Zahl, Stufentabelle (auch spät beginnend: Warnung) oder benannter Vektor mit Datumsnamen.
# Tage mit Lücken und doppelten Tagen. Warnungen und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261129)
ref_bereich("idx_fuzz", alle = TRUE); ref_init("idx_fuzz")

PY <- paste0("from simlev import _idx_bonds as BO, _idx_data_prep as DP, _kon_sensitivity as SE\n",
             "vek = lambda x: np.atleast_1d(np.asarray(x, dtype=np.float64))\n")
JL <- paste0("BO = SL.Bonds; DP = SL.DataPrep; SE = SL.Sensitivity\n",
             "vek(x) = x isa AbstractVector ? collect(Float64, x) : [Float64(x)]\n")
num <- function(v) if (v == 0 && 1 / v < 0) "-0" else sprintf("%.17g", v)
jnum <- function(v) { s <- num(v); if (grepl("^-?[0-9]+$", s)) paste0(s, ".0") else s }
pnum <- function(v) paste0("float(", jnum(v), ")")

# Tage mit Lücken und doppelten Tagen (aufsteigend)
tage <- function(n) as.numeric(as.Date("2001-03-01")) + sample(0:3000, 1) + cumsum(c(0, sample(c(0:4, 30), n - 1, TRUE)))
# Kurse (positiv) mit Lücken: einzeln, führend, alle; fehler: eine Zeile <= 0 oder Inf
kurse <- function(n, fehler = FALSE) {
  x <- round(runif(1, 5, 300) * cumprod(1 + rnorm(n, 2e-4, pick(c(0.005, 0.02)))), pick(c(2, 4, 8)))
  if (coin(0.4)) x[sample.int(n, max(1, n %/% 8))] <- NA
  if (n > 1 && coin(0.2)) x[seq_len(sample.int(n - 1, 1))] <- NA
  if (coin(0.05)) x[] <- NA
  if (fehler) x[sample.int(n, 1)] <- pick(c(0, -0, -3, Inf, -Inf))
  x
}
# Zinsreihe in Prozent; na: NA/NaN einstreuen
zinsen <- function(n, na = TRUE) {
  z <- switch(pick(1:4), round(rnorm(n, 2, 1.5), 2), rnorm(n, 3, 2), rep(pick(c(0, -0, 1.25)), n), rnorm(n, 0, 1e-6))
  if (na && coin(0.25)) z[sample.int(n, 1)] <- NA
  if (na && coin(0.1)) z[sample.int(n, 1)] <- NaN
  z
}
# Zinsangabe in einer Form: Spalte (spalte), Vektor (iv), Zahl, Stufentabelle (tb), benannter Vektor; liefert Code je Sprache
form <- function(n, dn, v, spalte, inp, name) {
  f <- pick(c("spalte", "vektor", "vektor", "zahl", "tabelle", "benannt"))
  if (f == "spalte") return(list(r = sprintf("'%s'", spalte), py = sprintf("'%s'", spalte), jl = sprintf("\"%s\"", spalte), inp = inp))
  if (f == "vektor") { inp[[name]] <- v; return(list(r = name, py = sprintf("vek(%s)", name), jl = sprintf("vek(%s)", name), inp = inp)) }
  if (f == "zahl") { z <- v[is.finite(v)]; z <- if (length(z)) z[1] else 1.5
    return(list(r = num(z), py = pnum(z), jl = jnum(z), inp = inp)) }
  k <- min(pick(c(1, 2, 4)), n); ud <- sort(unique(dn))
  td <- sort(sample(ud, min(k, length(ud))))
  if (coin(0.25)) td[1] <- td[1] + pick(c(1, 40))   # beginnt nach dem ersten Datentag: Warnung
  td <- unique(td); tv <- round(rnorm(length(td), 2, 1), 2)
  if (f == "tabelle") { inp[[name]] <- data.frame(date = as.Date(td, origin = "1970-01-01"), value = tv)
    return(list(r = name, py = name, jl = name, inp = inp)) }
  ds <- format(as.Date(td, origin = "1970-01-01"))
  list(r = sprintf("setNames(c(%s), c(%s))", paste(sapply(tv, num), collapse = ", "), paste0("'", ds, "'", collapse = ", ")),
       py = sprintf("{%s}", paste(sprintf("'%s': %s", ds, sapply(tv, pnum)), collapse = ", ")),
       jl = sprintf("SL.named(%s)", paste(sprintf("\"%s\" => %s", ds, sapply(tv, jnum)), collapse = ", ")), inp = inp)
}
opt <- function(r, py, jl) list(r = r, py = py, jl = jl)
args3 <- function(...) { a <- list(...); a <- a[!vapply(a, is.null, TRUE)]
  list(r = paste(vapply(a, `[[`, "", "r"), collapse = ", "), py = paste(vapply(a, `[[`, "", "py"), collapse = ", "),
       jl = paste(vapply(a, `[[`, "", "jl"), collapse = ", ")) }
kw <- function(name, v, pyname = name) opt(sprintf("%s = %s", name, num(v)), sprintf("%s=%s", pyname, pnum(v)),
                                           sprintf("%s = %s", name, jnum(v)))

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("b", "b", "b", "m", "m", "h", "h", "t", "t", "t", "l", "l"))
  n <- pick(c(1, 2, 3, 5, 60, 400)); dn <- tage(n)
  d <- data.frame(date = as.Date(dn, origin = "1970-01-01"))
  if (typ == "b") {
    m <- pick(c(1, 2, 4, 12, 0.5)); y <- zinsen(n)
    if (coin(0.15)) y[] <- pick(c(0, -0, 1e-6))
    if (coin(0.05)) y[] <- NA
    if (coin(0.08)) y[sample.int(n, 1)] <- -100 * m * pick(c(1, 1.5))      # Grenze: Fehler
    if (coin(0.05)) y[sample.int(n, 1)] <- -100 * m * 0.999                  # knapp erlaubt
    d$y <- y
    a <- form(n, dn, y, "y", list(d = d), "yv")
    meth <- pick(c("exact", "duration")); mat <- pick(c(0.25, 2, 5, 10, 30)); st <- pick(c(100, 1, 37.5))
    fuzz_case(sprintf("b%05d", kk),
      r = sprintf("{ b <- index_bond(d, %s, maturity = %s, coupon_frequency = %s, method = '%s', start = %s); list(b = as.numeric(b), duration = attr(b, 'duration'), convexity = attr(b, 'convexity')) }",
                  a$r, num(mat), num(m), meth, num(st)),
      py = paste0(PY, sprintf("b = BO.index_bond(d, yield_=%s, maturity=%s, coupon_frequency=%s, method='%s', start=%s)\nresult = dict(b=np.asarray(b), duration=b.attrs['duration'], convexity=b.attrs['convexity'])",
                              a$py, pnum(mat), pnum(m), meth, pnum(st))),
      jl = paste0(JL, sprintf("b = BO.index_bond(d, %s; maturity = %s, coupon_frequency = %s, method = \"%s\", start = %s)\nresult = SL.RList(\"b\" => b.values, \"duration\" => SL.attrs(b)[\"duration\"], \"convexity\" => SL.attrs(b)[\"convexity\"])",
                              a$jl, jnum(mat), jnum(m), meth, jnum(st))),
      inputs = a$inp)
  } else if (typ == "m") {
    i <- zinsen(n, na = FALSE)
    if (coin(0.1)) i[sample.int(n, 1)] <- pick(c(-40000, -400000))           # Tagesfaktor <= 0
    if (coin(0.05)) i[sample.int(n, 1)] <- NA                                  # Lücke
    if (coin(0.03)) i[sample.int(n, 1)] <- pick(c(Inf, -Inf))
    d$i <- i
    a <- form(n, dn, i, "i", list(d = d), "iv")
    o <- args3(kw("spread", pick(c(0, 0.1, -0.2))), kw("basis", pick(c(360, 365))), kw("start", pick(c(100, 1, 37.5))))
    fuzz_case(sprintf("m%05d", kk),
      r = sprintf("index_money_market(d, %s, %s)", a$r, o$r),
      py = paste0(PY, sprintf("result = BO.index_money_market(d, %s, %s)", a$py, o$py)),
      jl = paste0(JL, sprintf("result = BO.index_money_market(d, %s; %s)", a$jl, o$jl)),
      inputs = a$inp)
  } else if (typ == "h") {
    x <- kurse(n, coin(0.06)); d$x <- x; d$zd <- zinsen(n); d$zf <- zinsen(n)
    inp <- list(d = d)
    lo <- if (coin(0.5)) opt("'x'", "'x'", "\"x\"") else { inp$xv <- x; opt("xv", "vek(xv)", "vek(xv)") }
    a1 <- form(n, dn, d$zd, "zd", inp, "dv"); a2 <- form(n, dn, d$zf, "zf", a1$inp, "fv")
    o <- args3(kw("cost", pick(c(0, 0.15))), kw("basis", pick(c(360, 365))),
               if (coin(0.5)) kw("start", pick(c(100, 1, 37.5))))
    fuzz_case(sprintf("h%05d", kk),
      r = sprintf("index_currency_hedged(d, %s, %s, %s, %s)", lo$r, a1$r, a2$r, o$r),
      py = paste0(PY, sprintf("result = BO.index_currency_hedged(d, %s, %s, %s, %s)", lo$py, a1$py, a2$py, o$py)),
      jl = paste0(JL, sprintf("result = BO.index_currency_hedged(d, %s, %s, %s; %s)", lo$jl, a1$jl, a2$jl, o$jl)),
      inputs = a2$inp)
  } else if (typ == "t") {
    p <- kurse(n, coin(0.06)); inp <- list(p = p)
    teile <- list(kw("withholding", pick(c(0, 0, 15, 26.375, 100))))
    if (coin(0.6)) { D <- ifelse(runif(n) < 0.15, round(runif(n, 0, 3), 2), 0)
      if (coin(0.3)) D[sample.int(n, 1)] <- NA
      if (coin(0.1)) D[sample.int(n, 1)] <- NaN
      if (coin(0.05)) D[sample.int(n, 1)] <- Inf
      inp$D <- D; teile <- c(teile, list(opt("dividends = D", "dividends=vek(D)", "dividends = vek(D)"))) }
    if (coin(0.6)) {
      if (coin(0.5)) { v <- pick(c(2.5, 0, -1)); teile <- c(teile, list(opt(sprintf("yield = %s", num(v)), sprintf("**{'yield': %s}", pnum(v)), sprintf("yield = %s", jnum(v))))) }
      else { yv <- round(rnorm(n, 2, 1), 3); inp$yv <- yv; teile <- c(teile, list(opt("yield = yv", "**{'yield': vek(yv)}", "yield = vek(yv)"))) }
    }
    if (coin(0.5)) { dt <- as.Date(dn, origin = "1970-01-01"); if (n > 2 && coin(0.05)) dt <- rev(dt)
      inp$dt <- dt; teile <- c(teile, list(opt("dates = dt", "dates=dt", "dates = dt"))) }
    if (coin(0.4)) teile <- c(teile, list(kw("start", pick(c(100, 1, 7.25)))))
    o <- do.call(args3, teile)
    fuzz_case(sprintf("t%05d", kk),
      r = sprintf("index_total_return(p, %s)", o$r),
      py = paste0(PY, sprintf("result = DP.index_total_return(vek(p), %s)", o$py)),
      jl = paste0(JL, sprintf("result = DP.index_total_return(vek(p); %s)", o$jl)),
      inputs = inp)
  } else {
    d$A <- kurse(n); d$z <- zinsen(n, na = FALSE)
    a <- form(n, dn, d$z, "z", list(d = d), "rv")
    o <- args3(kw("leverage", pick(c(2, 3, 0.5, 1, 0, -1, -2, 40))), opt(sprintf("rate = %s", a$r), sprintf("rate=%s", a$py), sprintf("rate = %s", a$jl)),
               kw("expense", pick(c(0, 0.6))), kw("spread", pick(c(0, 0.3, 2))), kw("start", pick(c(100, 1, 37.5))))
    fuzz_case(sprintf("l%05d", kk),
      r = sprintf("series_leverage(d, 'A', %s)", o$r),
      py = paste0(PY, sprintf("result = SE.series_leverage(d, 'A', %s)", o$py)),
      jl = paste0(JL, sprintf("result = SE.series_leverage(d, \"A\"; %s)", o$jl)),
      inputs = a$inp)
  }
}
ref_done(); ref_schreiben()

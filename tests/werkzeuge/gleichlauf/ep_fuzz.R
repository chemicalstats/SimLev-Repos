# tests/werkzeuge/gleichlauf/ep_fuzz.R – Fuzz von scenario_entropy_pooling, dessen Rechenteil (Prior, Mittel, Zeilen der
# Annahmen, duale Aufgabe mit dem Optimierer, Erfüllung, Zusammenfassung, Korrelation, effektive Anzahl) seit 1.7.0 im
# Kern liegt (core/slc_por_scen.cpp; bis 1.6.6 rechneten die Sprachen ihn je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/ep_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul ep_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   t  fertige Szenario-Tabelle (selten Matrix): 1 bis 4 Anlagen, 0 bis 2 Zustände, Zusatzspalte; 2 bis 2000 Szenarien;
#      Maßstäbe 1e-8 bis 1e6, selten 1e-160 (Warnung von cov2cor), Bindungen, Spalten ohne Schwankung; 0 bis 7 Annahmen
#      (mean, vol, prob als Text und als Funktion, cor, rank; =, <=, >=; erfüllbar und unerfüllbar, eigene Annahmen vor
#      view_cor); Prior zufällig, mit Nullen, ganzzahlig; selten eigene Annahmenlisten (NA, negative Streuung) und NA in
#      der Zusatzspalte (Abbruch des Optimierers);
#   d  Kursdaten mit date (day/week/month), Zustandsspalte, fehlende Kurse.
# Warnungen, Hinweise und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261144)
ref_bereich("ep_fuzz", alle = TRUE); ref_init("ep_fuzz")

numf <- function(v) {
  s <- sprintf("%.17g", v)
  if (!grepl("[.eEn]", s)) s <- paste0(s, ".0")
  if (s == "-0.0" || identical(1 / v, -Inf)) s <- "-0.0"
  s
}
sr <- function(v) sprintf("c(%s)", paste0("'", v, "'", collapse = ", "))
sp <- function(v) sprintf("[%s]", paste0("'", v, "'", collapse = ", "))
sj <- function(v) sprintf("[%s]", paste0("\"", v, "\"", collapse = ", "))
PY <- "import simlev\nfrom simlev import _por_scenarios as SC\n"
JL <- ""

# eine Annahme je Sprache (r, py, jl)
an <- function(typ, ...) {
  a <- list(...)
  op <- if (is.null(a$op)) "=" else a$op
  opr <- if (op == "=") "" else sprintf(", '%s'", op)
  opp <- if (op == "=") "" else sprintf(", op='%s'", op)
  opj <- if (op == "=") "" else sprintf(", \"%s\"", op)
  switch(typ,
    mean = , vol = list(r = sprintf("view_%s('%s', %s%s)", typ, a$var, numf(a$value), opr),
                        py = sprintf("SC.view_%s('%s', %s%s)", typ, a$var, numf(a$value), opp),
                        jl = sprintf("SL.view_%s(\"%s\", %s%s)", typ, a$var, numf(a$value), opj)),
    prob = list(r = sprintf("view_prob('%s', %s%s)", a$expr, numf(a$value), opr),
                py = sprintf("SC.view_prob('%s', %s%s)", a$expr, numf(a$value), opp),
                jl = sprintf("SL.view_prob(\"%s\", %s%s)", a$expr, numf(a$value), opj)),
    probf = list(r = sprintf("view_prob(function(x) %s, %s%s)", a$fr, numf(a$value), opr),
                 py = sprintf("SC.view_prob(lambda x: %s, %s%s)", a$fp, numf(a$value), opp),
                 jl = sprintf("SL.view_prob(x -> %s, %s%s)", a$fj, numf(a$value), opj)),
    cor = list(r = sprintf("view_cor('%s', '%s', %s%s)", a$v1, a$v2, numf(a$value), opr),
               py = sprintf("SC.view_cor('%s', '%s', %s%s)", a$v1, a$v2, numf(a$value), opp),
               jl = sprintf("SL.view_cor(\"%s\", \"%s\", %s%s)", a$v1, a$v2, numf(a$value), opj)),
    rank = list(r = sprintf("view_rank(%s)", sr(a$vars)), py = sprintf("SC.view_rank(%s)", sp(a$vars)),
                jl = sprintf("SL.view_rank(%s)", sj(a$vars))),
    roh = list(r = sprintf("list(type = '%s', var = '%s', value = %s, op = '%s')", a$rtyp, a$var, a$vr, op),
               py = sprintf("{'type': '%s', 'var': '%s', 'value': %s, 'op': '%s'}", a$rtyp, a$var, a$vp, op),
               jl = sprintf("SL.RList(\"type\" => \"%s\", \"var\" => \"%s\", \"value\" => %s, \"op\" => \"%s\")", a$rtyp,
                            a$var, a$vj, op)))
}

ops <- c("=", "=", "<=", ">=")
# Wahrscheinlichkeit einer Annahme nahe dem Anteil in den Daten (selten beliebig, dann oft unerfüllbar)
wert <- function(e, d) {
  f <- tryCatch(mean(eval(parse(text = e), as.list(d), globalenv())), error = function(err) NA_real_)
  if (!is.finite(f) || coin(0.05)) return(pick(probs))
  if (f == 0 || f == 1) return(f)
  round(min(0.98, max(0.02, f + runif(1, -0.1, 0.1))), 3)
}
# grobe Korrelation zweier Spalten (Länge der kürzeren, 0 ohne Schwankung)
kor <- function(x, y) { n <- min(length(x), length(y)); r <- suppressWarnings(stats::cor(x[seq_len(n)], y[seq_len(n)]))
  if (is.finite(r)) r else 0 }
probs <- c(0.05, 0.1, 0.2, 0.3, 0.5, 0.7, 0.9)

annahmen <- function(d, vars, ext) {
  m <- pick(c(0, 1, 1, 2, 2, 3, 3, 4, 6))
  out <- list()
  # eine eigene Annahme mit value = NA nie zusammen mit view_cor: R nimmt dann das Mittel der Ausgangsverteilung,
  # Python und Julia das NA (Abbruch mit einer anderen Meldung; Sprachabweichung schon in 1.6.6)
  nacor <- FALSE; hatcor <- FALSE
  for (i in seq_len(m)) {
    typ <- pick(c("mean", "mean", "vol", "prob", "prob", "probf", "cor", "cor", "rank", "roh"))
    if (typ %in% c("cor", "rank") && length(vars) < 2) typ <- "mean"
    if (typ == "roh" && !coin(0.15)) typ <- "vol"
    if (typ == "cor" && nacor) typ <- "mean"
    v <- if (!is.null(ext) && coin(0.08)) ext else pick(vars)
    x <- d[[v]]; s <- stats::sd(x, na.rm = TRUE); mu <- mean(x, na.rm = TRUE)
    if (!is.finite(s)) s <- 1
    a <- switch(typ,
      mean = an("mean", var = v, value = signif(mu + s * runif(1, -1, 1) * if (coin(0.05)) 6 else pick(c(0.02, 0.1, 0.3)), 6), op = pick(ops)),
      vol = an("vol", var = v, value = if (coin(0.03)) 0 else signif(s * if (coin(0.05)) pick(c(0.3, 4)) else pick(c(0.9, 0.97, 1.03, 1.2)), 6),
               op = pick(ops)),
      prob = {
        w <- if (length(vars) > 1) pick(setdiff(vars, v)) else v
        e <- pick(c(sprintf("%s > 0", v), sprintf("%s < 0", v), sprintf("%s > quantile(%s, %s)", v, v, pick(c(0.2, 0.5, 0.8, 0.95))),
                    sprintf("abs(%s) > sd(%s)", v, v), if (w != v) sprintf("%s > %s", v, w) else sprintf("%s >= 0", v),
                    if (w != v) sprintf("%s > 0 & %s < 0", v, w) else sprintf("%s <= 0", v)))
        an("prob", expr = e, value = wert(e, d), op = pick(ops))
      },
      probf = {
        w <- if (length(vars) > 1) pick(setdiff(vars, v)) else v
        an("probf", fr = sprintf("x$%s > 0 & x$%s < 0", v, w), fp = sprintf("(x['%s'] > 0) & (x['%s'] < 0)", v, w),
           fj = sprintf("(x[\"%s\"] .> 0) .& (x[\"%s\"] .< 0)", v, w), value = wert(sprintf("%s > 0 & %s < 0", v, w), d),
           op = pick(ops))
      },
      cor = {
        vv <- sample(vars, 2); hatcor <- TRUE
        an("cor", v1 = vv[1], v2 = vv[2], value = if (coin(0.03)) pick(c(-1, 1)) else round(max(-1, min(1, kor(d[[vv[1]]], d[[vv[2]]]) + runif(1, -0.15, 0.15))), 2),
           op = pick(ops))
      },
      rank = an("rank", vars = sample(vars, min(length(vars), pick(c(2, 2, 3))))),
      roh = if (!hatcor && coin(0.5)) { nacor <- TRUE; an("roh", rtyp = "mean", var = v, vr = "NA_real_", vp = "simlev._r.fmt.NA_REAL", vj = "SL.NA") }
            else an("roh", rtyp = "vol", var = v, vr = "-1", vp = "-1.0", vj = "-1.0"))
    out[[length(out) + 1L]] <- a
  }
  list(r = sprintf("list(%s)", paste(vapply(out, `[[`, "", "r"), collapse = ", ")),
       py = sprintf("[%s]", paste(vapply(out, `[[`, "", "py"), collapse = ", ")),
       jl = sprintf("[%s]", paste(vapply(out, `[[`, "", "jl"), collapse = ", ")))
}

tabelle <- function(nm) {
  Tn <- if (coin(0.03)) 2000 else pick(c(2, 3, 10, 60, 60, 250, 250, 600)); f <- rnorm(Tn)
  d <- data.frame(row.names = seq_len(Tn))
  for (j in seq_along(nm)) {
    x <- (runif(1, -0.8, 0.9) * f + rt(Tn, pick(c(3, 30)))) * pick(c(1, 1, 1, 1e-3, 1e-8, 100, 1e6))
    if (coin(0.02)) x <- x * 1e-160
    if (coin(0.2)) x <- round(x, 1)
    if (coin(0.05)) x <- rep(pick(c(0, 2.5)), Tn)
    d[[nm[j]]] <- x + pick(c(0, 0, 0.2, -0.1))
  }
  rownames(d) <- NULL
  d
}

kurse <- function(k, nm, fr) {
  n <- switch(fr, day = pick(c(40, 300, 900)), week = pick(c(100, 600, 1400)), month = pick(c(400, 1500, 3000)))
  d <- data.frame(date = seq.Date(as.Date("2004-01-05") + sample.int(300, 1), by = "day", length.out = n))
  f <- rnorm(n)
  for (j in seq_len(k)) d[[nm[j]]] <- round(100 * cumprod(1 + pick(c(0.005, 0.01, 0.02)) * (runif(1, -0.5, 0.9) * f + rnorm(n))), 4)
  d$infl <- round(2 + cumsum(rnorm(n, 0, 0.05)), 3)
  if (coin(0.3)) d[[pick(nm)]][sample.int(n, pick(c(1, 5, 20)))] <- NA
  rownames(d) <- NULL
  d
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- if (kk %% 7 == 0) "d" else "t"
  id <- sprintf("%s%05d", art, kk)
  k <- pick(c(1, 2, 2, 3, 3, 4))
  mat <- art == "t" && coin(0.1)
  nm <- if (mat) paste0("V", seq_len(k)) else c("a", "b", "c", "e")[seq_len(k)]
  a <- character(0); ap <- character(0); aj <- character(0)
  add <- function(r, p, j) { a <<- c(a, r); ap <<- c(ap, p); aj <<- c(aj, j) }
  ext <- NULL; pr <- NULL
  if (art == "t") {
    ns <- if (mat) 0 else pick(c(0, 0, 1, 2)); st <- c("s1", "s2")[seq_len(ns)]
    d <- tabelle(c(nm, st))
    if (!mat && coin(0.3)) { d$x <- rnorm(nrow(d)); ext <- "x"; if (coin(0.1)) d$x[1] <- NA }
    vars <- c(nm, st)
    Tn <- nrow(d)
    if (coin(0.4)) {
      pr <- switch(pick(c("u", "z", "i")), u = runif(Tn, 0, 2), z = { p <- runif(Tn); p[sample.int(Tn, Tn %/% 2)] <- 0; p[1] <- 1; p },
                   i = seq_len(Tn))
      add("prior = pr", "prior=pr", "prior = pr")
    }
    if (ns > 0) add(sprintf("states = %s", sr(st)), sprintf("states=%s", sp(st)), sprintf("states = %s", sj(st)))
    dv <- d
  } else {
    fr <- pick(c("week", "week", "day", "month")); d <- kurse(k, nm, fr)
    st <- if (coin(0.5)) "infl" else character(0); vars <- c(nm, st)
    if (length(st)) add("states = 'infl'", "states='infl'", "states = \"infl\"")
    add(sprintf("frequency = '%s'", fr), sprintf("frequency='%s'", fr), sprintf("frequency = \"%s\"", fr))
    # grobe Größen der Annahmen aus Tagesrenditen in Prozent (nur für die Zielwerte)
    dv <- lapply(stats::setNames(vars, vars), function(v) {
      x <- d[[v]]; x <- x[!is.na(x)]; if (v == "infl") x[-1] else 100 * diff(x) / x[-length(x)] * if (fr == "day") 1 else 3 })
  }
  vw <- annahmen(dv, vars, ext)
  xr <- if (mat) "unname(as.matrix(d))" else "d"
  xp <- if (mat) "d.to_numpy()" else "d"
  xj <- if (mat) sprintf("Matrix(hcat(%s))", paste(sprintf("d[\"%s\"]", nm), collapse = ", ")) else "d"
  nmv <- nm
  extra <- function(v) if (length(v)) paste0(", ", paste(v, collapse = ", ")) else ""
  inp <- list(d = d); if (!is.null(pr)) inp$pr <- pr
  fuzz_case(id,
    r = sprintf("scenario_entropy_pooling(%s, %s, %s%s)", xr, sr(nmv), vw$r, extra(a)),
    py = paste0(PY, sprintf("result = SC.scenario_entropy_pooling(%s, %s, %s%s)", xp, sp(nmv), vw$py, extra(ap))),
    jl = paste0(JL, sprintf("result = SL.scenario_entropy_pooling(%s, %s, %s%s)", xj, sj(nmv), vw$jl, sub("^, ", "; ", extra(aj)))),
    inputs = inp, conds = TRUE)
}
ref_done(); ref_schreiben()

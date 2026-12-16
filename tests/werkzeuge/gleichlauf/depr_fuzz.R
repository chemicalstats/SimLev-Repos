# tests/werkzeuge/gleichlauf/depr_fuzz.R – Fuzz der Periodenrenditen (.dep_returns) und des unbedingten Teils von
# dependence_analysis, deren Rechnungen seit 1.7.0 im Kern liegen (core/slc_gre_ret.cpp, core/slc_abh_dep.cpp; bis 1.6.6
# rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/depr_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul depr_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   r  .dep_returns direkt: 0 bis 1500 Zeilen, 1 bis 4 Anlagen, 0 bis 2 Zustände, day/week/month, Kalender mit Lücken,
#      NA und führende NA, unsortierte Zeilen (Hinweis), Attribut filled (auch ohne Spalte einer Anlage), drop_flat,
#      unzulässige Kurse und doppelte Daten (Meldungen);
#   u  dependence_analysis: 2 bis 5 Anlagen, day/week/month, Kurslücken, unsortierte Zeilen, filled, eine Anlage ganz
#      ohne Schwankung, quantiles 1 bis 4 Werte, window, selten Zustände mit Bootstrap, copulas, dcc.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261142)
ref_bereich("depr_fuzz", alle = TRUE); ref_init("depr_fuzz")

num <- function(v) { s <- sprintf("%.17g", v); s[s == "-0"] <- "-0.0"; s }
vr <- function(v) sprintf("c(%s)", paste(num(v), collapse = ", "))
vp <- function(v) sprintf("[%s]", paste(num(v), collapse = ", "))
sr <- function(v) if (length(v)) sprintf("c(%s)", paste0("'", v, "'", collapse = ", ")) else "NULL"
sp <- function(v) if (length(v)) sprintf("[%s]", paste0("'", v, "'", collapse = ", ")) else "None"
sj <- function(v) if (length(v)) sprintf("[%s]", paste0("\"", v, "\"", collapse = ", ")) else "nothing"
PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom simlev import _abh_dependence as D\n"
JL <- "D = SL.Dependence\n"

tage <- function(n) {
  st <- pick(c(1, 1, 1, 3, 7, 30))
  as.Date("1998-01-05") + sample.int(400, 1) + cumsum(sample(c(1L, seq_len(st)), n, TRUE))
}
kurs <- function(n, luecken = TRUE, schlecht = 0) {
  x <- 100 * exp(cumsum(rnorm(n, 0, pick(c(0.004, 0.01, 0.03)))))
  if (luecken && n && coin(0.4)) x[sample.int(n, min(n, pick(1:20)))] <- NA
  if (luecken && n && coin(0.2)) x[seq_len(sample.int(n, 1))] <- NA
  if (luecken && n && coin(0.1)) x[seq(sample.int(n, 1), n)] <- NA
  if (n && coin(schlecht)) x[sample.int(n, 1)] <- pick(c(0, -3, Inf, NaN))
  if (n && coin(0.05)) x[seq(sample.int(n, 1), n)] <- x[sample.int(n, 1)]
  x
}
zustand <- function(n) {
  v <- switch(pick(1:3), 2 + cumsum(rnorm(n, 0, 0.05)), rep(rep(1:2, each = pick(c(5, 40))), length.out = n), rnorm(n))
  if (n && coin(0.4)) v[seq_len(sample.int(n, 1))] <- NA
  if (n && coin(0.3)) v[sample.int(n, min(n, 5))] <- NA
  v
}
# filled als logische Matrix (Spalten: eine Teilmenge der Anlagen) und der Code dazu je Sprache
mit_filled <- function(d, nm) {
  n <- nrow(d); fs <- nm[sort(sample.int(length(nm), pick(seq_along(nm))))]
  fl <- matrix(FALSE, n, length(fs), dimnames = list(NULL, fs))
  for (a in fs) { w <- as.integer(format(d$date, "%u")); fl[, a] <- if (coin(0.5)) w >= 6 else runif(n) < 0.1 }
  list(fl = fl,
       r = "attr(d, 'filled') <- fl\n",
       py = sprintf("d.attrs['filled'] = pd.DataFrame(np.asarray(fl, dtype=bool).reshape(%d, %d), columns=%s)\n", n, length(fs), sp(fs)),
       jl = sprintf("SL.attrs(d)[\"filled\"] = SL.RFrame(%s)\n",
                    paste(sprintf("\"%s\" => Bool.(fl[:, %d])", fs, seq_along(fs)), collapse = ", ")))
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("r", "r", "r", "u", "u")[kk %% 5 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "r") {
    n <- pick(c(0, 1, 2, 8, 40, 300, 1500)); k <- pick(1:4); nz <- pick(c(0, 0, 1, 2))
    fr <- pick(c("day", "week", "month"))
    nm <- c("a1", "b2", "c3", "d4")[seq_len(k)]; zn <- c("z1", "z2")[seq_len(nz)]
    d <- data.frame(date = tage(n))
    for (a in nm) d[[a]] <- kurs(n, schlecht = 0.05)
    for (z in zn) d[[z]] <- zustand(n)
    if (n >= 2 && coin(0.03)) d$date[n] <- d$date[1]
    fl <- NULL; pre <- list(r = "", py = "", jl = "")
    if (n >= 1 && fr == "day" && coin(0.5)) { f <- mit_filled(d, nm); fl <- f$fl; pre <- f }
    if (n >= 3 && coin(0.15)) {
      o <- sample.int(n); d <- d[o, , drop = FALSE]; rownames(d) <- NULL
      if (!is.null(fl)) { fl <- fl[o, , drop = FALSE] }
    }
    df <- if (coin(0.15)) "FALSE" else "TRUE"
    inp <- list(d = d); if (!is.null(fl)) inp$fl <- fl
    fuzz_case(id,
      r = paste0(pre$r, sprintf("SimLev:::.dep_returns(d, %s, %s, '%s', drop_flat = %s)", sr(nm), sr(zn), fr, df)),
      py = paste0(PY, pre$py, sprintf("result = D._dep_returns(d, %s, %s, '%s', drop_flat=%s)", sp(nm), sp(zn), fr,
                                     if (df == "TRUE") "True" else "False")),
      jl = paste0(JL, pre$jl, sprintf("result = D._dep_returns(d, %s, %s, \"%s\"; drop_flat = %s)", sj(nm), sj(zn), fr,
                                     tolower(df))),
      inputs = inp, conds = TRUE)
  } else {
    fr <- pick(c("week", "week", "day", "month"))
    n <- switch(fr, day = pick(c(60, 200, 600)), week = pick(c(300, 700, 1400)), month = pick(c(1500, 3000)))
    k <- pick(2:5); nm <- c("aa", "bb", "cc", "dd", "ee")[seq_len(k)]
    d <- data.frame(date = seq.Date(as.Date("2005-01-03") + sample.int(300, 1), by = "day", length.out = n))
    f <- rnorm(n)
    for (a in nm) {
      x <- 100 * exp(cumsum(pick(c(0.005, 0.01, 0.02)) * (runif(1, -0.8, 0.8) * f + rnorm(n))))
      if (coin(0.2)) x[sample.int(n, pick(c(3, 30)))] <- NA
      if (coin(0.1)) x[seq_len(min(n %/% 4, pick(c(10, 100))))] <- NA
      d[[a]] <- x
    }
    flach <- coin(0.12)
    if (flach) d[[pick(nm)]] <- pick(c(100, 3.5))
    cn <- character(0)
    if (coin(0.25)) { d$st <- 2 + cumsum(rnorm(n, 0, 0.05)); cn <- "st" }
    fl <- NULL; pre <- list(r = "", py = "", jl = "")
    if (fr == "day" && coin(0.4)) { f2 <- mit_filled(d, nm); fl <- f2$fl; pre <- f2 }
    if (coin(0.1)) {
      o <- sample.int(n); d <- d[o, , drop = FALSE]; rownames(d) <- NULL
      if (!is.null(fl)) fl <- fl[o, , drop = FALSE]
    }
    a <- sprintf("frequency = '%s'", fr); ap <- sprintf("frequency='%s'", fr); aj <- sprintf("frequency = \"%s\"", fr)
    add <- function(r, p, j) { a <<- c(a, r); ap <<- c(ap, p); aj <<- c(aj, j) }
    cop <- !flach && coin(0.05) && k <= 3; dcc <- !flach && coin(0.1)
    add(sprintf("copulas = %s, dcc = %s", if (cop) "TRUE" else "FALSE", if (dcc) "TRUE" else "FALSE"),
        sprintf("copulas=%s, dcc=%s", if (cop) "True" else "False", if (dcc) "True" else "False"),
        sprintf("copulas = %s, dcc = %s", if (cop) "true" else "false", if (dcc) "true" else "false"))
    if (coin(0.6)) {
      q <- sort(sample(c(0.01, 0.025, 0.05, 0.1, 0.2, 0.33, 0.5), pick(1:4)))
      add(sprintf("quantiles = %s", vr(q)), sprintf("quantiles=%s", vp(q)), sprintf("quantiles = %s", vp(q)))
    }
    if (coin(0.3)) { w <- pick(c(2, 13, 52, 5000)); add(sprintf("window = %d", w), sprintf("window=%d", w), sprintf("window = %d", w)) }
    if (length(cn)) {
      add("conditions = 'st'", "conditions='st'", "conditions = \"st\"")
      B <- pick(c(0, 5, 9)); add(sprintf("B = %d", B), sprintf("B=%d", B), sprintf("B = %d", B))
      s <- sample.int(1000, 1); add(sprintf("seed = %d", s), sprintf("seed=%d", s), sprintf("seed = %d", s))
    } else add("B = 0", "B=0", "B = 0")
    inp <- list(d = d); if (!is.null(fl)) inp$fl <- fl
    fuzz_case(id,
      r = paste0(pre$r, sprintf("dependence_analysis(d, %s, %s)", sr(nm), paste(a, collapse = ", "))),
      py = paste0(PY, pre$py, sprintf("result = D.dependence_analysis(d, %s, %s)", sp(nm), paste(ap, collapse = ", "))),
      jl = paste0(JL, pre$jl, sprintf("result = D.dependence_analysis(d, %s; %s)", sj(nm), paste(aj, collapse = ", "))),
      inputs = inp, conds = TRUE)
  }
}
ref_done(); ref_schreiben()

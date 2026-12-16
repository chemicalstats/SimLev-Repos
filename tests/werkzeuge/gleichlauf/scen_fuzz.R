# tests/werkzeuge/gleichlauf/scen_fuzz.R – Fuzz von scenario_copula, dessen Anpassung (Kendall, Eigenwertkorrektur,
# Freiheitsgrade), Ziehung, Ränder und Zusammenfassung seit 1.7.0 im Kern liegen (core/slc_abh_scen.cpp; bis 1.6.6 rechneten
# die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/scen_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul scen_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   e  elliptischer Weg (t und gaussian) in allen Zweigen: ohne Band, ein Band, mehrere Bänder mit und ohne übrige
#      Anlagen; 1 bis 5 Anlagen; Kurstabellen (day/week/month) oder fertige Renditetabellen mit Bindungen und -0;
#      fast gleiche Reihen (Eigenwertkorrektur), Bänder am Rand (Hinweis) und am äußersten Rand (unendliches Quantil),
#      selten eine Anlage ohne Schwankung (Fehler); gemeinsame Trefferquote der Bänder hoch genug, dass die Verwerfung
#      nicht an ihre Obergrenze stößt;
#   v  Paar- bzw. Vine-Weg (families, structure) mit kleinem n: Ränder und Zusammenfassung.
# Warnungen, Hinweise und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261143)
ref_bereich("scen_fuzz", alle = TRUE); ref_init("scen_fuzz")

numf <- function(v) {
  s <- sprintf("%.17g", v)
  if (!grepl("[.eEn]", s)) s <- paste0(s, ".0")
  if (s == "-0.0" || identical(1 / v, -Inf)) s <- "-0.0"
  s
}
sr <- function(v) sprintf("c(%s)", paste0("'", v, "'", collapse = ", "))
sp <- function(v) sprintf("[%s]", paste0("'", v, "'", collapse = ", "))
sj <- function(v) sprintf("[%s]", paste0("\"", v, "\"", collapse = ", "))
PY <- "import simlev\n"
JL <- ""

# Stress-Angabe (Liste benannter Bänder) je Sprache
stress3 <- function(b) {
  nm <- names(b)
  bs <- vapply(b, function(x) sprintf("%s, %s", numf(x[1]), numf(x[2])), "")
  list(r = sprintf("list(%s)", paste(sprintf("%s = c(%s)", nm, bs), collapse = ", ")),
       py = sprintf("{%s}", paste(sprintf("'%s': [%s]", nm, bs), collapse = ", ")),
       jl = sprintf("(%s,)", paste(sprintf("%s = [%s]", nm, bs), collapse = ", ")))
}
band <- function(w) { l <- runif(1, 0, 1 - w); c(l, l + w) }

kurse <- function(k, nm, fr) {
  n <- switch(fr, day = pick(c(80, 300, 900)), week = pick(c(200, 600, 1400)), month = pick(c(1200, 3000, 5000)))
  d <- data.frame(date = seq.Date(as.Date("2003-01-06") + sample.int(300, 1), by = "day", length.out = n))
  if (coin(0.3)) d <- d[as.POSIXlt(d$date)$wday %in% 1:5, , drop = FALSE]
  f <- rnorm(nrow(d)); df <- pick(c(3, 5, 100))
  for (j in seq_len(k)) {
    rho <- runif(1, -0.7, 0.9)
    e <- rho * f + sqrt(1 - rho^2) * rt(nrow(d), df) / sqrt(df / (df - 2))
    d[[nm[j]]] <- round(100 * cumprod(1 + pick(c(0.005, 0.01, 0.02)) * e), pick(c(2, 4, 8)))
  }
  rownames(d) <- NULL
  d
}
tabelle <- function(k, nm) {
  Tn <- pick(c(30, 60, 150, 400)); f <- rnorm(Tn)
  d <- data.frame(row.names = seq_len(Tn))
  for (j in seq_len(k)) {
    x <- runif(1, -0.8, 0.9) * f + rt(Tn, pick(c(3, 30)))
    if (coin(0.3)) x <- round(x, 1)
    if (coin(0.2)) x[sample.int(Tn, pick(1:5))] <- pick(c(0, -0))
    d[[nm[j]]] <- x
  }
  rownames(d) <- NULL
  d
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- if (kk %% 10 < 8) "e" else "v"
  id <- sprintf("%s%05d", art, kk)
  k <- if (art == "e") pick(c(1, 2, 2, 3, 3, 4, 5)) else pick(c(2, 3, 4))
  nm <- c("a", "b", "c", "e", "h")[seq_len(k)]
  kurs <- coin(0.6); fr <- pick(c("week", "week", "day", "month"))
  d <- if (kurs) kurse(k, nm, fr) else tabelle(k, nm)
  if (art == "e" && k >= 2 && coin(0.15)) {            # fast gleiche Reihen: Eigenwertkorrektur
    j <- sample.int(k, 2); d[[nm[j[2]]]] <- d[[nm[j[1]]]] * (1 + pick(c(1e-9, -1e-9, 1e-6)) * rnorm(nrow(d)))
  }
  if (art == "e" && coin(0.03)) d[[pick(nm)]] <- 2.5   # Anlage ohne Schwankung
  n <- pick(c(1, 7, 50, 200, 800))
  a <- sprintf("n = %d", n); ap <- sprintf("n=%d", n); aj <- sprintf("n = %d", n)
  add <- function(r, p, j) { a <<- c(a, r); ap <<- c(ap, p); aj <<- c(aj, j) }
  if (kurs && coin(0.8)) add(sprintf("frequency = '%s'", fr), sprintf("frequency='%s'", fr), sprintf("frequency = \"%s\"", fr))
  if (art == "e") {
    fam <- pick(c("t", "t", "gaussian"))
    if (fam == "gaussian" || coin(0.3)) add(sprintf("family = '%s'", fam), sprintf("family='%s'", fam), sprintf("family = \"%s\"", fam))
    ns <- pick(c(0, 1, 1, 2, 3)); ns <- min(ns, k)
    if (ns >= 2 && coin(0.3)) ns <- k                     # alle Anlagen im Stress (ohne Rest)
    ns <- min(ns, 3)
  } else {
    vv <- pick(list(c("families = 'gaussian'", "families='gaussian'", "families = \"gaussian\""),
                    c("families = c('t', 'clayton', 'frank')", "families=['t', 'clayton', 'frank']",
                      "families = [\"t\", \"clayton\", \"frank\"]"),
                    if (k >= 3) c("structure = 'dvine'", "structure='dvine'", "structure = \"dvine\"")
                    else c("families = 'frank'", "families='frank'", "families = \"frank\"")))
    add(vv[1], vv[2], vv[3])
    n <- min(n, 300); a[1] <- sprintf("n = %d", n); ap[1] <- sprintf("n=%d", n); aj[1] <- sprintf("n = %d", n)
    ns <- min(pick(c(0, 1, 2)), k)
  }
  if (ns > 0) {
    sn <- sample(nm, ns)
    b <- lapply(seq_len(ns), function(i) {
      if (ns == 1) pick(list(band(runif(1, 0.01, 0.6)), c(0, pick(c(0.05, 1e-3))), c(pick(c(0.95, 0.999)), 1),
                             c(1 - 1e-15, 1), c(0, 1e-15), c(0, 1)))
      else pick(list(band(runif(1, 0.45, 0.9)), c(0, runif(1, 0.5, 0.9)), c(runif(1, 0.1, 0.5), 1)))
    })
    names(b) <- sn
    s <- stress3(b); add(paste("stress =", s$r), paste("stress=", s$py, sep = ""), paste("stress =", s$jl))
  }
  sd1 <- sample.int(1e6, 1)
  add(sprintf("seed = %d", sd1), sprintf("seed=%d", sd1), sprintf("seed = %d", sd1))
  fuzz_case(id,
    r = sprintf("scenario_copula(d, %s, %s)", sr(nm), paste(a, collapse = ", ")),
    py = paste0(PY, sprintf("result = simlev.scenario_copula(d, %s, %s)", sp(nm), paste(ap, collapse = ", "))),
    jl = paste0(JL, sprintf("result = SL.scenario_copula(d, %s; %s)", sj(nm), paste(aj, collapse = ", "))),
    inputs = list(d = d), conds = TRUE)
}
ref_done(); ref_schreiben()

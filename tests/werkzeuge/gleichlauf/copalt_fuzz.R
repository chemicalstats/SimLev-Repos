# tests/werkzeuge/gleichlauf/copalt_fuzz.R – Fuzz der fünf alten Copula-Familien (Gauß, t, Clayton, Gumbel, Frank mit
# Rotationen): seit 1.7.0 rechnet copula_fit sie ganz im Kern (core/slc_abh_cop.cpp, sl_cop_fit), .cop_ll und .cop_lambda
# sind Hüllen auf sl_cop_loglik und sl_cop_tail; bis 1.6.6 rechneten die Sprachen sie je für sich.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/copalt_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul copalt_fuzz; die
# Kennung trägt die Familie (a00012_gumbel_90), die alten Namen kommen reihum gleich oft vor:
#   a  copula_fit(x, y, families = <ein alter Name>) mit n 20 bis 2 500; Gauß- und t-Abhängigkeit von -0,999 bis
#      0,99999 (t-Ränder mit 2,5 bis 1 000 und unendlich vielen Freiheitsgraden, also auch nu > 500), Stichproben aus
#      allen zehn Familien (Parameter bis an den Rand 60), fast komonotone Reihen (Randhinweise), Bindungen, einzelne
#      nicht endliche Paare,
#   b  copula_fit mit Standardliste, families = "all" oder criterion = "bic" (alte und neue Familien gemischt sortiert),
#   l  list(.cop_ll(f, par, u, v), .cop_lambda(f, par)) eines alten Namens mit zufälligen gültigen Parametern bis an
#      die Bereichsränder an Pseudo-Beobachtungen oder an Punkten in [1e-10, 1 - 1e-10].
# Hinweise (c.cop_rand), Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261132)
ref_bereich("copalt_fuzz", alle = TRUE); ref_init("copalt_fuzz")

num <- function(v) sprintf("%.17g", v)
vr <- function(p) sprintf("c(%s)", paste(num(p), collapse = ", "))
vp <- function(p) sprintf("[%s]", paste(num(p), collapse = ", "))
PY <- "import simlev\nfrom simlev import _pz_abh as D\n"
JL <- "D = SL.Dependence\n"
ALT <- c("gaussian", "t", "frank", "clayton", "clayton_90", "clayton_180", "clayton_270",
         "gumbel", "gumbel_90", "gumbel_180", "gumbel_270")
ALLE <- c("gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2")
asym <- c("clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2")

# Parameter einer Familie (gültig, auch an den Rändern des Suchbereichs)
par_zufall <- function(base) {
  switch(base,
    gaussian = pick(list(runif(1, -0.999999, 0.999999), pick(c(-0.999999, 0.999999, 0, 0.5)))),
    t = c(runif(1, -0.95, 0.95), pick(c(2.01, 2.5, 4, 6, 30, 200, 500, 1e4, 1e6, runif(1, 2, 60)))),
    clayton = pick(list(exp(runif(1, log(1e-4), log(60))), pick(c(1e-4, 60, 1, 28)))),
    gumbel = pick(list(1 + exp(runif(1, log(1e-5), log(60))), pick(c(1, 1 + 1e-8, 61, 17)))),
    frank = pick(list(runif(1, -60, 60), pick(c(1e-9, -1e-9, 60, -60, 35)))),
    joe = 1 + exp(runif(1, log(1e-3), log(40))),
    galambos = exp(runif(1, log(0.05), log(40))),
    c(1 + exp(runif(1, log(1e-3), log(40))), runif(1, 0.1, 1)))
}
# Stichprobe (Ränge zählen): Gauß/t-Abhängigkeit, Ziehung aus einer Copula oder fast komonoton
stichprobe <- function(n) {
  g <- pick(1:4)
  if (g <= 2) {
    rho <- pick(c(-0.999, -0.9, -0.5, -0.1, 0, 0.1, 0.5, 0.9, 0.99, 0.999, 0.99999, runif(1, -1, 1)))
    a <- rnorm(n); b <- rho * a + sqrt(1 - rho^2) * rnorm(n)
    df <- pick(c(2.5, 4, 10, 1000, Inf))
    if (is.finite(df)) { w <- sqrt(df / rchisq(n, df)); a <- a * w; b <- b * w }
    return(list(a, b))
  }
  if (g == 3) {
    base <- pick(ALLE); nm <- paste0(base, if (base %in% asym) pick(c("", "_90", "_180", "_270")) else "")
    u <- runif(n)
    return(list(u, as.numeric(SimLev:::.cop_eval(nm, par_zufall(base), u, runif(n), 4))))
  }
  a <- rnorm(n); list(a, if (coin(0.5)) a + pick(c(1e-9, 1e-6, 1e-3)) * rnorm(n) else -a + 1e-6 * rnorm(n))
}
# Punkte in [1e-10, 1 - 1e-10] (auch genau an den Grenzen)
punkte <- function(m) {
  u <- runif(m)
  k <- sample.int(m, max(1, m %/% 8)); u[k] <- 10^-runif(length(k), 1, 10)
  k <- sample.int(m, max(1, m %/% 8)); u[k] <- 1 - 10^-runif(length(k), 1, 9.9)
  if (coin(0.3)) u[sample.int(m, 1)] <- pick(c(1e-10, 1 - 1e-10))
  u
}

ia <- 0; il <- 0
for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "b", "b", "b", "l", "l", "l", "l", "l")[kk %% 20 + 1]
  if (art == "a") {
    ia <- ia + 1; f <- ALT[(ia - 1) %% length(ALT) + 1]
    n <- pick(c(20, 21, 60, 250, 1000, 2500)); s <- stichprobe(n); x <- s[[1]]; y <- s[[2]]
    if (coin(0.2)) { d <- pick(c(1, 2)); x <- round(x, d); if (coin(0.5)) y <- round(y, d) }
    if (coin(0.1)) { x[sample.int(n, 1)] <- pick(list(NA, NaN, Inf, -Inf)); y[sample.int(n, 1)] <- pick(list(NA, Inf)) }
    fuzz_case(sprintf("a%05d_%s", kk, f),
      r = sprintf("{ o <- copula_fit(x, y, families = '%s'); list(o, attr(o, 'tau'), attr(o, 'n')) }", f),
      py = paste0(PY, sprintf("o = simlev.copula_fit(x, y, families=['%s'])\nresult = [o, o.attrs['tau'], o.attrs['n']]", f)),
      jl = paste0(JL, sprintf("o = SL.copula_fit(x, y; families = [\"%s\"])\nresult = Any[o, SL.attrs(o)[\"tau\"], SL.attrs(o)[\"n\"]]", f)),
      inputs = list(x = x, y = y), conds = TRUE)
  } else if (art == "b") {
    n <- pick(c(20, 60, 250, 1000)); s <- stichprobe(n); x <- s[[1]]; y <- s[[2]]
    if (coin(0.2)) x <- round(x, 2)
    a <- switch(pick(1:3),
      list(r = "", py = "", jl = ""),
      list(r = ", families = 'all'", py = ", families='all'", jl = "; families = \"all\""),
      list(r = ", criterion = 'bic'", py = ", criterion='bic'", jl = "; criterion = \"bic\""))
    fuzz_case(sprintf("b%05d", kk),
      r = sprintf("{ o <- copula_fit(x, y%s); list(o, attr(o, 'tau'), attr(o, 'n')) }", a$r),
      py = paste0(PY, sprintf("o = simlev.copula_fit(x, y%s)\nresult = [o, o.attrs['tau'], o.attrs['n']]", a$py)),
      jl = paste0(JL, sprintf("o = SL.copula_fit(x, y%s)\nresult = Any[o, SL.attrs(o)[\"tau\"], SL.attrs(o)[\"n\"]]", a$jl)),
      inputs = list(x = x, y = y), conds = TRUE)
  } else {
    il <- il + 1; f <- ALT[(il - 1) %% length(ALT) + 1]; base <- sub("_.*$", "", f)
    p <- par_zufall(base); m <- pick(c(2, 7, 60, 500))
    if (coin(0.5)) { s <- stichprobe(max(m, 20)); u <- SimLev:::.pobs(s[[1]]); v <- SimLev:::.pobs(s[[2]]) }
    else { u <- punkte(m); v <- punkte(m) }
    fuzz_case(sprintf("l%05d_%s", kk, f),
      r = sprintf("list(SimLev:::.cop_ll('%s', %s, u, v), SimLev:::.cop_lambda('%s', %s))", f, vr(p), f, vr(p)),
      py = paste0(PY, sprintf("result = [D._cop_ll('%s', %s, u, v), D._cop_lambda('%s', %s)]", f, vp(p), f, vp(p))),
      jl = paste0(JL, sprintf("result = Any[D._cop_ll(\"%s\", %s, u, v), D._cop_lambda(\"%s\", %s)]", f, vp(p), f, vp(p))),
      inputs = list(u = u, v = v), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/cop_fuzz.R – Zufallsfamilie cop (seit 1.6.6): bivariate Copula-Familien im Kern
# (core/slc_abh_cop.cpp) und copula_fit mit den neuen Familien; Werte als Hex (ref_tools.R), Meldungen zeichengleich.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/cop_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle als Modul cop_fuzz:
#   40 % e…  Auswertung (.cop_eval, alle sechs Arten) einer zufälligen Familie, Rotation und Stufe (auch Ränder des
#            Parameterbereichs) an zufälligen Punkten, auch 0, 1, 1e-300, 1 - 1e-16, NaN und Werte außerhalb (0, 1)
#   10 % t…  tau, tau -> Parameter, Tail-Koeffizienten, Unabhängigkeitstest
#   25 % f…  copula_fit auf einer Stichprobe aus einer zufälligen Copula (n 20 bis 1 500, Bindungen), Standardliste,
#            "all", criterion oder zufällige Namensliste
#   15 % k…  Anpassung im Kern (.cop_fit_core, Schalter 0) einer der fünf alten Familien gegen copula_fit mit dieser
#            Familie (bis 1.6.6 die Sprachfassung, seit 1.7.0 der Kern mit dem Schalter SL_COP_FIT_ZEIGEN): Ergebnis
#            list(Kern, copula_fit, gleich); gleich = TRUE heißt par1, nll und (bei t) par2 Bit für Bit gleich (Skizze CO
#            §7.3 Punkt 2; par2 der Familien mit einem Parameter: Kern NaN, copula_fit NA; t mit nu > 500 ungleich, weil
#            copula_fit an (rho, 500) bewertet)
#   10 % s…  Auswahl im Kern (.cop_select) über eine zufällige Kandidatenliste, AIC oder BIC
# Der Generator zählt am Ende, in wie vielen k-Fällen Kern und Sprache Bit für Bit gleich sind (Zeile "kern=sprache").
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): mit dem aktuellen R als Orakel (für die neuen Familien gibt es
# keine Referenz der Vorversion), Python und Julia mit vergleich.py/vergleich.jl.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261126)
ref_bereich("cop_fuzz", alle = TRUE); ref_init("cop_fuzz")

num <- function(v) sprintf("%.17g", v)
vr <- function(p) sprintf("c(%s)", paste(num(p), collapse = ", "))
vp <- function(p) sprintf("[%s]", paste(num(p), collapse = ", "))
q3 <- function(x) list(r = sprintf("c(%s)", paste0("'", x, "'", collapse = ", ")), py = sprintf("[%s]", paste0("'", x, "'", collapse = ", ")),
                       jl = sprintf("[%s]", paste0("\"", x, "\"", collapse = ", ")))
asym <- c("clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2")
par_zufall <- function(fam) {
  switch(fam,
    independence = numeric(0),
    gaussian = pick(list(runif(1, -0.99, 0.99), pick(c(-0.999999, 0.999999, 0)))),
    t = c(runif(1, -0.95, 0.95), pick(c(2.1, 3, 6, 30, 200, runif(1, 1, 50)))),
    clayton = pick(list(exp(runif(1, log(1e-4), log(60))), pick(c(1e-4, 60, 1)))),
    gumbel = pick(list(1 + exp(runif(1, log(1e-5), log(60))), pick(c(1, 1 + 1e-8, 61)))),
    frank = pick(list(runif(1, -60, 60), pick(c(1e-9, -1e-9, 60, -60)))),
    joe = pick(list(1 + exp(runif(1, log(1e-5), log(60))), pick(c(1, 1 + 1e-8, 61)))),
    galambos = pick(list(exp(runif(1, log(1e-2), log(60))), pick(c(1e-3, 60, 1)))),
    c(pick(list(1 + exp(runif(1, log(1e-5), log(60))), 1, 61)), pick(list(runif(1), 0, 1, 1e-3))))
}
fam_zufall <- function(rot_ok = TRUE) {
  f <- pick(c("independence", "gaussian", "t", "clayton", "gumbel", "frank", "joe", "joe", "galambos", "galambos",
              "tawn1", "tawn1", "tawn2", "tawn2"))
  r <- if (rot_ok && f %in% asym) pick(c("", "_90", "_180", "_270")) else ""
  list(name = paste0(f, r), base = f, par = par_zufall(f))
}
punkte <- function(m) {
  u <- runif(m)
  k <- sample.int(m, max(1, m %/% 10)); u[k] <- 10^-runif(length(k), 1, 15)
  k <- sample.int(m, max(1, m %/% 10)); u[k] <- 1 - 10^-runif(length(k), 1, 15)
  if (coin(0.3)) u[sample.int(m, 1)] <- pick(list(0, 1, 1e-300, 1 - 1e-16, NaN, -0.1, 1.5))
  u
}
zieh <- function(fam, par, n) { u <- runif(n); list(u, as.numeric(SimLev:::.cop_eval(fam, par, u, runif(n), 4))) }
alt5 <- c("gaussian", "t", "clayton", "gumbel", "frank")
nk <- 0; ngleich <- 0

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("e", "e", "e", "e", "e", "e", "e", "e", "t", "t", "f", "f", "f", "f", "f", "k", "k", "k", "s", "s")[kk %% 20 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "e") {
    F <- fam_zufall(); m <- pick(c(1, 7, 300, 3000)); u <- punkte(m); v <- punkte(m)
    w <- if (F$base %in% c("gaussian", "t")) pick(0:4) else pick(0:5)
    fuzz_case(id, r = sprintf("as.numeric(SimLev:::.cop_eval('%s', %s, u, v, %d))", F$name, vr(F$par), w),
              py = sprintf("from namensraum import namensraum\nD = namensraum('_pz_abh', '_abh_dependence')\nresult = D._cop_eval('%s', %s, u, v, %d)", F$name, vp(F$par), w),
              jl = sprintf("result = SL.Dependence._cop_eval(\"%s\", %s, u, v, %d)", F$name, vp(F$par), w),
              inputs = list(u = u, v = v))
  } else if (art == "t") {
    F <- fam_zufall(); t0 <- runif(1, -0.9, 0.9); n0 <- pick(c(20, 500, 1e5))
    fp <- if (F$base == "independence") "" else sprintf(", SimLev:::.cop_tail('%s', %s)", F$name, vr(F$par))
    fpp <- if (F$base == "independence") "" else sprintf(", D._cop_tail('%s', %s)", F$name, vp(F$par))
    fpj <- if (F$base == "independence") "" else sprintf(", D._cop_tail(\"%s\", %s)", F$name, vp(F$par))
    tp <- if (F$base == "independence") "" else sprintf(", tryCatch(SimLev:::.cop_tau_par('%s', %s, %s), error = function(e) conditionMessage(e))", F$name, num(t0), num(if (length(F$par) > 1) F$par[2] else 0))
    tpp <- if (F$base == "independence") "" else sprintf(", _tp(lambda: D._cop_tau_par('%s', %s, %s))", F$name, num(t0), num(if (length(F$par) > 1) F$par[2] else 0))
    tpj <- if (F$base == "independence") "" else sprintf(", try D._cop_tau_par(\"%s\", %s, %s) catch e; sprint(showerror, e) end", F$name, num(t0), num(if (length(F$par) > 1) F$par[2] else 0))
    fuzz_case(id, r = sprintf("list(SimLev:::.cop_tau('%s', %s)%s%s, SimLev:::.cop_indep_test(%s, %s))", F$name, vr(F$par), fp, tp, num(n0), num(t0)),
              py = sprintf("from namensraum import namensraum\nD = namensraum('_pz_abh', '_abh_dependence')\ndef _tp(f):\n    try:\n        return f()\n    except Exception as e:\n        return str(e)\nresult = [D._cop_tau('%s', %s)%s%s, D._cop_indep_test(%s, %s)]", F$name, vp(F$par), fpp, tpp, num(n0), num(t0)),
              jl = sprintf("D = SL.Dependence\nresult = Any[D._cop_tau(\"%s\", %s)%s%s, D._cop_indep_test(%s, %s)]", F$name, vp(F$par), fpj, tpj, num(n0), num(t0)),
              inputs = list())
  } else if (art == "f") {
    F <- fam_zufall(); if (F$base == "independence") F <- list(name = "joe_180", base = "joe", par = 2)
    n <- pick(c(20, 60, 300, 1500)); s <- zieh(F$name, F$par, n); x <- s[[1]]; y <- s[[2]]
    if (coin(0.25)) x <- round(x, 2)
    a <- switch(pick(1:4),
      list(r = "", py = "", jl = ""),
      list(r = ", families = 'all'", py = ", families='all'", jl = "; families = \"all\""),
      list(r = ", criterion = 'bic'", py = ", criterion='bic'", jl = "; criterion = \"bic\""),
      { nm <- unique(vapply(1:pick(1:5), function(i) fam_zufall()$name, "")); nm <- nm[nm != "independence"]
        if (!length(nm)) nm <- "tawn2_90"
        list(r = sprintf(", families = %s, criterion = '%s'", q3(nm)$r, cr <- pick(c("aic", "bic"))),
             py = sprintf(", families=%s, criterion='%s'", q3(nm)$py, cr), jl = sprintf("; families = %s, criterion = \"%s\"", q3(nm)$jl, cr)) })
    fuzz_case(id, r = sprintf("{ o <- copula_fit(x, y%s); list(o, attr(o, 'tau')) }", a$r),
              py = sprintf("import simlev\no = simlev.copula_fit(x, y%s)\nresult = [o, o.attrs['tau']]", a$py),
              jl = sprintf("o = SL.copula_fit(x, y%s)\nresult = Any[o, SL.attrs(o)[\"tau\"]]", a$jl),
              inputs = list(x = x, y = y))
  } else if (art == "k") {
    f <- pick(alt5); rot <- if (f %in% c("clayton", "gumbel")) pick(c("", "_90", "_180", "_270")) else ""; fr <- paste0(f, rot)
    F <- list(name = fr, par = par_zufall(f))
    n <- pick(c(20, 100, 700)); s <- zieh(fr, F$par, n); x <- s[[1]]; y <- s[[2]]
    if (coin(0.3)) x <- round(x, 2)
    rc <- sprintf("{ u <- SimLev:::.pobs(x); v <- SimLev:::.pobs(y); k <- SimLev:::.cop_fit_core('%s', u, v); o <- suppressMessages(copula_fit(x, y, '%s')); s <- c(o$par1, o$par2, -o$loglik); list(k, s, identical(k[c(1, 3)], s[c(1, 3)]) && (is.na(s[2]) || identical(k[2], s[2]))) }", fr, fr)
    res <- eval(parse(text = rc)); nk <- nk + 1; if (isTRUE(res[[3]])) ngleich <- ngleich + 1 else cat("kern != sprache:", id, fr, "\n")
    fuzz_case(id, r = rc,
              py = sprintf("import contextlib, io\nimport numpy as np\nimport simlev\nfrom namensraum import namensraum\nD = namensraum('_pz_abh', '_abh_dependence')\nu = D._pobs(x); v = D._pobs(y)\nk = D._cop_fit_core('%s', u, v)\nwith contextlib.redirect_stderr(io.StringIO()):\n    o = simlev.copula_fit(x, y, families=['%s'])\ns = np.array([o['par1'][0], o['par2'][0], -o['loglik'][0]])\nb = lambda a: a.view(np.uint64)\nresult = [k, s, bool(b(k[[0, 2]]).tolist() == b(s[[0, 2]]).tolist() and (np.isnan(s[1]) or b(k[1:2])[0] == b(s[1:2])[0]))]", fr, fr),
              jl = sprintf("D = SL.Dependence\nu = D._pobs(x); v = D._pobs(y)\nk = D._cop_fit_core(\"%s\", u, v)\no = redirect_stderr(devnull) do; SL.copula_fit(x, y, [\"%s\"]); end\ns = [o[\"par1\"][1], o[\"par2\"][1], -o[\"loglik\"][1]]\nb(a) = reinterpret(UInt64, a)\nresult = Any[k, s, b(k[[1, 3]]) == b(s[[1, 3]]) && (isnan(s[2]) || b(k[2]) == b(s[2]))]", fr, fr),
              inputs = list(x = x, y = y))
  } else {
    nm <- unique(vapply(1:pick(2:6), function(i) fam_zufall()$name, ""))
    F <- fam_zufall(); if (F$base == "independence") F <- list(name = "gumbel", par = 2)
    n <- pick(c(30, 400)); s <- zieh(F$name, F$par, n); u <- SimLev:::.pobs(s[[1]]); v <- SimLev:::.pobs(s[[2]]); cr <- pick(c("aic", "bic"))
    fuzz_case(id, r = sprintf("SimLev:::.cop_select(%s, u, v, '%s')", q3(nm)$r, cr),
              py = sprintf("from namensraum import namensraum\nD = namensraum('_pz_abh', '_abh_dependence')\nresult = D._cop_select(%s, u, v, '%s')", q3(nm)$py, cr),
              jl = sprintf("result = SL.Dependence._cop_select(%s, u, v, \"%s\")", q3(nm)$jl, cr),
              inputs = list(u = u, v = v))
  }
}
cat(sprintf("kern=sprache: %d von %d k-Fällen Bit für Bit gleich\n", ngleich, nk))
ref_done(); ref_schreiben()

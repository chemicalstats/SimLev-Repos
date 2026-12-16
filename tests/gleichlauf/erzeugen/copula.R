# tests/gleichlauf/erzeugen/copula.R – Bereich copula (seit 1.6.6): bivariate Copula-Familien im Kern
# (core/slc_abh_cop.cpp) und copula_fit() mit Joe, Galambos, tawn1, tawn2, criterion und families = "all".
#   Modul cop: je Fall ein Aufruf (Kennungen in erzeugen/auswahl.txt), Fehler und Hinweise als Meldungen.
#   - Auswertungen je Familie und Parameterstufe (schwach, mittel, stark, Rand) mit allen Rotationen an festen Punkten
#     (Inneres, Ränder 1e-10 und darüber hinaus, Diagonale, Ecken): Log-Dichte, h1, h2, Umkehrungen, Verteilung;
#     dazu Kendalls tau, tau -> Parameter, Tail-Koeffizienten, Unabhängigkeitstest (Skizze CO §8.3)
#   - Anpassungen im Kern je Familie (auch die fünf alten) und Auswahl nach AIC/BIC
#   - copula_fit auf festen Stichproben (n = 50, 300, 500, 2 500; tau > 0, tau < 0, tau ~ 0, Bindungen, fast komonoton)
#     mit Standardliste, criterion = "bic", families = "all" und Namen mit Rotationen; dependence_analysis mit Copulas
#   - Meldungen (Gruppe fehler): unbekannte Familie, "all" mit weiteren Namen, criterion
# Herkunft der Erwartung: R. Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript
# tests/gleichlauf/erzeugen/copula.R; Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/copula.jsonl.gz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
ref_bereich("copula")
Sys.setenv(SIMLEV_GEN_SUBSET = "1")   # klein: immer alle Fälle
ref_init("cop")

# ── Daten ───────────────────────────────────────────────────────────────────
g <- c(1e-12, 1e-10, 0.001, 0.2, 0.5, 0.77, 0.999, 1 - 1e-10, 1)
I <- list(U = rep(g, each = length(g)), V = rep(g, length(g)))
# Stichproben aus einer Copula über die Umkehrung von h2 (v = h2^-1(w | u)), gezogen mit R
zieh <- function(fam, par, n, seed) {
  set.seed(seed); u <- runif(n); w <- runif(n)
  list(u, as.numeric(SimLev:::.cop_eval(fam, par, u, w, 4)))
}
set.seed(1); n <- 500
z <- matrix(rnorm(2 * n), ncol = 2) %*% chol(matrix(c(1, .6, .6, 1), 2)); w <- sqrt(rchisq(n, 4) / 4)
I$xt <- z[, 1] / w; I$yt <- z[, 2] / w                                 # t-Abhängigkeit, tau > 0
set.seed(2); a <- rnorm(500); I$xn <- a; I$yn <- -0.5 * a + sqrt(0.75) * rnorm(500)   # tau < 0
set.seed(3); e <- rexp(300); I$xb <- round(e + rnorm(300, 0, .3), 1); I$yb <- e + rnorm(300, 0, .3)   # Bindungen
set.seed(4); I$xs <- rnorm(60); I$ys <- rnorm(60)                       # schwach (tau ~ 0)
set.seed(5); gg <- rnorm(400); I$xk <- gg; I$yk <- gg + 1e-9 * rnorm(400)   # fast komonoton (Randhinweise)
s1 <- zieh("tawn1_180", c(2.5, 0.5), 50, 6); I$x50 <- s1[[1]]; I$y50 <- s1[[2]]
s2 <- zieh("joe_180", 2.2, 2500, 7); I$xg <- s2[[1]]; I$yg <- s2[[2]]
s3 <- zieh("galambos_90", 1.2, 500, 8); I$xr <- s3[[1]]; I$yr <- s3[[2]]
I$pu <- SimLev:::.pobs(I$xt); I$pv <- SimLev:::.pobs(I$yt)
set.seed(9); n3 <- 120; I$d3 <- data.frame(date = as.Date("2020-01-03") + 7 * (0:(n3 - 1)))
f3 <- rnorm(n3); for (k in c("a", "b", "c")) I$d3[[k]] <- round(100 * cumprod(1 + 0.01 * (0.6 * f3 + 0.8 * rt(n3, 4) / sqrt(2))), 4)

# ── Code je Sprache ─────────────────────────────────────────────────────────
PY <- "import io, contextlib\nimport numpy as np\nimport simlev\nfrom namensraum import namensraum\nD = namensraum('_pz_abh', '_abh_dependence')\n"
JL <- "D = SL.Dependence\n"
# exp = TRUE (seit 1.7.1): Hinweise "experimentell" vorher wie in einer neuen Sitzung (jeder Fall zeigt den Hinweis)
fall <- function(id, r, py, jl, ein, exp = FALSE) {
  rr <- sprintf("%sm <- character(0)\nr <- withCallingHandlers(%s, message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\nlist(r, m)",
                if (exp) "SimLev:::.sl_experimentell_neu()\n" else "", r)
  rp <- sprintf("%s%sbuf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    r = %s\nresult = [r, buf.getvalue().splitlines()]", PY,
                if (exp) "simlev._pz_ipr._experimentell_neu()\n" else "", py)
  rj <- sprintf("%s%sm = mktemp() do path, io\n    global r = redirect_stderr(io) do\n        %s\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = Any[r, m]", JL,
                if (exp) "SL._experimentell_neu()\n" else "", jl)
  ref_case(id, r = rr, py = rp, jl = rj, inputs = I[ein])
}
num <- function(v) sprintf("%.17g", v)
vr <- function(p) sprintf("c(%s)", paste(num(p), collapse = ", "))
vp <- function(p) sprintf("[%s]", paste(num(p), collapse = ", "))
q3 <- function(x) list(r = sprintf("c(%s)", paste0("'", x, "'", collapse = ", ")), py = sprintf("[%s]", paste0("'", x, "'", collapse = ", ")),
                       jl = sprintf("[%s]", paste0("\"", x, "\"", collapse = ", ")))

# ── Auswertungen je Familie, Parameterstufe und Rotation ────────────────────
asym <- c("clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2")
stufen <- list(independence = list(numeric(0)), gaussian = list(0.6, -0.95), t = list(c(-0.3, 5), c(0.9, 2.5)),
               clayton = list(0.3, 2.2, 60), gumbel = list(1.0001, 3, 60), frank = list(-4, 1e-9, 30),
               joe = list(1.0001, 2.5, 30, 60), galambos = list(0.05, 1.4, 60),
               tawn1 = list(c(3, 0.4), c(60, 0.9), c(1.0001, 0.5), c(2, 0.001)), tawn2 = list(c(2, 0.7), c(20, 1)))
for (fam in names(stufen)) for (k in seq_along(stufen[[fam]])) {
  p <- stufen[[fam]][[k]]; rots <- if (fam %in% asym) c("", "_90", "_180", "_270") else ""
  whats <- if (fam %in% c("gaussian", "t")) 0:4 else 0:5
  nm <- paste0(fam, rots)
  r <- sprintf("lapply(%s, function(f) c(lapply(%s, function(w) as.numeric(SimLev:::.cop_eval(f, %s, U, V, w))), list(SimLev:::.cop_tau(f, %s), SimLev:::.cop_tail(f, %s))))",
               q3(nm)$r, vr(whats), vr(p), vr(p), vr(p))
  py <- sprintf("[[D._cop_eval(f, %s, U, V, w) for w in %s] + [D._cop_tau(f, %s), D._cop_tail(f, %s)] for f in %s]",
                vp(p), vp(whats), vp(p), vp(p), q3(nm)$py)
  jl <- sprintf("Any[vcat(Any[D._cop_eval(f, %s, U, V, w) for w in %s], Any[D._cop_tau(f, %s), D._cop_tail(f, %s)]) for f in %s]",
                vp(p), vp(whats), vp(p), vp(p), q3(nm)$jl)
  fall(sprintf("eval_%s_%d", fam, k), r, py, jl, c("U", "V"))
}

# ── tau -> Parameter, Unabhängigkeitstest ───────────────────────────────────
tp <- list(c("gaussian", 0.3, 0), c("t", -0.5, 4), c("clayton", 0.4, 0), c("gumbel", 0.6, 0), c("frank", -0.2, 0),
           c("frank", 0.01, 0), c("joe", 0.4, 0), c("joe_90", -0.7, 0), c("galambos_180", 0.3, 0), c("galambos", 0.9, 0),
           c("tawn1", 0.2, 0.5), c("tawn2_270", -0.3, 0.8))
fall("tau_par",
     sprintf("list(%s, SimLev:::.cop_indep_test(500, 0.05), SimLev:::.cop_indep_test(20, -0.4), SimLev:::.cop_indep_test(2500, 0))",
             paste(vapply(tp, function(t) sprintf("SimLev:::.cop_tau_par('%s', %s, %s)", t[1], t[2], t[3]), ""), collapse = ", ")),
     sprintf("[%s, D._cop_indep_test(500, 0.05), D._cop_indep_test(20, -0.4), D._cop_indep_test(2500, 0)]",
             paste(vapply(tp, function(t) sprintf("D._cop_tau_par('%s', %s, %s)", t[1], t[2], t[3]), ""), collapse = ", ")),
     sprintf("Any[%s, D._cop_indep_test(500, 0.05), D._cop_indep_test(20, -0.4), D._cop_indep_test(2500, 0)]",
             paste(vapply(tp, function(t) sprintf("D._cop_tau_par(\"%s\", %s, %s)", t[1], t[2], t[3]), ""), collapse = ", ")), character(0))
fall("f_tau_par", "SimLev:::.cop_tau_par('clayton', -0.2)", "D._cop_tau_par('clayton', -0.2)", "D._cop_tau_par(\"clayton\", -0.2)", character(0))

# ── Anpassung im Kern je Familie und Auswahl ────────────────────────────────
alle <- c("independence", "gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2",
          "clayton_180", "joe_180", "galambos_180", "tawn1_180", "tawn2_180", "joe_90", "tawn2_270")
fall("kern_fit", sprintf("lapply(%s, function(f) SimLev:::.cop_fit_core(f, pu, pv))", q3(alle)$r),
     sprintf("[D._cop_fit_core(f, pu, pv) for f in %s]", q3(alle)$py), sprintf("Any[D._cop_fit_core(f, pu, pv) for f in %s]", q3(alle)$jl),
     c("pu", "pv"))
for (cr in c("aic", "bic"))
  fall(paste0("kern_select_", cr), sprintf("SimLev:::.cop_select(%s, pu, pv, '%s')", q3(alle)$r, cr),
       sprintf("D._cop_select(%s, pu, pv, '%s')", q3(alle)$py, cr), sprintf("D._cop_select(%s, pu, pv, \"%s\")", q3(alle)$jl, cr),
       c("pu", "pv"))

# ── copula_fit ──────────────────────────────────────────────────────────────
cf <- function(id, x, y, a_r = "", a_py = "", a_jl = "", exp = FALSE) {
  fall(id, sprintf("{ o <- copula_fit(%s, %s%s); list(o, attr(o, 'tau'), attr(o, 'n')) }", x, y, a_r),
       sprintf("(lambda o: [o, o.attrs['tau'], o.attrs['n']])(simlev.copula_fit(%s, %s%s))", x, y, a_py),
       sprintf("(o -> Any[o, SL.attrs(o)[\"tau\"], SL.attrs(o)[\"n\"]])(SL.copula_fit(%s, %s%s))", x, y, a_jl), c(x, y), exp = exp)
}
cf("fit_t500", "xt", "yt")
cf("fit_t500_bic", "xt", "yt", ", criterion = 'bic'", ", criterion='bic'", "; criterion = \"bic\"")
cf("fit_neg500", "xn", "yn")
cf("fit_neg500_all", "xn", "yn", ", families = 'all'", ", families='all'", "; families = \"all\"")
cf("fit_bindungen", "xb", "yb")
cf("fit_schwach60", "xs", "ys", ", criterion = 'bic'", ", criterion='bic'", "; criterion = \"bic\"")
cf("fit_komonoton", "xk", "yk")
cf("fit_tawn50", "x50", "y50")
cf("fit_joe2500", "xg", "yg")
cf("fit_galambos90", "xr", "yr")
nm <- c("tawn1_90", "joe_270", "galambos", "tawn2", "gumbel_90", "joe", "t")
cf("fit_namen", "xr", "yr", sprintf(", families = %s", q3(nm)$r), sprintf(", families=%s", q3(nm)$py), sprintf("; families = %s", q3(nm)$jl),
   exp = TRUE)
cf("fit_namen_pos", "xt", "yt", ", c('tawn2_180', 'galambos_180')", ", families=['tawn2_180', 'galambos_180']", ", [\"tawn2_180\", \"galambos_180\"]",
   exp = TRUE)
# seit 1.7.1: Standard bic_aic (Unabhängigkeit nach BIC) gegen criterion = "aic", bic_aic mit eigener Liste
cf("fit_schwach60_std", "xs", "ys")
cf("fit_schwach60_aic", "xs", "ys", ", criterion = 'aic'", ", criterion='aic'", "; criterion = \"aic\"")
cf("fit_namen_bicaic", "xr", "yr", sprintf(", families = %s, criterion = 'bic_aic'", q3(nm)$r), sprintf(", families=%s, criterion='bic_aic'", q3(nm)$py),
   sprintf("; families = %s, criterion = \"bic_aic\"", q3(nm)$jl), exp = TRUE)
fall("dep_copulas", "dependence_analysis(d3, c('a', 'b', 'c'), copulas = TRUE, dcc = FALSE, B = 0)",
     "simlev.dependence_analysis(d3, ['a', 'b', 'c'], copulas=True, dcc=False, B=0)",
     "SL.dependence_analysis(d3, [\"a\", \"b\", \"c\"]; copulas = true, dcc = false, B = 0)", "d3")

# ── Meldungen (Gruppe fehler) ───────────────────────────────────────────────
cf("f_familie", "xt", "yt", ", families = c('tawn', 'joe_45', 'frank_90', 'independence')",
   ", families=['tawn', 'joe_45', 'frank_90', 'independence']", "; families = [\"tawn\", \"joe_45\", \"frank_90\", \"independence\"]")
cf("f_all", "xt", "yt", ", families = c('all', 't')", ", families=['all', 't']", "; families = [\"all\", \"t\"]")
cf("f_criterion", "xt", "yt", ", criterion = 'aicc'", ", criterion='aicc'", "; criterion = \"aicc\"")
cf("f_criterion2", "xt", "yt", ", criterion = c('bic', 'aic')", ", criterion=('bic', 'aic')", "; criterion = (\"bic\", \"aic\")")
cf("f_criterion_na", "xt", "yt", ", criterion = NA_character_", ", criterion=None", "; criterion = nothing")
# ── seit 1.6.6: Randwerte, -9, -10, -18 ─────────────
uu <- c(5e-6, 1e-6, 7e-6, 1e-10, 0.7, 1 - 1e-6, 1 - 1e-10, 0.3); vv <- c(5e-6, 1e-6, 6e-6, 1e-10, 0.7, 1 - 1e-6, 1e-10, 0.4)
rp <- list(c("clayton", 60, 1), c("clayton", 60, 2), c("clayton", 60, 5), c("clayton_180", 60, 1), c("clayton", 60, 0),
           c("gumbel", 61, 0), c("frank", 60, 5), c("joe", 2, 5), c("gumbel", 2, 1), c("clayton_90", 60, 1))
fall("bi_rand",
     sprintf("list(%s)", paste(vapply(rp, function(a) sprintf("as.numeric(SimLev:::.cop_eval('%s', %s, %s, %s, %s))", a[1], a[2], vr(uu), vr(vv), a[3]), ""), collapse = ", ")),
     sprintf("[%s]", paste(vapply(rp, function(a) sprintf("D._cop_eval('%s', [%s], %s, %s, %s)", a[1], a[2], vp(uu), vp(vv), a[3]), ""), collapse = ", ")),
     sprintf("Any[%s]", paste(vapply(rp, function(a) sprintf("D._cop_eval(\"%s\", [%s], %s, %s, %s)", a[1], a[2], vp(uu), vp(vv), a[3]), ""), collapse = ", ")),
     character(0))
cf("bi_fit_t_nu500", "xn", "yn", ", families = c('t', 'gaussian')", ", families=['t', 'gaussian']", "; families = [\"t\", \"gaussian\"]")
set.seed(1); ng <- 300; fg <- rnorm(ng); I$dg <- data.frame(date = as.Date("2020-01-03") + 7 * (0:(ng - 1)))
for (k in c("a", "b", "c")) I$dg[[k]] <- round(100 * cumprod(1 + 0.01 * (0.6 * fg + 0.8 * rnorm(ng))), 4)
fall("bi_szen_nu_rand", "scenario_copula(dg, c('a', 'b', 'c'), n = 50, seed = 1)",
     "simlev.scenario_copula(dg, ['a', 'b', 'c'], n=50, seed=1)", "SL.scenario_copula(dg, [\"a\", \"b\", \"c\"]; n = 50, seed = 1)", "dg")
# seit 1.7.1: Umkehrung der Frank-h-Funktion bei großem theta (ohne Auslöschung) und Szenarien einer Frank-Copula mit
# theta um 50 (Daten aus der Umkehrung bei theta 50, n = 400)
pf <- c(0.3, 0.99, 0.5, 0.01, 0.9, 1e-12, 1 - 1e-12, 0.7); vf <- c(0.6, 0.9, 0.5, 0.95, 0.3, 0.4, 0.2, 1e-9)
fall("bi_frank_gross",
     sprintf("lapply(c(-60, -45, 7, 30, 40, 55, 60), function(th) list(as.numeric(SimLev:::.cop_eval('frank', th, %s, %s, 3)), as.numeric(SimLev:::.cop_eval('frank', th, %s, %s, 4))))", vr(pf), vr(vf), vr(vf), vr(pf)),
     sprintf("[[D._cop_eval('frank', [th], %s, %s, 3), D._cop_eval('frank', [th], %s, %s, 4)] for th in [-60.0, -45.0, 7.0, 30.0, 40.0, 55.0, 60.0]]", vp(pf), vp(vf), vp(vf), vp(pf)),
     sprintf("Any[Any[D._cop_eval(\"frank\", [th], %s, %s, 3), D._cop_eval(\"frank\", [th], %s, %s, 4)] for th in [-60.0, -45.0, 7.0, 30.0, 40.0, 55.0, 60.0]]", vp(pf), vp(vf), vp(vf), vp(pf)),
     character(0))
set.seed(171); nf <- 400; uf <- runif(nf); vf2 <- runif(nf)
uf <- as.numeric(SimLev:::.cop_eval("frank", 50, uf, vf2, 3))
I$df <- data.frame(date = as.Date("2020-01-03") + 7 * (0:(nf - 1)), a = round(100 * cumprod(1 + 0.02 * qnorm(uf)), 6),
                   b = round(100 * cumprod(1 + 0.01 * qnorm(vf2)), 6))
fall("bi_frank_szen", "scenario_copula(df, c('a', 'b'), n = 200, families = 'frank', seed = 1)",
     "simlev.scenario_copula(df, ['a', 'b'], n=200, families='frank', seed=1)",
     "SL.scenario_copula(df, [\"a\", \"b\"]; n = 200, families = \"frank\", seed = 1)", "df")
# ── seit 1.7.0: alte Log-Likelihood und Tail-Koeffizienten je Familie und Rotation direkt, copula_fit mit n = 20 und
# Randhinweis je Familie (Erwartung mit dem Stand vor dem Umzug von copula_fit auf den Kern erzeugt) ─────────────
I$x20 <- I$xs[1:20]; I$y20 <- I$ys[1:20]
alt <- list(gaussian = 0.6, t = c(-0.4, 6), clayton = 2.2, gumbel = 1.8, frank = -3.5)
for (fam in names(alt)) {
  nm <- paste0(fam, if (fam %in% c("clayton", "gumbel")) c("", "_90", "_180", "_270") else "")
  fall(sprintf("alt_ll_%s", fam),
       sprintf("lapply(%s, function(f) list(SimLev:::.cop_ll(f, %s, pu, pv), SimLev:::.cop_lambda(f, %s)))", q3(nm)$r, vr(alt[[fam]]), vr(alt[[fam]])),
       sprintf("[[D._cop_ll(f, %s, pu, pv), D._cop_lambda(f, %s)] for f in %s]", vp(alt[[fam]]), vp(alt[[fam]]), q3(nm)$py),
       sprintf("Any[Any[D._cop_ll(f, %s, pu, pv), D._cop_lambda(f, %s)] for f in %s]", vp(alt[[fam]]), vp(alt[[fam]]), q3(nm)$jl),
       c("pu", "pv"))
}
fall("alt_ll_frank_null", "list(SimLev:::.cop_ll('frank', 1e-9, pu, pv), SimLev:::.cop_ll('clayton', 60, c(1e-12, 0.5), c(0.3, 1e-12)))",
     "[D._cop_ll('frank', [1e-9], pu, pv), D._cop_ll('clayton', [60], [1e-12, 0.5], [0.3, 1e-12])]",
     "Any[D._cop_ll(\"frank\", [1e-9], pu, pv), D._cop_ll(\"clayton\", [60], [1e-12, 0.5], [0.3, 1e-12])]", c("pu", "pv"))
cf("fit_n20", "x20", "y20")
for (fam in c("gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2", "clayton_180"))
  cf(paste0("fit_rand_", fam), "xk", "yk", sprintf(", families = '%s'", fam), sprintf(", families='%s'", fam), sprintf("; families = \"%s\"", fam))
# ── seit 1.7.0: view_vol auf einer weiteren Zahlenspalte der Szenario-Tabelle (Abweichung im Quadrat im Kern) und auf
# einer Textspalte (in allen Sprachen die Meldung c.m_sd_of) ─────────────
set.seed(12)
I$xe <- data.frame(a = round(rnorm(80, 0.2, 2), 3), b = round(rnorm(80, 0.1, 1), 3), c = round(rnorm(80, 0, 3), 3),
                   t = sample(c("x", "y"), 80, TRUE), stringsAsFactors = FALSE)
fall("szen_ep_vol_extra", "scenario_entropy_pooling(xe, c('a', 'b'), list(view_mean('c', 0.5), view_vol('c', 2.5), view_vol('a', 1.8, '<=')))",
     "simlev.scenario_entropy_pooling(xe, ['a', 'b'], [simlev.view_mean('c', 0.5), simlev.view_vol('c', 2.5), simlev.view_vol('a', 1.8, op='<=')])",
     "SL.Scenarios.scenario_entropy_pooling(xe, [\"a\", \"b\"], [SL.Scenarios.view_mean(\"c\", 0.5), SL.Scenarios.view_vol(\"c\", 2.5), SL.Scenarios.view_vol(\"a\", 1.8, \"<=\")])", "xe")
fall("szen_ep_vol_text", "scenario_entropy_pooling(xe, c('a', 'b'), list(view_vol('t', 1)))",
     "simlev.scenario_entropy_pooling(xe, ['a', 'b'], [simlev.view_vol('t', 1)])",
     "SL.Scenarios.scenario_entropy_pooling(xe, [\"a\", \"b\"], [SL.Scenarios.view_vol(\"t\", 1)])", "xe")
ref_done(); ref_schreiben()

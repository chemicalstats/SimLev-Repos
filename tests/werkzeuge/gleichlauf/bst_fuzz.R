# tests/werkzeuge/gleichlauf/bst_fuzz.R – Fuzz der Hilfsrechnungen des Bootstraps (seit 1.7.0 im Kern: core/slc_boo_bst.cpp, core/slc_ueb_bst.cpp
# und die Rechenarten boo_block_length, ent_wquantile, boo_wprob, boo_wprob_paired, ent_wmean, boo_ess; bis 1.6.6 rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/bst_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul bst_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   p  .pw_block und bootstrap_block_length: n 0 bis 800, unabhängig, AR(1), Schwankungshäufung, konstant, sehr kleine und
#      sehr große Skalen, NaN/Inf, Matrizen mit fehlenden Werten, alle Umformungen;
#   q  .wquantile: Gewichte gleich, ungleich, 0, ±0, negativ, NA/Inf, Bindungen in x, Gewicht anderer Länge;
#   s  summary() gebauter Studien: Strategien, Pfade, Gewichte, Kennzahlen mit NA/Inf/Bindungen, ganzzahlige Spalte,
#      mit und ohne Benchmark, fehlende Pfade;
#   b  bootstrap_probability gebauter Studien: Bedingungen gleicher und anderer Länge, Skalar, NA, negative Gewichte;
#   t  .fit_tail: Daten je Stufe (GPD-ML, Momente, empirisch, Standard), beide Seiten, Bindungen, NA, Länge 1;
#   e  .calculate_ess und .ess_design: alle Verfahren, Raster mit und ohne Nicht-ESS-Parameter, kleine Budgets, regime
#      mit Renditen;
#   g  .prepare_ms_info direkt: K 2 oder 3, sGARCH/gjrGARCH, AR-M, TVTP;
#   k  bootstrap() mit evt, tails und regime (klein, auch ess).
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261137)
ref_bereich("bst_fuzz", alle = TRUE); ref_init("bst_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import numpy as np\nimport simlev\nfrom namensraum import namensraum\nB = namensraum('_stu_bootstrap', '_boo_bootstrap', '_pz_boo', '_ent_bootstrap', '_sim_bootstrap')\nNA = simlev._r.fmt.NA_REAL\n"
JL <- "B = SL.Bootstrap\n"
vpy <- function(...) paste0(PY, paste0(sprintf("%s = np.atleast_1d(np.asarray(%s, dtype=np.float64))\n", c(...), c(...)), collapse = ""))
vjl <- function(...) paste0(JL, paste0(sprintf("%s = %s isa AbstractVector ? collect(Float64, %s) : [Float64(%s)]\n", c(...), c(...), c(...), c(...)), collapse = ""))
vr <- function(v) sprintf("c(%s)", paste(num(v), collapse = ", "))
vl <- function(v) sprintf("[%s]", paste(num(v), collapse = ", "))
zahl <- function(v) list(r = num(v), py = num(v), jl = num(v))
str3 <- function(s) list(r = sprintf("'%s'", s), py = sprintf("'%s'", s), jl = sprintf("\"%s\"", s))
lg3 <- function(b) list(r = if (b) "TRUE" else "FALSE", py = if (b) "True" else "False", jl = if (b) "true" else "false")
# benannte Liste in drei Schreibweisen (Werte als Zahlvektoren)
nl3 <- function(x, skalar = FALSE) {
  if (!length(x)) return(list(r = "list()", py = "{}", jl = "(;)"))
  fl <- if (skalar) num else vl
  list(r = sprintf("list(%s)", paste(sprintf("%s = %s", names(x), vapply(x, vr, "")), collapse = ", ")),
       py = sprintf("{%s}", paste(sprintf("'%s': %s", names(x), vapply(x, fl, "")), collapse = ", ")),
       jl = sprintf("(%s,)", paste(sprintf("%s = %s", names(x), vapply(x, fl, "")), collapse = ", ")))
}
na_ein <- function(x, p = 0.15, werte = list(NA, NaN, Inf, -Inf)) {
  if (length(x) && coin(p)) { k <- sample.int(length(x), max(1L, length(x) %/% 30)); x[k] <- vapply(k, function(i) pick(werte), 0) }
  x
}
reihe <- function(n) {
  if (n == 0) return(numeric(0))
  x <- switch(pick(1:5),
    rnorm(n),
    as.numeric(stats::filter(rnorm(n), pick(c(-0.9, 0.3, 0.9, 0.99)), method = "recursive")),
    rnorm(n, 0, 0.01) * rep(c(1, 4), each = pick(c(5, 40)), length.out = n),
    rep(pick(c(0, 0.01, -3)), n),
    round(rnorm(n), pick(c(0, 1))))
  x * pick(c(1, 1, 1, 1e-150, 1e150, 1e-300))
}
# Ergebnistabelle einer Studie
studie <- function(S, np_, met) {
  strat <- c("a", "b", "B", "c")[seq_len(S)]
  PT <- data.frame(strategy = rep(strat, each = np_), path = rep(seq_len(np_), S))
  PT$weight <- switch(pick(1:4), rep(1, nrow(PT)), round(runif(nrow(PT), 0.2, 3), 3),
                      round(runif(nrow(PT), 0, 2), 2) * rbinom(nrow(PT), 1, 0.8), rep(round(runif(np_, 0.5, 2), 2), S))
  for (m in met) {
    v <- if (m == "trades") as.integer(rpois(nrow(PT), 5)) else round(rnorm(nrow(PT), 0.05, 0.1), pick(c(2, 4, 8)))
    if (m != "trades") v <- na_ein(v, 0.3, list(NA, NaN, Inf))
    PT[[m]] <- v
  }
  if (np_ > 2 && coin(0.3)) PT <- PT[-sample.int(nrow(PT), max(1L, nrow(PT) %/% 6)), ]
  rownames(PT) <- NULL
  list(PT = PT, strat = strat)
}
st_code <- function(strat, bm) {
  sv <- paste0("'", strat, "'", collapse = ", "); sj <- paste0("\"", strat, "\"", collapse = ", ")
  list(r = sprintf("st <- structure(list(results = PT, strategies = c(%s), benchmark = %s, n_paths = 9L, method = 'stationary', path_length = 100L), class = 'SimLevBootstrapStudy')\n",
                   sv, if (is.null(bm)) "NULL" else sprintf("'%s'", bm)),
       py = sprintf("st = B.SimLevBootstrapStudy(results=PT, strategies=[%s], benchmark=%s, n_paths=9, method='stationary', path_length=100)\n",
                    sv, if (is.null(bm)) "None" else sprintf("'%s'", bm)),
       jl = sprintf("st = SL.RList(; class = [\"SimLevBootstrapStudy\"]); st[\"results\"] = PT; st[\"strategies\"] = [%s]; %sst[\"n_paths\"] = 9; st[\"method\"] = \"stationary\"; st[\"path_length\"] = 100\n",
                    sj, if (is.null(bm)) "" else sprintf("st[\"benchmark\"] = \"%s\"; ", bm)))
}
BEDINGUNG <- c("cagr > 0", "cagr > 0.02 & max_drawdown < 0.1", "!is.na(sharpe)", "sharpe > 0 | cagr < 0", "TRUE", "NA",
               "c(TRUE, FALSE)", "rep(c(TRUE, NA), 4)", "cagr > median(cagr, na.rm = TRUE)", "path %% 2 == 0",
               "c(TRUE, FALSE, NA)", "max_drawdown >= 0.05")
METHODEN <- c("raw", "stationary", "block", "circular", "wild", "regime", "evt", "tails", "reset", "garch", "gjr_garch",
              "ms_garch", "ms_ar_garch_m", "tvtp_ms_garch")

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("p", "p", "q", "q", "s", "s", "b", "t", "t", "e", "g", "k")[kk %% 12 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "p") {
    n <- pick(c(0, 1, 19, 20, 21, 50, 200, 800))
    if (coin(0.5)) {
      x <- na_ein(reihe(n))
      fuzz_case(id, r = "SimLev:::.pw_block(x)", py = paste0(vpy("x"), "result = B._pw_block(x)"),
                jl = paste0(vjl("x"), "result = B._pw_block(x)"), inputs = list(x = x), conds = TRUE)
    } else {
      k <- pick(1:3); n <- max(n, 1)
      X <- matrix(unlist(lapply(seq_len(k), function(j) na_ein(reihe(n), 0.3))), n, k)
      tr <- pick(c("none", "abs", "squared"))
      fuzz_case(id, r = sprintf("bootstrap_block_length(X, '%s')", tr),
                py = paste0(PY, sprintf("result = B.bootstrap_block_length(X, transform='%s')", tr)),
                jl = paste0(JL, sprintf("result = B.bootstrap_block_length(X, \"%s\")", tr)), inputs = list(X = X), conds = TRUE)
    }
  } else if (art == "q") {
    n <- pick(c(0, 1, 2, 5, 30, 200))
    x <- round(rnorm(n), pick(c(0, 1, 6)))
    w <- switch(pick(1:6), rep(pick(c(1, 0.5, 0)), n), runif(n), runif(n) * rbinom(n, 1, 0.6),
                c(-0.5, runif(max(n - 1, 0)))[seq_len(n)], rep(c(0, -0), length.out = n), round(runif(n, 0, 3)))
    x <- na_ein(x, 0.2); w <- na_ein(w, 0.1)
    if (n > 1 && coin(0.08)) w <- w[seq_len(pick(c(1, n - 1)))]
    p <- sort(sample(c(0, 0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 1, 1 / 3), pick(1:5)))
    if (coin(0.1)) p <- c(p, p[1])
    fuzz_case(id, r = "SimLev:::.wquantile(x, w, p)", py = paste0(vpy("x", "w", "p"), "result = B._wquantile(x, w, p)"),
              jl = paste0(vjl("x", "w", "p"), "result = B._wquantile(x, w, p)"), inputs = list(x = x, w = w, p = p), conds = TRUE)
  } else if (art == "s") {
    S <- pick(1:4); np_ <- pick(c(1, 3, 10, 60))
    met <- sample(c("cagr", "max_drawdown", "sharpe", "ulcer_index", "final_value", "taxes", "trades", "dd_q50"), pick(1:4))
    sd <- studie(S, np_, met)
    bm <- if (S > 1 && coin(0.7)) pick(sd$strat) else NULL
    mets <- c(met, if (coin(0.2)) "foo")
    p <- sort(sample(c(0.05, 0.1, 0.25, 0.5, 0.75, 0.9, 0.95, 0.025), pick(1:4)))
    sc <- st_code(sd$strat, bm)
    mr <- paste0("'", mets, "'", collapse = ", "); mj <- paste0("\"", mets, "\"", collapse = ", ")
    fuzz_case(id, r = paste0(sc$r, sprintf("summary(st, metrics = c(%s), probs = %s)", mr, vr(p))),
              py = paste0(PY, sc$py, sprintf("result = B.summary(st, metrics=[%s], probs=%s)", mr, vl(p))),
              jl = paste0(JL, sc$jl, sprintf("result = SL.r_summary(st; metrics = [%s], probs = %s)", mj, vl(p))),
              inputs = list(PT = sd$PT), conds = TRUE)
  } else if (art == "b") {
    S <- pick(1:3); np_ <- pick(c(1, 4, 6, 25))
    sd <- studie(S, np_, c("cagr", "max_drawdown", "sharpe"))
    if (coin(0.1)) sd$PT$weight[1] <- -2
    bc <- sample(BEDINGUNG, pick(1:4))
    nm <- paste0("a", seq_along(bc))
    sc <- st_code(sd$strat, NULL)
    fuzz_case(id, r = paste0(sc$r, sprintf("bootstrap_probability(st, %s)", paste(sprintf("%s = %s", nm, bc), collapse = ", "))),
              py = paste0(PY, sc$py, sprintf("result = B.bootstrap_probability(st, %s)", paste(sprintf("%s='%s'", nm, bc), collapse = ", "))),
              jl = paste0(JL, sc$jl, sprintf("result = B.bootstrap_probability(st; %s)",
                                             paste(sprintf("%s = \"%s\"", nm, gsub("$", "\\$", bc, fixed = TRUE)), collapse = ", "))),
              inputs = list(PT = sd$PT), conds = TRUE)
  } else if (art == "t") {
    n <- pick(c(1, 5, 30, 100, 150, 400, 800))
    x <- 1 + switch(pick(1:4), rnorm(n, 3e-4, 0.01), rt(n, pick(c(2, 3, 5))) * 0.01, rep(0.001, n), round(rnorm(n, 0, 0.01), 3))
    if (coin(0.05)) x[sample.int(n, 1)] <- NA
    pr <- pick(c(0.01, 0.05, 0.1, 0.2, 0.45)); sd_ <- pick(c("left", "right"))
    fuzz_case(id, r = sprintf("SimLev:::.fit_tail(x, %s, '%s')", num(pr), sd_),
              py = paste0(vpy("x"), sprintf("result = B._fit_tail(x, %s, '%s')", num(pr), sd_)),
              jl = paste0(vjl("x"), sprintf("result = B._fit_tail(x, %s, \"%s\")", num(pr), sd_)), inputs = list(x = x), conds = TRUE)
  } else if (art == "e") {
    if (coin(0.4)) {
      m <- pick(c(METHODEN, "foo")); n <- pick(c(1, 10, 100, 1000))
      par <- list()
      for (k in c("L", "block_length", "n_regimes", "tail_prob", "ms_n_regimes", "ms_ar_n_regimes", "tvtp_n_regimes"))
        if (coin(0.3)) par[[k]] <- switch(k, L = pick(c(1, 7.5, 20, 400)), block_length = pick(c(3, 50)), tail_prob = pick(c(0.01, 0.2, 0.6)), pick(c(2, 3)))
      info <- NULL
      if (coin(0.5)) { K <- pick(2:3); P <- matrix(runif(K * K), K); P <- P / rowSums(P); if (coin(0.2)) P[1, 1] <- 1; info <- P }
      pc <- nl3(par, skalar = TRUE)
      fuzz_case(id, r = sprintf("SimLev:::.calculate_ess(%s, '%s', %s, %s)", num(n), m, pc$r, if (is.null(info)) "NULL" else "list(trans = P)"),
                py = paste0(PY, sprintf("result = B._calculate_ess(%s, '%s', %s, %s)", num(n), m, pc$py, if (is.null(info)) "None" else "{'trans': P}")),
                jl = paste0(JL, sprintf("result = B._calculate_ess(%s, \"%s\", %s, %s)", num(n), m, pc$jl, if (is.null(info)) "nothing" else "(trans = P,)")),
                inputs = if (is.null(info)) list() else list(P = info), conds = TRUE)
    } else {
      m <- pick(c("stationary", "block", "circular", "wild", "regime", "evt", "tails", "reset", "ms_garch", "tvtp_ms_garch", "raw", "garch"))
      n_obs <- pick(c(30, 100, 1000)); budget <- pick(c(1, 2, 3, 7, 20, 100, 500))
      grid <- NULL
      if (coin(0.6)) grid <- switch(m,
        stationary = list(L = sort(sample(c(5, 10, 20, 40, 75), pick(1:4)))),
        block = , circular = list(block_length = sort(sample(c(5, 10, 20, 50), pick(1:3)))),
        wild = list(wild_type = c(0, 1, 2)),
        regime = list(n_regimes = sample(c(2, 2, 3), pick(1:3)), vol_window = sample(c(10, 20, 40), pick(1:3))),
        evt = , tails = list(tail_prob = sort(sample(c(0.01, 0.025, 0.05, 0.1), pick(1:3)))),
        reset = list(p_break = c(0.01, 0.05)),
        ms_garch = list(ms_n_regimes = c(2, 3)), tvtp_ms_garch = list(tvtp_n_regimes = c(2, 3)), NULL)
      if (!is.null(grid) && m %in% c("stationary", "evt") && coin(0.3)) grid$wild_type <- c(0, 1)
      base <- NULL
      if (m == "regime" && coin(0.5)) base <- 1 + rnorm(n_obs, 0, 0.01) * rep(c(1, 3), each = 15, length.out = n_obs)
      gc <- if (is.null(grid)) list(r = "NULL", py = "None", jl = "nothing") else nl3(grid)
      ex_r <- if (is.null(base)) "" else ", NULL, base"; ex_py <- if (is.null(base)) "" else ", None, base"; ex_jl <- if (is.null(base)) "" else ", nothing, base"
      fuzz_case(id, r = sprintf("SimLev:::.ess_design('%s', %s, %s, %s%s)", m, gc$r, num(budget), num(n_obs), ex_r),
                py = paste0(if (is.null(base)) PY else vpy("base"), sprintf("result = B._ess_design('%s', %s, %s, %s%s)", m, gc$py, num(budget), num(n_obs), ex_py)),
                jl = paste0(if (is.null(base)) JL else vjl("base"), sprintf("result = B._ess_design(\"%s\", %s, %s, %s%s)", m, gc$jl, num(budget), num(n_obs), ex_jl)),
                inputs = if (is.null(base)) list() else list(base = base), conds = TRUE)
    }
  } else if (art == "g") {
    n <- pick(c(250, 400, 700)); K <- pick(c(2, 2, 3)); mod <- pick(c("sGARCH", "gjrGARCH"))
    ar <- coin(0.6); tv <- coin(0.5)
    blk <- pick(c(20, 60, 120))
    M <- matrix(1 + rnorm(n, pick(c(0, 3e-4)), 0.01) * rep(c(1, pick(c(2, 3.5))), each = blk, length.out = n), n, 1)
    ks <- c("K", "mu", "omega", "alpha", "beta", "gamma", "phi", "lambda", "trans", "delta", "unc", "stat", "pools", "z", "regimes")
    kr <- paste0("'", ks, "'", collapse = ", "); kj <- paste0("\"", ks, "\"", collapse = ", ")
    fuzz_case(id, r = sprintf("r <- SimLev:::.prepare_ms_info(M, bootstrap_config(c(us = 'us')), 1L, %d, '%s', %s, %s); unname(r[c(%s)])",
                              K, mod, lg3(ar)$r, lg3(tv)$r, kr),
              py = paste0(PY, sprintf("r = B._prepare_ms_info(M, B.bootstrap_config({'us': 'us'}), 1, %d, '%s', %s, %s)\nresult = [r[k] for k in [%s]]",
                                      K, mod, lg3(ar)$py, lg3(tv)$py, kr)),
              jl = paste0(JL, sprintf("r = B._prepare_ms_info(M, B.bootstrap_config((us = \"us\",)), 1, %d, \"%s\", %s, %s)\nresult = Any[r[k] for k in [%s]]",
                                      K, mod, lg3(ar)$jl, lg3(tv)$jl, kj)),
              inputs = list(M = M), conds = TRUE)
  } else {
    n <- pick(c(60, 150, 400)); m <- pick(c("evt", "evt", "tails", "regime"))
    d <- data.frame(us = round(1 + rt(n, pick(c(3, 30))) * 0.01, 8))
    par <- switch(m, evt = list(tail_prob = pick(c(0.01, 0.05, 0.1)), both_tails = coin(0.5)),
                  tails = list(tail_prob = pick(c(0.02, 0.1))), regime = list(n_regimes = pick(c(2, 3)), vol_window = pick(c(10, 30))))
    a3 <- function(L) {
      vals <- vapply(names(par), function(k) { v <- par[[k]]; if (is.logical(v)) lg3(v)[[L]] else num(v) }, "")
      switch(L, r = sprintf("list(%s)", paste(sprintf("%s = %s", names(par), vals), collapse = ", ")),
             py = sprintf("{%s}", paste(sprintf("'%s': %s", names(par), vals), collapse = ", ")),
             jl = sprintf("(%s,)", paste(sprintf("%s = %s", names(par), vals), collapse = ", ")))
    }
    ess <- coin(0.25); pl <- pick(c(20, 60)); s <- sample.int(1e5, 1)
    fuzz_case(id,
      r = sprintf("b <- bootstrap(d, bootstrap_config(c(us = 'us')), '%s', n = 2, seed = %d, progress = FALSE, path_length = %d, params = %s%s)\nc(b$paths, list(b$weights))",
                  m, s, pl, a3("r"), if (ess) ", ess = TRUE" else ""),
      py = paste0(PY, sprintf("b = B.bootstrap(d, B.bootstrap_config({'us': 'us'}), method='%s', n=2, seed=%d, progress=False, path_length=%d, params=%s%s)\nresult = b['paths'] + [b['weights']]",
                              m, s, pl, a3("py"), if (ess) ", ess=True" else "")),
      jl = paste0(JL, sprintf("b = B.bootstrap(d, B.bootstrap_config((us = \"us\",)), \"%s\"; n = 2, seed = %d, progress = false, path_length = %d, params = %s%s)\nresult = vcat(b[\"paths\"], Any[b[\"weights\"]])",
                              m, s, pl, a3("jl"), if (ess) ", ess = true" else "")),
      inputs = list(d = d), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/dep_fuzz.R – Fuzz der Kennzahlen von Abhängigkeit und Szenarien, deren Rechnungen seit
# 1.7.0 im Kern liegen (core/slc_abh_dep.cpp, core/slc_por_scen.cpp, core/slc_sze_scen.cpp und die Rechenarten in den Research-Köpfen; bis 1.6.6 rechneten die Sprachen sie je für
# sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/dep_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul dep_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   t  tail_dependence (n 2 bis 3000, 1 bis 6 Werte q, Bindungen, konstante Reihe, NA/Inf) und .tail_dep_core direkt;
#   g  .dep_regimes (stetig, diskret, konstant, NA, -0, breaks, n_regimes 2 bis 6) und .dep_reg_cor (Ränge, kleine und
#      leere Regime, konstante Spalte, ohne Regime);
#   a  dependence_analysis: 2 bis 4 Anlagen, week/day, Abschnitte ohne Kursänderung, window, 0 bis 2 Zustände (stetig,
#      diskret, selten), breaks, n_regimes, B 0 bis 19, block, seed (auch NULL mit Zustand danach), selten copulas/dcc;
#   v  dependence_validate: Pfade aus bootstrap(), agg, q, max_paths, konstante Spalte, zu wenige Blöcke;
#   s  scenario_risk auf Szenarien von scenario_entropy_pooling (mit Sicht), Gewichte, alpha, NaN-Szenario;
#   k  scenario_crisis: 1 bis 3 Anlagen, führende NA, Gewicht 0 und negativ, eigene Krisen, rebalance;
#   c  tail_covar: 1 bis 3 Anlagen, 0 bis 2 Zustände, q, week/day, Anlage ohne Schwankung;
#   d  dependence_dcc: 2 bis 4 Reihen, auch konstant oder linear abhängig.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261141)
ref_bereich("dep_fuzz", alle = TRUE); ref_init("dep_fuzz")

num <- function(v) { s <- sprintf("%.17g", v); s[s == "-0"] <- "-0.0"; s }
vr <- function(v) sprintf("c(%s)", paste(num(v), collapse = ", "))
vp <- function(v) sprintf("[%s]", paste(sub("Inf", "float('inf')", num(v), fixed = TRUE), collapse = ", "))
vj <- function(v) sprintf("[%s]", paste(num(v), collapse = ", "))
sr <- function(v) sprintf("c(%s)", paste0("'", v, "'", collapse = ", "))
sp <- function(v) sprintf("[%s]", paste0("'", v, "'", collapse = ", "))
sj <- function(v) sprintf("[%s]", paste0("\"", v, "\"", collapse = ", "))
PY <- paste0("import numpy as np\nimport pandas as pd\nimport simlev\nfrom namensraum import namensraum\nD = namensraum('_abh_dependence', '_pz_abh')\n",
             "from namensraum import namensraum\nSC = namensraum('_por_scenarios', '_sze_scenarios')\nfrom simlev import _boo_bootstrap as BS\n")
JL <- "D = SL.Dependence\nSC = SL.Scenarios\nBS = SL.Bootstrap\n"
RG_R <- "rg <- function(...) { r <- SimLev:::.dep_regimes(...); list(regime = as.character(r$regime), levels = levels(r$regime), breaks = r$breaks) }\n"
RG_P <- "def rg(*a):\n    code, lab, br = D._dep_regimes(*a)\n    return {'regime': [lab[c - 1] if c > 0 else None for c in code], 'levels': lab, 'breaks': br}\n"
RG_J <- "function rg(a...)\n    code, lab, br = D._dep_regimes(a...)\n    SL.RList(\"regime\" => Union{Missing,String}[c > 0 ? lab[c] : missing for c in code], \"levels\" => lab, \"breaks\" => br)\nend\n"

reihe <- function(n) {
  v <- switch(pick(1:5), rnorm(n), round(rnorm(n), 1), sample(c(-1, 0, 1, 2), n, TRUE), rep(pick(c(0, 1, -2)), n),
              c(rnorm(n - 1), 20)[sample.int(n)])
  v
}
kurse <- function(n, k, flach = 0.2) {
  f <- rnorm(n)
  P <- sapply(seq_len(k), function(j) 100 * exp(cumsum(pick(c(0.004, 0.01, 0.02)) * (runif(1, -0.8, 0.8) * f + rnorm(n)))))
  if (!is.matrix(P)) P <- matrix(P, ncol = k)
  if (coin(flach)) { j <- pick(seq_len(k)); a <- sample.int(max(1, n %/% 2), 1); b <- min(n, a + pick(c(20, 80, 200)))
    P[a:b, j] <- P[a, j] }
  P
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("t", "t", "t", "g", "g", "g", "a", "a", "a", "a", "v", "v", "s", "s", "s", "k", "k", "k", "c", "d")[kk %% 20 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "t") {
    n <- pick(c(2, 5, 12, 50, 300, 3000))
    x <- reihe(n); y <- if (coin(0.5)) 0.6 * x + 0.8 * reihe(n) else reihe(n)
    if (coin(0.15)) x[sample.int(n, 1)] <- pick(c(NA, Inf, -Inf, NaN))
    q <- sort(sample(c(0.001, 0.01, 0.025, 0.05, 0.1, 0.2, 0.4, 0.5, 0.9), pick(1:6)))
    if (coin(0.25) && all(is.finite(x)) && all(is.finite(y))) {
      p <- q[1]
      fuzz_case(id,
        r = sprintf("SimLev:::.tail_dep_core(x, y, rank(x), rank(y), length(x), %s)", num(p)),
        py = paste0(PY, sprintf("result = list(D._tail_dep_core(x, y, D._rank_avg(x), D._rank_avg(y), len(x), %s))", num(p))),
        jl = paste0(JL, sprintf("rk(v) = D._rank_avg(v)\nresult = collect(D._tail_dep_core(x, y, rk(x), rk(y), length(x), %s))", num(p))),
        inputs = list(x = x, y = y), conds = TRUE)
    } else {
      fuzz_case(id, r = sprintf("tail_dependence(x, y, q = %s)", vr(q)),
        py = paste0(PY, sprintf("result = D.tail_dependence(x, y, q=%s)", vp(q))),
        jl = paste0(JL, sprintf("result = D.tail_dependence(x, y, %s)", vj(q))),
        inputs = list(x = x, y = y), conds = TRUE)
    }
  } else if (art == "g") {
    if (coin(0.5)) {
      n <- pick(c(5, 30, 200, 1000))
      cv <- switch(pick(1:6), rnorm(n), sample(1:2, n, TRUE), c(rep(0, n - n %/% 4), seq_len(n %/% 4)), rep(3, n),
                   sample(c(-0, 0, 1), n, TRUE), round(runif(n, 0, 3)))
      if (coin(0.2)) cv[sample.int(n, max(1, n %/% 10))] <- NA
      k <- pick(2:6)
      if (coin(0.3)) {
        b <- sort(unique(c(pick(c(-Inf, min(cv, na.rm = TRUE))), quantile(cv, runif(pick(1:3)), na.rm = TRUE, names = FALSE), pick(c(Inf, 1e3)))))
        if (length(b) < 2) b <- c(-Inf, Inf)
        fuzz_case(id, r = paste0(RG_R, sprintf("rg(cv, %s)", vr(b))), py = paste0(PY, RG_P, sprintf("result = rg(cv, np.array(%s))", vp(b))),
                  jl = paste0(JL, RG_J, sprintf("result = rg(cv, %s)", vj(b))), inputs = list(cv = cv), conds = TRUE)
      } else {
        fuzz_case(id, r = paste0(RG_R, sprintf("rg(cv, NULL, %dL)", k)), py = paste0(PY, RG_P, sprintf("result = rg(cv, None, %d)", k)),
                  jl = paste0(JL, RG_J, sprintf("result = rg(cv, nothing, %d)", k)), inputs = list(cv = cv), conds = TRUE)
      }
    } else {
      n <- pick(c(15, 40, 100, 400)); d <- pick(2:4); nl <- pick(1:4)
      X <- matrix(rnorm(n * d), n)
      if (coin(0.3)) X[, 2] <- round(X[, 2])
      reg <- sample(0:nl, n, TRUE, prob = c(pick(c(0, 0, 0.1)), runif(nl)))
      if (coin(0.3)) X[reg == 1, 1] <- 2
      pr <- t(utils::combn(d, 2)); sel <- sort(sample.int(nrow(pr), pick(seq_len(nrow(pr)))))
      rk <- coin(0.5)
      fuzz_case(id,
        r = sprintf("pr <- t(utils::combn(%d, 2))[%s, , drop = FALSE]; unname(SimLev:::.dep_reg_cor(X, reg, seq_len(%d), pr, rank = %s))",
                    d, vr(sel), nl, if (rk) "TRUE" else "FALSE"),
        py = paste0(PY, sprintf("pr = [(i, j) for i in range(%d) for j in range(i + 1, %d)]\npr = [pr[k - 1] for k in %s]\nresult = D._dep_reg_cor(np.asarray(X, dtype=float), np.asarray(reg, dtype=np.int64), %d, pr, rank=%s)",
                                d, d, vp(sel), nl, if (rk) "True" else "False")),
        jl = paste0(JL, sprintf("pr = [(i, j) for i in 1:%d for j in (i+1):%d]\npr = pr[Int.(%s)]\nresult = D._dep_reg_cor(X, Int.(reg), %d, pr; rank = %s)",
                                d, d, vp(sel), nl, if (rk) "true" else "false")),
        inputs = list(X = X, reg = as.integer(reg)), conds = TRUE)
    }
  } else if (art == "a") {
    fr <- pick(c("week", "week", "day"))
    n <- if (fr == "day") pick(c(60, 150, 400)) else pick(c(300, 500, 900))
    k <- pick(2:4)
    dt <- seq.Date(as.Date("2012-01-01") + sample.int(500, 1), by = "day", length.out = n)
    P <- kurse(n, k)
    nm <- c("aa", "bb", "cc", "dd")[seq_len(k)]
    d <- data.frame(date = dt); for (j in seq_len(k)) d[[nm[j]]] <- P[, j]
    cn <- character(0)
    if (coin(0.6)) {
      cand <- c("st", "ds", "sel")
      d$st <- 2 + cumsum(rnorm(n, 0, 0.05)); d$ds <- rep(rep(1:2, each = pick(c(20, 60))), length.out = n)
      d$sel <- rep(c(1, 2), c(n - pick(c(5, 15, 40)), 0) + c(0, pick(c(5, 15, 40))))[seq_len(n)]
      cn <- sample(cand, pick(1:2))
    }
    a <- c(sprintf("frequency = '%s'", fr)); ap <- c(sprintf("frequency='%s'", fr)); aj <- c(sprintf("frequency = \"%s\"", fr))
    add <- function(r, p, j) { a <<- c(a, r); ap <<- c(ap, p); aj <<- c(aj, j) }
    cop <- coin(0.05) && k <= 3; dcc <- coin(0.15)
    add(sprintf("copulas = %s, dcc = %s", if (cop) "TRUE" else "FALSE", if (dcc) "TRUE" else "FALSE"),
        sprintf("copulas=%s, dcc=%s", if (cop) "True" else "False", if (dcc) "True" else "False"),
        sprintf("copulas = %s, dcc = %s", if (cop) "true" else "false", if (dcc) "true" else "false"))
    if (coin(0.5)) { w <- pick(c(1, 3, 5, 10, 40, 1000)); add(sprintf("window = %d", w), sprintf("window=%d", w), sprintf("window = %d", w)) }
    useed <- NULL
    if (length(cn)) {
      add(sprintf("conditions = %s", sr(cn)), sprintf("conditions=%s", sp(cn)), sprintf("conditions = %s", sj(cn)))
      if (coin(0.4)) { nr <- pick(2:4); add(sprintf("n_regimes = %d", nr), sprintf("n_regimes=%d", nr), sprintf("n_regimes = %d", nr)) }
      if ("st" %in% cn && coin(0.3)) {
        b <- sort(c(1.5, 2, 2.5)[seq_len(pick(2:3))]); if (coin(0.5)) b <- c(-Inf, b, Inf)
        add(sprintf("breaks = list(st = %s)", vr(b)), sprintf("breaks={'st': %s}", vp(b)), sprintf("breaks = Dict(\"st\" => %s)", vj(b)))
      }
      B <- pick(c(0, 5, 9, 19)); add(sprintf("B = %d", B), sprintf("B=%d", B), sprintf("B = %d", B))
      if (coin(0.3)) { bl <- pick(c(1, 3, 7.5)); add(sprintf("block = %s", num(bl)), sprintf("block=%s", num(bl)), sprintf("block = %s", num(bl))) }
      if (coin(0.4)) add("tail_q = 0.2", "tail_q=0.2", "tail_q = 0.2")
      if (coin(0.8)) { s <- sample.int(1000, 1); add(sprintf("seed = %d", s), sprintf("seed=%d", s), sprintf("seed = %d", s)) }
      else useed <- sample.int(1000, 1)
    } else add("B = 0", "B=0", "B = 0")
    if (coin(0.3)) { q <- sort(sample(c(0.02, 0.05, 0.1, 0.25), pick(1:2))); add(sprintf("quantiles = %s", vr(q)), sprintf("quantiles=%s", vp(q)), sprintf("quantiles = %s", vp(q))) }
    rr <- sprintf("dependence_analysis(d, %s, %s)", sr(nm), paste(a, collapse = ", "))
    pp <- sprintf("D.dependence_analysis(d, %s, %s)", sp(nm), paste(ap, collapse = ", "))
    jj <- sprintf("D.dependence_analysis(d, %s; %s)", sj(nm), paste(aj, collapse = ", "))
    if (!is.null(useed)) {
      rr <- sprintf("simlev_seed(%d); x <- %s; list(x, SimLev:::.sl_runif(1))", useed, rr)
      pp <- sprintf("simlev.simlev_seed(%d); x = %s; result = [x, simlev._pz_gzu.runif(1)]", useed, pp)
      jj <- sprintf("SL.simlev_seed(%d); x = %s; result = Any[x, SL.SLib.runif(1)]", useed, jj)
    } else { pp <- paste0("result = ", pp); jj <- paste0("result = ", jj) }
    fuzz_case(id, r = rr, py = paste0(PY, pp), jl = paste0(JL, jj), inputs = list(d = d), conds = TRUE)
  } else if (art == "v") {
    n <- pick(c(200, 400, 700)); k <- pick(2:3); nm <- c("a", "b", "c")[seq_len(k)]
    f <- rnorm(n)
    h <- as.data.frame(sapply(seq_len(k), function(j) exp(pick(c(0.005, 0.01)) * (runif(1, -0.9, 0.9) * f + rnorm(n)))))
    names(h) <- nm
    if (coin(0.2)) h[[pick(nm)]] <- 1
    np <- pick(c(1, 2, 4, 6)); L <- pick(c(1, 5, 20))
    agg <- pick(c(1, 2, 5, 10, 20, 40)); q <- pick(c(0.05, 0.1, 0.2)); mp <- pick(c("1", "2", "200", "Inf"))
    cfg <- paste0(nm, " = '", nm, "'", collapse = ", ")
    cfp <- paste0("'", nm, "': '", nm, "'", collapse = ", ")
    cfj <- paste0("\"", nm, "\" => \"", nm, "\"", collapse = ", ")
    fuzz_case(id,
      r = sprintf("b <- bootstrap(h, bootstrap_config(c(%s)), 'stationary', n = %d, params = list(L = %d), seed = %d, progress = FALSE); dependence_validate(b, h, agg = %d, q = %s, max_paths = %s)",
                  cfg, np, L, kk, agg, num(q), mp),
      py = paste0(PY, sprintf("b = BS.bootstrap(h, BS.bootstrap_config({%s}), method='stationary', n=%d, params={'L': %d}, seed=%d, progress=False)\nresult = D.dependence_validate(b, h, agg=%d, q=%s, max_paths=%s)",
                              cfp, np, L, kk, agg, num(q), if (mp == "Inf") "np.inf" else mp)),
      jl = paste0(JL, sprintf("b = BS.bootstrap(h, BS.bootstrap_config(SL.named(%s)); method = \"stationary\", n = %d, params = Dict(\"L\" => %d), seed = %d, progress = false)\nresult = D.dependence_validate(b, h; agg = %d, q = %s, max_paths = %s)",
                              cfj, np, L, kk, agg, num(q), mp)),
      inputs = list(h = h), conds = TRUE)
  } else if (art == "s") {
    n <- pick(c(20, 100, 500)); X <- data.frame(a = rnorm(n, 0.1, 2), b = rnorm(n, 0, 1), c = round(rnorm(n), 1))
    vw <- pick(c("list()", "list(view_mean('a', -0.3))", "list(view_vol('b', 1.2))"))
    vwp <- switch(vw, "list()" = "[]", "list(view_mean('a', -0.3))" = "[SC.view_mean('a', -0.3)]", "[SC.view_vol('b', 1.2)]")
    vwj <- switch(vw, "list()" = "[]", "list(view_mean('a', -0.3))" = "[SC.view_mean(\"a\", -0.3)]", "[SC.view_vol(\"b\", 1.2)]")
    an <- sample(c("a", "b", "c"), pick(1:3)); w <- round(runif(length(an), -0.5, 1.5), 2)
    al <- pick(c(0.01, 0.05, 0.1, 0.25, 0.5, 0.99))
    nan <- coin(0.1); kn <- sample.int(n, 1)
    wr <- paste0(an, " = ", num(w), collapse = ", "); wp <- paste0("'", an, "': ", num(w), collapse = ", "); wj <- paste0("\"", an, "\" => ", num(w), collapse = ", ")
    fuzz_case(id,
      r = sprintf("e <- scenario_entropy_pooling(X, c('a', 'b', 'c'), %s); %sscenario_risk(e, c(%s), alpha = %s)", vw,
                  if (nan) sprintf("e$scenarios$a[%d] <- NaN; ", kn) else "", wr, num(al)),
      py = paste0(PY, sprintf("e = SC.scenario_entropy_pooling(X, ['a', 'b', 'c'], %s)\n%sresult = SC.scenario_risk(e, {%s}, alpha=%s)", vwp,
                              if (nan) sprintf("e['scenarios'] = e['scenarios'].copy(); e['scenarios'].loc[%d, 'a'] = np.nan\n", kn - 1) else "", wp, num(al))),
      jl = paste0(JL, sprintf("e = SC.scenario_entropy_pooling(X, [\"a\", \"b\", \"c\"], %s)\n%sresult = SC.scenario_risk(e, SL.named(%s); alpha = %s)", vwj,
                              if (nan) sprintf("e[\"scenarios\"][\"a\"] = copy(e[\"scenarios\"][\"a\"]); e[\"scenarios\"][\"a\"][%d] = NaN\n", kn) else "", wj, num(al))),
      inputs = list(X = X), conds = TRUE)
  } else if (art == "k") {
    n <- pick(c(300, 800, 2000)); k <- pick(1:3); nm <- c("x", "y", "z")[seq_len(k)]
    dt <- seq.Date(as.Date("2005-01-01") + sample.int(300, 1), by = "day", length.out = n)
    if (coin(0.3)) dt <- dt[as.integer(format(dt, "%u")) < 6]
    n <- length(dt)
    P <- kurse(n, k, 0.1)
    d <- data.frame(date = dt); for (j in seq_len(k)) d[[nm[j]]] <- P[, j]
    if (coin(0.3)) d[[pick(nm)]][seq_len(pick(c(5, 40, 200)))] <- NA
    if (coin(0.1)) d[[pick(nm)]][sample.int(n, 3)] <- NA
    w <- round(runif(k, -0.3, 1), 2); if (coin(0.2)) w[1] <- 0; if (sum(w) <= 0) w[1] <- w[1] + 1 - sum(w)
    nc <- pick(1:4)
    st <- dt[1] + sort(sample.int(as.integer(dt[n] - dt[1]) + 60, nc)) - 30
    en <- st + pick(c(1, 10, 60, 300))
    kr <- data.frame(crisis = paste0("K", seq_len(nc)), start = st, end = en)
    rb <- coin(0.4)
    wr <- paste0(nm, " = ", num(w), collapse = ", "); wp <- paste0("'", nm, "': ", num(w), collapse = ", "); wj <- paste0(nm, " = ", num(w), collapse = ", ")
    fuzz_case(id,
      r = sprintf("scenario_crisis(d, c(%s), kr, rebalance = %s)", wr, if (rb) "TRUE" else "FALSE"),
      py = paste0(PY, sprintf("result = SC.scenario_crisis(d, {%s}, crises=kr, rebalance=%s)", wp, if (rb) "True" else "False")),
      jl = paste0(JL, sprintf("result = SC.scenario_crisis(d, (%s,), kr; rebalance = %s)", wj, if (rb) "true" else "false")),
      inputs = list(d = d, kr = kr), conds = TRUE)
  } else if (art == "c") {
    fr <- pick(c("week", "day")); n <- if (fr == "day") pick(c(80, 300)) else pick(c(400, 900))
    k <- pick(1:3); nm <- c("u", "v", "w")[seq_len(k)]
    dt <- seq.Date(as.Date("2013-01-01"), by = "day", length.out = n)
    P <- kurse(n, k, 0.05)
    d <- data.frame(date = dt); for (j in seq_len(k)) d[[nm[j]]] <- P[, j]
    d$sys <- drop(P %*% runif(k)) * (1 + 0.001 * rnorm(n))
    if (coin(0.1)) d[[pick(nm)]] <- 7
    stn <- character(0)
    if (coin(0.6)) { d$m1 <- 2 + cumsum(rnorm(n, 0, 0.05)); d$m2 <- rep(1:2, length.out = n) * 1.0; stn <- sample(c("m1", "m2"), pick(1:2)) }
    q <- pick(c(0.05, 0.1, 0.25, 0.5))
    sa <- if (length(stn)) sprintf(", state = %s", sr(stn)) else ""; sap <- if (length(stn)) sprintf(", state=%s", sp(stn)) else ""
    saj <- if (length(stn)) sprintf(", state = %s", sj(stn)) else ""
    fuzz_case(id,
      r = sprintf("tail_covar(d, 'sys', %s%s, q = %s, frequency = '%s')", sr(nm), sa, num(q), fr),
      py = paste0(PY, sprintf("result = D.tail_covar(d, 'sys', %s%s, q=%s, frequency='%s')", sp(nm), sap, num(q), fr)),
      jl = paste0(JL, sprintf("result = D.tail_covar(d, \"sys\", %s; q = %s, frequency = \"%s\"%s)", sj(nm), num(q), fr, saj)),
      inputs = list(d = d), conds = TRUE)
  } else {
    Tn <- pick(c(100, 200, 400)); k <- pick(2:4)
    R <- matrix(rnorm(Tn * k), Tn) %*% chol(diag(k) * 0.6 + 0.4)
    R <- R * pick(c(0.01, 1))
    v <- pick(1:6)
    if (v == 1) R[, k] <- 0
    if (v == 2) R[, k] <- R[, 1] + R[, 2 %% k + 1] * (k > 2)
    fuzz_case(id, r = "dependence_dcc(R)", py = paste0(PY, "result = D.dependence_dcc(R)"), jl = paste0(JL, "result = D.dependence_dcc(R)"),
              inputs = list(R = R), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

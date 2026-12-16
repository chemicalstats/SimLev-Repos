# tests/werkzeuge/gleichlauf/ps_fuzz.R – Fuzz der Parametersuche (seit 1.7.0 im Kern: core/slc_ueb_ps.cpp und die Rechenart
# ueb_param_plateau in core/slk_ueb_research.h; bis 1.6.6 rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/ps_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul ps_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   l  .ps_levels: step, log, linear, integer, gleiche Grenzen, 1 bis 2000 Stufen, Spannen bis 1e308, ±0;
#   m  .ps_map: u an den Rändern, diskrete Listen (Zahl, Text, logisch), Bereiche mit log und integer;
#   d  .ps_design: grid, random und lhs mit und ohne verwerfende Nebenbedingung, danach der Zustand (.sl_runif(1));
#   g  .ps_neighbours und param_plateau auf Rastern: 1 bis 4 Dimensionen, radius 0 bis 3 und groß (Zellen- und
#      paarweiser Weg), fehlende Stufen, doppelte Zeilen, Kennzahlen mit NA, NaN, Inf und ±0;
#   k  .ps_neighbours und param_plateau bei Zufallssuche: Bindungen, doppelte Punkte, Text- und logische Parameter, NA,
#      k von 1 bis über n;
#   p  param_plateau mit Zielgröße (maximize TRUE/FALSE) und anderen Kennzahlen (Richtung), ganzzahliger Spalte id;
#   s  summary() mit Gleichstand im Plateau und lauter NA.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261145)
ref_bereich("ps_fuzz", alle = TRUE); ref_init("ps_fuzz")

num <- function(v) sprintf("%.17g", v)
# Zahl als double-Schreibweise für Python und Julia (-0 bleibt -0.0)
numf <- function(v) { s <- num(v); ifelse(grepl("^-?[0-9]+$", s), paste0(s, ".0"), s) }
PY <- "import numpy as np\nimport pandas as pd\nimport simlev\nfrom namensraum import namensraum\nPS = namensraum('_ueb_param_search', '_sim_param_search')\n"
JL <- "PS = SL.ParamSearch\n"
vpy <- function(...) paste0(PY, paste0(sprintf("%s = np.atleast_1d(np.asarray(%s, dtype=np.float64))\n", c(...), c(...)), collapse = ""))
vjl <- function(...) paste0(JL, paste0(sprintf("%s = %s isa AbstractVector ? collect(Float64, %s) : [Float64(%s)]\n", c(...), c(...), c(...), c(...)), collapse = ""))
lg <- function(b, l) if (l == "r") (if (b) "TRUE" else "FALSE") else if (l == "py") (if (b) "True" else "False") else (if (b) "true" else "false")

# Dimension des Suchraums in drei Schreibweisen: list(art = "num"/"chr"/"lgl"/"rng", v = Werte bzw. Bereich)
dim_code <- function(d, l) {
  if (d$art == "rng") {
    a <- c(if (!is.null(d$step)) sprintf("step = %s", num(d$step)) else sprintf("n = %d", d$n),
           if (d$integer) sprintf("integer = %s", lg(TRUE, l)), if (d$log) sprintf("log = %s", lg(TRUE, l)))
    if (l == "py") a <- sub(" = ", "=", a)
    return(switch(l, r = sprintf("param_range(%s, %s, %s)", num(d$lo), num(d$hi), paste(a, collapse = ", ")),
                  py = sprintf("PS.param_range(%s, %s, %s)", numf(d$lo), numf(d$hi), paste(a, collapse = ", ")),
                  jl = sprintf("PS.param_range(%s, %s; %s)", numf(d$lo), numf(d$hi), paste(a, collapse = ", "))))
  }
  if (d$art == "num") return(switch(l, r = sprintf("c(%s)", paste(num(d$v), collapse = ", ")),
                                    sprintf("[%s]", paste(numf(d$v), collapse = ", "))))
  if (d$art == "lgl") return(switch(l, r = sprintf("c(%s)", paste(vapply(d$v, lg, "", l = "r"), collapse = ", ")),
                                    sprintf("[%s]", paste(vapply(d$v, lg, "", l = l), collapse = ", "))))
  q <- if (l == "jl") "\"" else "'"
  switch(l, r = sprintf("c(%s)", paste0("'", d$v, "'", collapse = ", ")), sprintf("[%s]", paste0(q, d$v, q, collapse = ", ")))
}
space_code <- function(dims, l) {
  a <- vapply(names(dims), function(k) sprintf(if (l == "py") "%s=%s" else "%s = %s", k, dim_code(dims[[k]], l)), "")
  sprintf(if (l == "r") "param_space(%s)" else "PS.param_space(%s)", paste(a, collapse = ", "))
}
zufall_bereich <- function(stufen = FALSE) {
  lg_ <- coin(0.3)
  lo <- if (lg_) pick(c(1e-3, 0.5, 1, 3, 10)) else pick(c(0, -1, -2.5, 0.1, 1, 5, -1e3))
  hi <- lo + if (coin(0.08)) 0 else pick(c(0.3, 1, 2, 4.5, 10, 99, 1e3))
  d <- list(art = "rng", lo = lo, hi = hi, integer = coin(0.3), log = lg_, step = NULL, n = pick(c(1, 2, 3, 4, 5, 8)))
  if (!stufen && coin(0.3) && hi > lo) d$step <- pick(c((hi - lo) / pick(1:6), 0.3, 1))
  d
}
zufall_dim <- function(stufen = FALSE) {
  switch(pick(c(1, 1, 2, 3, 4)),
    list(art = "num", v = unique(round(sort(rnorm(pick(1:5), 0, 3)), pick(c(0, 1, 3))))),
    zufall_bereich(stufen),
    list(art = "chr", v = c("a", "b", "c", "d")[seq_len(pick(1:4))]),
    list(art = "lgl", v = pick(list(TRUE, c(TRUE, FALSE), c(FALSE, TRUE)))))
}
kennzahl <- function(n, ties = FALSE) {
  v <- if (ties) pick(list(c(0, 1, 1, 2), c(0.5, 0.5), c(1, 2, 3)))[sample.int(1e6, n, TRUE) %% 2 + 1] else round(rnorm(n, 0.4, 0.5), pick(c(1, 3, 8)))
  v <- v[seq_len(n)]
  if (n && coin(0.4)) { k <- sample.int(n, max(1L, n %/% 8)); v[k] <- vapply(k, function(i) pick(list(NA_real_, NaN, Inf, -Inf, 0, -0)), 0) }
  v
}
# nachgebautes SimLevParamSearch (Ergebnistabelle PT als Eingabe)
ps_obj <- function(dims, method, objective, maximize) {
  pr <- paste0("c(", paste0("'", names(dims), "'", collapse = ", "), ")")
  pp <- paste0("[", paste0("'", names(dims), "'", collapse = ", "), "]")
  pj <- paste0("[", paste0("\"", names(dims), "\"", collapse = ", "), "]")
  list(r = sprintf("x <- structure(list(results = PT, params = %s, method = '%s', space = %s, objective = '%s', maximize = %s, elapsed = 0), class = 'SimLevParamSearch')\n",
                   pr, method, space_code(dims, "r"), objective, lg(maximize, "r")),
       py = sprintf("x = PS.SimLevParamSearch(results=PT, params=%s, method='%s', space=%s, objective='%s', maximize=%s, elapsed=0.0)\n",
                    pp, method, space_code(dims, "py"), objective, lg(maximize, "py")),
       jl = sprintf("x = SL.RList(\"results\" => PT, \"params\" => %s, \"method\" => \"%s\", \"space\" => %s, \"objective\" => \"%s\", \"maximize\" => %s, \"elapsed\" => 0.0; class = \"SimLevParamSearch\")\n",
                    pj, method, space_code(dims, "jl"), objective, lg(maximize, "jl")))
}
kennzahlen_dazu <- function(PT, ties = FALSE) {
  n <- nrow(PT)
  PT$sharpe <- kennzahl(n, ties); PT$max_drawdown <- abs(kennzahl(n)); PT$cagr <- kennzahl(n) / 10
  PT$error <- rep(NA_character_, n)
  PT
}
aufrufe <- function(ob, teile) {
  list(r = paste0(ob$r, sprintf("list(%s)", paste(teile$r, collapse = ", "))),
       py = paste0(PY, ob$py, sprintf("result = [%s]", paste(teile$py, collapse = ", "))),
       jl = paste0(JL, ob$jl, sprintf("result = [%s]", paste(teile$jl, collapse = ", "))))
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("l", "l", "m", "m", "d", "d", "g", "g", "g", "k", "k", "p", "p", "s")[kk %% 14 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "l") {
    d <- zufall_bereich()
    if (coin(0.3)) d$n <- pick(c(20, 100, 2000))
    if (coin(0.06)) { d$lo <- pick(c(-1.5e308, -1e308, -0)); d$hi <- pick(c(1.7e308, 1e308, 0)); d$log <- FALSE; d$step <- NULL }
    if (coin(0.05)) { d$lo <- -0; d$hi <- 0 }
    fuzz_case(id, r = sprintf("SimLev:::.ps_levels(%s)", dim_code(d, "r")), py = paste0(PY, sprintf("result = PS._ps_levels(%s)", dim_code(d, "py"))),
              jl = paste0(JL, sprintf("result = PS._ps_levels(%s)", dim_code(d, "jl"))), inputs = list(), conds = TRUE)
  } else if (art == "m") {
    d <- zufall_dim()
    u <- sort(c(runif(pick(c(1, 3, 10, 50))), sample(c(0, 1e-300, 1e-12, 0.5, 1 - 2^-53, 1), pick(0:3))))
    fuzz_case(id, r = sprintf("SimLev:::.ps_map(%s, u)", dim_code(d, "r")), py = paste0(vpy("u"), sprintf("result = PS._ps_map(%s, u)", dim_code(d, "py"))),
              jl = paste0(vjl("u"), sprintf("result = PS._ps_map(%s, u)", dim_code(d, "jl"))), inputs = list(u = u), conds = TRUE)
  } else if (art == "d") {
    nd <- pick(1:4)
    dims <- c(list(a = zufall_bereich()), lapply(seq_len(nd - 1), function(j) zufall_dim()))
    dims$a$log <- FALSE; dims$a$step <- if (coin(0.5)) NULL else dims$a$step
    names(dims) <- c("a", "b", "c", "e")[seq_len(nd)]
    meth <- pick(c("grid", "random", "lhs", "lhs"))
    n <- pick(c(1, 2, 5, 13, 40))
    th <- dims$a$lo + pick(c(0.1, 0.3, 0.5, 0.9, 2)) * (dims$a$hi - dims$a$lo)
    cons <- coin(0.6)
    cr <- if (cons) sprintf("function(p) p$a < %s", num(th)) else "NULL"
    cp <- if (cons) sprintf("lambda p: p['a'] < %s", numf(th)) else "None"
    cj <- if (cons) sprintf("p -> p[\"a\"] < %s", numf(th)) else "nothing"
    s <- sample.int(1e5, 1)
    fuzz_case(id, r = sprintf("sp <- %s; simlev_seed(%d); list(SimLev:::.ps_design(sp, '%s', %s, %s), SimLev:::.sl_runif(1))", space_code(dims, "r"), s, meth, num(n), cr),
              py = paste0(PY, sprintf("sp = %s; simlev.simlev_seed(%d); result = [PS._ps_design(sp, '%s', %d, %s), simlev._pz_gzu.runif(1)]", space_code(dims, "py"), s, meth, n, cp)),
              jl = paste0(JL, sprintf("sp = %s; SL.simlev_seed(%d); result = [PS._ps_design(sp, \"%s\", %d, %s), SL.SLib.runif(1)]", space_code(dims, "jl"), s, meth, n, cj)),
              inputs = list(), conds = TRUE)
  } else if (art %in% c("g", "p", "s") && (art == "g" || coin(0.5))) {
    nd <- pick(1:4)
    dims <- lapply(seq_len(nd), function(j) if (coin(0.25)) { b <- zufall_bereich(TRUE); b$log <- FALSE; b }
                                              else list(art = "num", v = sort(unique(round(rnorm(pick(1:5), 0, 3), 1)))))
    names(dims) <- c("a", "b", "c", "e")[seq_len(nd)]
    lev <- lapply(dims, function(d) if (d$art == "rng") SimLev:::.ps_levels(param_range(d$lo, d$hi, n = d$n, integer = d$integer)) else d$v)
    PT <- expand.grid(lev, KEEP.OUT.ATTRS = FALSE)
    if (nrow(PT) > 2 && coin(0.4)) PT <- PT[-sample.int(nrow(PT), max(1L, nrow(PT) %/% 5)), , drop = FALSE]
    if (coin(0.3)) PT <- rbind(PT, PT[sample.int(nrow(PT), pick(1:2), TRUE), , drop = FALSE])
    if (coin(0.25)) { i <- sample.int(nrow(PT), 1); j <- sample.int(nd, 1); PT[i, j] <- PT[i, j] + 0.05 }
    if (coin(0.3)) PT <- PT[sample.int(nrow(PT)), , drop = FALSE]
    PT <- data.frame(id = seq_len(nrow(PT)), PT, check.names = FALSE); rownames(PT) <- NULL
    PT <- kennzahlen_dazu(PT, ties = art == "s")
    rad <- pick(c(0, 1, 1, 1, 2, 3, 50))
    obj <- if (art == "p") pick(c("sharpe", "cagr", "max_drawdown")) else "sharpe"
    ob <- ps_obj(dims, "grid", obj, coin(0.7))
    if (art == "s") {
      t <- pick(1:4)
      teile <- list(r = sprintf("summary(x, top = %d)", t), py = sprintf("PS.summary(x, top=%d)", t), jl = sprintf("SL.r_summary(x; top = %d)", t))
    } else {
      ms <- c("NULL", "'max_drawdown'", "'cagr'", if (art == "p") "'id'")
      teile <- list(r = c(sprintf("SimLev:::.ps_neighbours(x, radius = %d)", rad), sprintf("param_plateau(x, metric = %s, radius = %d)", sub("NULL", "x$objective", ms), rad)),
                    py = c(sprintf("PS._ps_neighbours(x, radius=%d)", rad), sprintf("PS.param_plateau(x, metric=%s, radius=%d)", sub("NULL", "None", ms), rad)),
                    jl = c(sprintf("PS._ps_neighbours(x; radius = %d)", rad), sprintf("PS.param_plateau(x; metric = %s, radius = %d)", gsub("'", "\"", sub("NULL", "nothing", ms)), rad)))
    }
    a <- aufrufe(ob, teile)
    fuzz_case(id, r = a$r, py = a$py, jl = a$jl, inputs = list(PT = PT), conds = TRUE)
  } else {
    n <- pick(c(1, 2, 3, 7, 30, 120, 300))
    np_ <- pick(1:3)
    cols <- lapply(seq_len(np_), function(j) switch(pick(c(1, 1, 2, 3)),
      { v <- round(runif(n, 0, pick(c(1, 10))), pick(c(0, 1, 4))); if (coin(0.15)) v[sample.int(n, 1)] <- NA; v },
      sample(c("a", "b", "c"), n, TRUE),
      sample(c(TRUE, FALSE), n, TRUE)))
    names(cols) <- c("a", "b", "c")[seq_len(np_)]
    if (n > 3 && coin(0.3)) for (j in seq_along(cols)) cols[[j]][2] <- cols[[j]][1]
    dims <- lapply(cols, function(v) if (is.character(v)) list(art = "chr", v = sort(unique(v)))
                                     else if (is.logical(v)) list(art = "lgl", v = unique(v))
                                     else list(art = "rng", lo = 0, hi = 10, n = 5, integer = FALSE, log = FALSE, step = NULL))
    PT <- data.frame(id = seq_len(n), cols, check.names = FALSE, stringsAsFactors = FALSE)
    PT <- kennzahlen_dazu(PT, ties = art == "s")
    k <- pick(c(1, 2, 3, 5, n, n + 2))
    obj <- if (art == "p") pick(c("sharpe", "cagr", "max_drawdown")) else "sharpe"
    ob <- ps_obj(dims, pick(c("random", "lhs")), obj, coin(0.7))
    if (art == "s") {
      t <- pick(1:4)
      teile <- list(r = sprintf("summary(x, top = %d)", t), py = sprintf("PS.summary(x, top=%d)", t), jl = sprintf("SL.r_summary(x; top = %d)", t))
    } else {
      ms <- c("NULL", "'max_drawdown'", if (art == "p") c("'cagr'", "'id'"))
      teile <- list(r = c(sprintf("SimLev:::.ps_neighbours(x, k = %d)", k), sprintf("param_plateau(x, metric = %s, k = %d)", sub("NULL", "x$objective", ms), k)),
                    py = c(sprintf("PS._ps_neighbours(x, k=%d)", k), sprintf("PS.param_plateau(x, metric=%s, k=%d)", sub("NULL", "None", ms), k)),
                    jl = c(sprintf("PS._ps_neighbours(x; k = %d)", k), sprintf("PS.param_plateau(x; metric = %s, k = %d)", gsub("'", "\"", sub("NULL", "nothing", ms)), k)))
    }
    a <- aufrufe(ob, teile)
    fuzz_case(id, r = a$r, py = a$py, jl = a$jl, inputs = list(PT = PT), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/wf_fuzz.R – Fuzz von overfit_walk_forward (seit 1.7.0 im Kern: wf_windows und wf_series in
# core/slk_por_research.h; bis 1.6.6 rechneten die Sprachen die Fenster und Reihen je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/wf_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul wf_fuzz auf
# nachgebauten Suchen (SimLevParamSearch mit Renditen); der erste Buchstabe der Kennung nennt die Art:
#   b  select = "best": 1 bis 8 Punkte, 40 bis 900 Tage (täglich, Werktage, Lücken, doppelte Tage), train/test/step
#      in Monaten und gebrochenen Jahren (auch step < test, step > test, Rundung auf ganze Monate), anchored, alle
#      Kennzahlen und Korrelationen, risk_free von -5 bis 400;
#   p  select = "plateau": Raster mit ein bis drei Parametern (auch fehlende Stufen) und Zufallssuche/LHS mit Zahl- und
#      Textparametern, Punkte ohne Renditen (Spalte nur NA), Gleichstände;
#   f  Spalten und Abschnitte ohne Schwankung (Warnung), alle Punkte flach im ersten Training (Fehler), sortino ohne
#      negative Renditen;
#   g  geometric mit Überrendite unter -1 (Warnung);
#   e  Ränder: zu kurze Historie, Start am Monatsende und am 29.02., gleiche Spalten, sehr große Renditen (Kennzahl
#      +Inf).
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261152)
ref_bereich("wf_fuzz", alle = TRUE); ref_init("wf_fuzz")

num <- function(v) sprintf("%.17g", v)
numf <- function(v) { s <- num(v); ifelse(grepl("^-?[0-9]+$", s), paste0(s, ".0"), s) }
lg <- function(b, l) if (l == "r") (if (b) "TRUE" else "FALSE") else if (l == "py") (if (b) "True" else "False") else (if (b) "true" else "false")
vec <- function(v, l) if (l == "r") sprintf("c(%s)", paste(num(v), collapse = ", ")) else sprintf("[%s]", paste(numf(v), collapse = ", "))
chrv <- function(v, l) if (l == "r") sprintf("c(%s)", paste0("'", v, "'", collapse = ", ")) else
  if (l == "py") sprintf("[%s]", paste0("'", v, "'", collapse = ", ")) else sprintf("[%s]", paste0('"', v, '"', collapse = ", "))

# Suchraum als Code: dims = list(name = list(art = "num"/"chr"/"rng", v = Werte))
space_code <- function(dims, l) {
  a <- vapply(names(dims), function(nm) {
    d <- dims[[nm]]
    v <- if (d$art == "num") vec(d$v, l) else if (d$art == "chr") chrv(d$v, l) else
      if (l == "r") "param_range(0, 1)" else if (l == "py") "PS.param_range(0, 1)" else "PS.param_range(0, 1)"
    if (l == "py") sprintf("%s=%s", nm, v) else sprintf("%s = %s", nm, v)
  }, "")
  if (l == "r") sprintf("param_space(%s)", paste(a, collapse = ", ")) else sprintf("PS.param_space(%s)", paste(a, collapse = ", "))
}
mkx <- function(dims, me, l) {
  pr <- if (l == "r") chrv(names(dims), "r") else chrv(names(dims), l)
  sp <- space_code(dims, l)
  if (l == "r") sprintf("x <- structure(list(results = PT, returns = R, dates = d, space = %s, params = %s, method = '%s', objective = 'sharpe', maximize = TRUE, sim_args = list(), burn_in = 0L), class = 'SimLevParamSearch')\n", sp, pr, me)
  else if (l == "py") sprintf("import simlev._ueb_overfitting as OF\nimport simlev._ueb_param_search as PS\nx = PS.SimLevParamSearch(results=PT, returns=R, dates=d, space=%s, params=%s, method='%s', objective='sharpe', maximize=True, sim_args={}, burn_in=0)\n", sp, pr, me)
  else sprintf("OF = SL.Overfitting\nPS = SL.ParamSearch\nx = SL.RList(\"results\" => PT, \"returns\" => R, \"dates\" => d, \"space\" => %s, \"params\" => %s, \"method\" => \"%s\", \"objective\" => \"sharpe\", \"maximize\" => true, \"sim_args\" => SL.RList(), \"burn_in\" => 0; class = \"SimLevParamSearch\")\n", sp, pr, me)
}
# Jahre: ganze Monate, gebrochene Jahre (Rundung von 12 * Jahre), selten unter einem halben Monat (Fehler)
jahre <- function() {
  u <- runif(1)
  if (u < 0.6) pick(c(1, 2, 3, 4, 6, 9, 12, 18)) / 12 else if (u < 0.97) round(runif(1, 0.05, 1.6), pick(c(2, 3))) else pick(c(0.03, 1/24))
}
tage <- function(n) {
  d0 <- pick(list(as.Date("2011-01-31"), as.Date("2012-02-29"), as.Date("2015-06-30"), as.Date("2003-03-01") + sample.int(2000, 1)))
  art <- pick(c("tag", "tag", "werk", "luecke"))
  d <- if (art == "tag") d0 + 0:(n - 1) else if (art == "werk") {
    s <- d0 + 0:(2 * n); s <- s[!format(s, "%u") %in% c("6", "7")]; s[seq_len(n)]
  } else d0 + cumsum(c(0, sample(1:4, n - 1, replace = TRUE)))
  if (coin(0.04)) { k <- sample.int(n - 1, 1); d[k + 1] <- d[k] }              # doppelter Tag
  d
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("b", "b", "b", "p", "p", "f", "g", "e", "e"))
  # Suchraum und Ergebnistabelle
  me <- if (typ == "p") pick(c("grid", "grid", "random", "lhs")) else pick(c("grid", "random"))
  if (me == "grid") {
    nd <- if (typ == "p") pick(c(1, 2, 2, 3)) else pick(c(1, 2))
    lev <- lapply(seq_len(nd), function(i) sort(sample(c(5, 10, 20, 40, 80), pick(c(1, 2, 3)))))
    names(lev) <- c("n", "band", "w")[seq_len(nd)]
    G <- expand.grid(lev, KEEP.OUT.ATTRS = FALSE)
    if (nrow(G) > 1 && coin(0.2)) G <- G[-sample.int(nrow(G), 1), , drop = FALSE]  # fehlender Rasterpunkt
    if (nrow(G) > 9) G <- G[sort(sample.int(nrow(G), 9)), , drop = FALSE]
    if (coin(0.05)) G[1, 1] <- 7                                                   # Wert außerhalb der Stufen
    dims <- lapply(lev, function(v) list(art = "num", v = v))
  } else {
    np <- nrow0 <- pick(c(1, 2, 3, 5, 8))
    G <- data.frame(a = round(runif(np), 3))
    dims <- list(a = list(art = "rng"))
    if (coin(0.5)) { G$b <- round(runif(np), 2); dims$b <- list(art = "rng") }
    if (coin(0.2)) { G$s <- sample(c("x", "y", "z"), np, replace = TRUE); dims$s <- list(art = "chr", v = c("x", "y", "z")) }
  }
  Np <- nrow(G); rownames(G) <- NULL
  PT <- data.frame(id = seq_len(Np), G, sharpe = round(rnorm(Np), 3), error = NA_character_, stringsAsFactors = FALSE)
  # Renditen
  n <- if (typ == "e" && coin(0.3)) pick(c(25, 40, 60)) else sample(60:900, 1)
  d <- tage(n)
  R <- matrix(rnorm(n * Np, pick(c(0, 3e-4, 1e-3)), pick(c(0.005, 0.01, 0.02))), n, Np)
  R <- R + rep(rnorm(Np, 0, 5e-4), each = n)
  if (coin(0.2)) R <- round(R, pick(c(3, 4)))
  if (Np > 1 && coin(if (typ == "e") 0.5 else 0.1)) R[, 2] <- R[, 1]                 # gleiche Spalten
  if (Np > 1 && coin(if (typ == "p") 0.25 else 0.05)) R[, sample.int(Np, 1)] <- NA     # Punkt ohne Renditen
  if (typ == "f") {
    k <- sample.int(Np, 1)
    if (coin(0.3)) R[, k] <- pick(c(0, 0.001))
    else { a <- sample.int(max(1, n - 60), 1); R[a:min(n, a + sample(20:200, 1)), k] <- pick(c(0, 0.0002)) }
    if (coin(0.25)) R[seq_len(min(n, sample(60:300, 1))), ] <- 0                     # alle flach am Anfang
    if (coin(0.2)) R <- abs(R)                                                     # sortino ohne Abwärtsschwankung
  }
  if (typ == "g") {
    k <- sample.int(n * Np, pick(c(1, 2, 5)))
    R[k] <- pick(c(-0.99999, -0.9999999, -1))
  }
  if (typ == "e" && coin(0.15)) R[sample.int(n * Np, n * Np %/% 2)] <- pick(c(1e307, 1.5e308))   # Kennzahl +Inf
  if (coin(0.03)) R[sample.int(n, 1), 1] <- NA                                     # Zeile entfällt
  # Argumente
  metric <- if (typ == "g") "geometric" else pick(c("sharpe", "sharpe", "sortino", "geometric", "mean"))
  sel <- if (typ == "p") "plateau" else if (coin(0.2)) "plateau" else "best"
  tr <- jahre(); te <- jahre()
  st <- if (coin(0.6)) NULL else jahre()
  if (n < 400 && coin(0.7)) { tr <- min(tr, 0.25); te <- min(te, 1/6) }
  anc <- coin(0.25)
  cor <- pick(c("spearman", "spearman", "kendall", "pearson"))
  rf <- if (typ == "g") pick(c(0, 100, 400)) else if (coin(0.25)) pick(c(-5, 2, 30, 400)) else 0
  a <- list(r = c(sprintf("train = %s", num(tr)), sprintf("test = %s", num(te))),
            py = c(sprintf("train=%s", numf(tr)), sprintf("test=%s", numf(te))),
            jl = c(sprintf("train = %s", numf(tr)), sprintf("test = %s", numf(te))))
  add <- function(r, py, jl) { a$r <<- c(a$r, r); a$py <<- c(a$py, py); a$jl <<- c(a$jl, jl) }
  if (!is.null(st)) add(sprintf("step = %s", num(st)), sprintf("step=%s", numf(st)), sprintf("step = %s", numf(st)))
  if (anc) add("anchored = TRUE", "anchored=True", "anchored = true")
  if (metric != "sharpe") add(sprintf("metric = '%s'", metric), sprintf("metric='%s'", metric), sprintf("metric = \"%s\"", metric))
  if (sel != "best") add("select = 'plateau'", "select='plateau'", "select = \"plateau\"")
  if (cor != "spearman") add(sprintf("correlation = '%s'", cor), sprintf("correlation='%s'", cor), sprintf("correlation = \"%s\"", cor))
  if (rf != 0) add(sprintf("risk_free = %s", num(rf)), sprintf("risk_free=%s", numf(rf)), sprintf("risk_free = %s", numf(rf)))
  cr <- sprintf("overfit_walk_forward(x, %s)", paste(a$r, collapse = ", "))
  cp <- sprintf("result = OF.overfit_walk_forward(x, %s)", paste(a$py, collapse = ", "))
  cj <- sprintf("result = OF.overfit_walk_forward(x; %s)", paste(a$jl, collapse = ", "))
  fuzz_case(sprintf("%s%05d", typ, kk), r = paste0(mkx(dims, me, "r"), cr), py = paste0(mkx(dims, me, "py"), cp),
            jl = paste0(mkx(dims, me, "jl"), cj), inputs = list(PT = PT, R = R, d = d), conds = TRUE)
}
ref_done(); ref_schreiben()

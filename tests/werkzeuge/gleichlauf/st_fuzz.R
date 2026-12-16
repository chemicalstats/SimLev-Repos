# tests/werkzeuge/gleichlauf/st_fuzz.R – Fuzz der Statistik-Helfer (seit 1.7.0 im gemeinsamen Kern: research_vec
# ops 11–22 und 39 in core/slk_iba_verteiler.h, Formeln in core/slc_gnu_num.h; bis 1.6.6 rechneten die Sprachen sie je
# für sich). Teil 1; sharpe_test folgt als Teil 2.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/st_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul st_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   l  .sa_lrv(a, b, L) mit n 1 bis 60 und L von 0 bis über die Länge, einzelne NA/NaN/Inf;
#   h  .hac_cov(Y, lag) mit T 2 bis 300, k 1 bis 4, lag Standard, 0, ganz, gebrochen und ab T;
#   p  sharpe_probabilistic und .of_psr (normal, schief mit negativem Nenner, t-verteilt, fast flach, NA/Inf);
#   m  sharpe_min_track_record mit Renditevektor oder Kurstabelle, target über und unter dem Sharpe, prob, ppy;
#   c  .of_col_metric und .of_metric (alle Kennzahlen, flache Spalten, Werte -1 und darunter mit Warnung, n = 1, 2, NA);
#   d  sharpe_deflated (id, n_trials, effective, rho_method, expected_max, N = 1, negative Korrelation, flache Spalte,
#      Korrelation NaN über 1e160);
#   x  sharpe_haircut mit Sharpe-Vektor (t und normal, n_tests, Log-Maßstab, Sharpe 0) oder Renditematrix;
#   a  .of_p_adjust und .of_p_adjust_log (Bindungen, 0 und 1, M ab der Länge, M = 1);
#   t  .of_which_max_tol und .of_rank_tol (NA, Gleichstand innerhalb 1e-12, ±Inf);
#   n  .near_eq mit NA/NaN/±Inf und tol (R: TRUE/FALSE und NA; Python und Julia vergleichen beides über is.na-Regeln).
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261133)
ref_bereich("st_fuzz", alle = TRUE); ref_init("st_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import numpy as np\nimport simlev\nfrom namensraum import namensraum\nOF = namensraum('_ueb_overfitting', '_pz_ueb')\nfrom namensraum import namensraum\nAT = namensraum('_ind_analysis_tests', '_pz_ind', '_ueb_analysis_tests')\nimport simlev._ent_sensitivity as SE\nNA = simlev._r.fmt.NA_REAL\n"
JL <- "OF = SL.Overfitting\nAT = SL.AnalysisTests\nSE = SL.Sensitivity\n"
# Argumente: R "name = wert", Python "name=wert", Julia "name = wert" (Schlüsselwort); NULL entfällt
arg_r <- function(a) paste0(vapply(names(a), function(k) sprintf(", %s = %s", k, a[[k]]$r), ""), collapse = "")
arg_py <- function(a) paste0(vapply(names(a), function(k) sprintf(", %s=%s", k, a[[k]]$py), ""), collapse = "")
arg_jl <- function(a, erst = TRUE) {
  if (!length(a)) return("")
  s <- vapply(names(a), function(k) sprintf("%s = %s", k, a[[k]]$jl), "")
  paste0("; ", paste(s, collapse = ", "))
}
# Vektoren der Länge 1 kommen in Python und Julia als Zahl an: wieder zum Vektor machen
vpy <- function(...) paste0(PY, paste0(sprintf("%s = np.atleast_1d(np.asarray(%s, dtype=np.float64))\n", c(...), c(...)), collapse = ""))
vjl <- function(...) paste0(JL, paste0(sprintf("%s = %s isa AbstractVector ? %s : [Float64(%s)]\n", c(...), c(...), c(...), c(...)), collapse = ""))
zahl <- function(v) list(r = num(v), py = num(v), jl = num(v))
ganz <- function(v) list(r = sprintf("%d", as.integer(v)), py = sprintf("%d", as.integer(v)), jl = sprintf("%d", as.integer(v)))
text <- function(s) list(r = sprintf("'%s'", s), py = sprintf("'%s'", s), jl = sprintf("\"%s\"", s))
logi <- function(b) list(r = if (b) "TRUE" else "FALSE", py = if (b) "True" else "False", jl = if (b) "true" else "false")

# Renditen: normal, schief mit zwei Werten, t-verteilt, fast flach
rets <- function(n) {
  g <- pick(1:4)
  x <- switch(g,
    rnorm(n, pick(c(0, 2e-4, 1e-3, -5e-4)), pick(c(1e-3, 0.01, 0.03))),
    { k <- max(1L, round(n * runif(1, 0.05, 0.45))); sample(c(rep(runif(1, 0, 0.9), n - k), rep(1, k))) },
    rt(n, pick(c(2.5, 4, 10))) * 0.01 + 3e-4,
    1e-3 + rnorm(n, 0, pick(c(1e-12, 1e-9, 0))))
  x
}
mit_luecken <- function(x, p = 0.1, vals = list(NA, NaN, Inf, -Inf)) {
  if (coin(p)) { k <- sample.int(length(x), max(1L, length(x) %/% 20)); x[k] <- vapply(k, function(i) pick(vals), 0) }
  x
}
# Renditematrix n x N mit Abhängigkeit, wahlweise eine flache Spalte und negative Korrelation
rmat <- function(n, Nc, flat = 0.1) {
  a <- rnorm(n, 3e-4, 0.01)
  R <- vapply(seq_len(Nc), function(j) {
    switch(pick(1:4), a * runif(1, 0.2, 1.5) + rnorm(n, 0, pick(c(1e-4, 0.002, 0.01))), -a + rnorm(n, 0, 0.003),
           rnorm(n, pick(c(0, 2e-4, 5e-4)), 0.01), a + rnorm(n, 0, 1e-6))
  }, numeric(n))
  R <- matrix(R, n, Nc)
  if (Nc > 1 && coin(flat)) R[, sample.int(Nc, 1)] <- pick(c(0, 1e-4))
  R
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("l", "h", "h", "p", "p", "m", "m", "c", "c", "c", "d", "d", "d", "x", "x", "x", "a", "a", "t", "n")[kk %% 20 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "l") {
    n <- pick(c(1, 2, 5, 30, 60)); a <- mit_luecken(rnorm(n, 0, 0.01), 0.1); b <- mit_luecken(rnorm(n, 0, 0.01), 0.1)
    if (coin(0.3)) b <- a
    L <- pick(c(0, 1, 3, n - 1, n, n + 2)); L <- max(0, L)
    fuzz_case(id, r = sprintf("SimLev:::.sa_lrv(a, b, %d)", L), py = paste0(vpy("a", "b"), sprintf("result = AT._sa_lrv(a, b, %d)", L)),
              jl = paste0(vjl("a", "b"), sprintf("result = AT._sa_lrv(a, b, %d)", L)), inputs = list(a = a, b = b), conds = TRUE)
  } else if (art == "h") {
    Tn <- pick(c(2, 3, 5, 20, 100, 300)); k <- pick(1:4)
    Y <- matrix(rnorm(Tn * k, 0, 0.01), Tn, k); if (coin(0.3)) Y[, 1] <- Y[, 1]^2
    lag <- pick(list(NULL, 0, 1, min(3, Tn - 1), 2.5, Tn, Tn + 1))
    lr <- if (is.null(lag)) "" else sprintf(", lag = %s", num(lag))
    lp <- if (is.null(lag)) "" else sprintf(", lag=%s", num(lag))
    lj <- if (is.null(lag)) "" else sprintf(", %s", num(lag))
    fuzz_case(id, r = sprintf("SimLev:::.hac_cov(Y%s)", lr), py = paste0(PY, sprintf("result = AT._hac_cov(Y%s)", lp)),
              jl = paste0(JL, sprintf("result = AT._hac_cov(Y%s)", lj)), inputs = list(Y = Y), conds = TRUE)
  } else if (art == "p") {
    n <- pick(c(2, 3, 10, 50, 260, 1000)); r <- mit_luecken(rets(n))
    b <- pick(c(0, 0, 0.5, 1, -1, runif(1, -3, 3))); ppy <- pick(c(52, 12, 252, 1))
    if (coin(0.5)) {
      fuzz_case(id, r = sprintf("sharpe_probabilistic(r, benchmark = %s, ppy = %s)", num(b), num(ppy)),
                py = paste0(PY, sprintf("result = OF.sharpe_probabilistic(r, benchmark=%s, ppy=%s)", num(b), num(ppy))),
                jl = paste0(JL, sprintf("result = OF.sharpe_probabilistic(r; benchmark = %s, ppy = %s)", num(b), num(ppy))),
                inputs = list(r = r), conds = TRUE)
    } else {
      fuzz_case(id, r = sprintf("SimLev:::.of_psr(r, %s, %s)", num(b), num(ppy)),
                py = paste0(PY, sprintf("result = OF._of_psr(r, %s, %s)", num(b), num(ppy))),
                jl = paste0(JL, sprintf("result = OF._of_psr(r, %s, %s)", num(b), num(ppy))),
                inputs = list(r = r), conds = TRUE)
    }
  } else if (art == "m") {
    a <- list()
    if (coin(0.6)) a$target <- zahl(pick(c(0, 0.5, 2, 50, -1, runif(1, -1, 3))))
    if (coin(0.4)) a$prob <- zahl(pick(c(0.5, 0.9, 0.99, 0.999)))
    if (coin(0.6)) a$frequency <- text(pick(c("day", "week", "month")))
    if (coin(0.4)) a$ppy <- zahl(pick(c(52, 12, 252, 365.25)))
    if (coin(0.35)) {
      n <- pick(c(40, 400, 1500)); x <- data.frame(date = seq.Date(as.Date("2012-01-02") + sample(0:400, 1), by = "day", length.out = n))
      x$value <- 100 * cumprod(1 + rnorm(n, pick(c(0, 4e-4, 1e-3)), pick(c(0.005, 0.01))))
    } else x <- mit_luecken(rets(pick(c(2, 3, 20, 120, 1000))))
    fuzz_case(id, r = sprintf("sharpe_min_track_record(x%s)", arg_r(a)),
              py = paste0(PY, sprintf("result = AT.sharpe_min_track_record(x%s)", arg_py(a))),
              jl = paste0(JL, sprintf("result = AT.sharpe_min_track_record(x%s)", arg_jl(a))), inputs = list(x = x), conds = TRUE)
  } else if (art == "c") {
    metric <- pick(c("sharpe", "sortino", "geometric", "mean"))
    if (coin(0.75)) {
      n <- pick(c(1, 2, 3, 10, 100)); Nc <- pick(1:5); R <- rmat(n, Nc, 0.25)
      if (coin(0.25)) R[sample.int(n * Nc, 1)] <- pick(c(-1, -1.5, -Inf))
      if (coin(0.1)) R[sample.int(n * Nc, 1)] <- pick(list(NA, NaN))
      fuzz_case(id, r = sprintf("SimLev:::.of_col_metric(R, '%s')", metric),
                py = paste0(PY, sprintf("result = OF._of_col_metric(R, '%s')", metric)),
                jl = paste0(JL, sprintf("result = OF._of_col_metric(R, \"%s\")", metric)), inputs = list(R = R), conds = TRUE)
    } else {
      m <- pick(1:4); n <- pick(c(2, 10, 250)); s1 <- rnorm(m, 0, 0.1); s2 <- abs(rnorm(m, 0, 0.05)) + pick(c(0, 1e-22))
      sdn <- abs(rnorm(m, 0, 0.02)); sl <- rnorm(m, 0, 0.1)
      if (coin(0.1)) s2[1] <- pick(list(NA, NaN))
      if (coin(0.05)) metric <- "foo"
      fuzz_case(id, r = sprintf("SimLev:::.of_metric(%d, s1, s2, sdn, sl, '%s')", n, metric),
                py = paste0(PY, sprintf("result = OF._of_metric(%d, s1, s2, sdn, sl, '%s')", n, metric)),
                jl = paste0(JL, sprintf("result = OF._of_metric(%d, s1, s2, sdn, sl, \"%s\")", n, metric)),
                inputs = list(s1 = s1, s2 = s2, sdn = sdn, sl = sl), conds = TRUE)
    }
  } else if (art == "d") {
    n <- pick(c(30, 120, 600)); Nc <- pick(c(1, 2, 3, 6, 12)); R <- rmat(n, Nc, 0.15)
    if (coin(0.03)) R <- abs(R) * 1e160
    a <- list(frequency = text("day"))
    if (coin(0.2)) a$id <- ganz(sample.int(Nc, 1))
    if (coin(0.2)) a$n_trials <- zahl(pick(c(1, 1.2, 7, 100)))
    if (coin(0.2)) a$effective <- logi(FALSE)
    if (coin(0.3)) a$rho_method <- text("linear")
    if (coin(0.3)) a$expected_max <- text("bailey")
    fuzz_case(id, r = sprintf("sharpe_deflated(R%s)", arg_r(a)),
              py = paste0(PY, sprintf("result = OF.sharpe_deflated(R%s)", arg_py(a))),
              jl = paste0(JL, sprintf("result = OF.sharpe_deflated(R%s)", arg_jl(a))), inputs = list(R = R), conds = TRUE)
  } else if (art == "x") {
    a <- list()
    if (coin(0.4)) a$distribution <- text(pick(c("t", "normal")))
    if (coin(0.6)) {
      k <- pick(1:8); sr <- rnorm(k, 0, pick(c(0.01, 0.5, 3)))
      if (coin(0.2)) sr[sample.int(k, 1)] <- 0
      if (coin(0.2)) sr[sample.int(k, 1)] <- pick(c(50, -60, 20))
      a$n_obs <- ganz(pick(c(2, 10, 60, 252, 5000, 1e5)))
      if (coin(0.4)) a$n_tests <- ganz(pick(c(k, k + 3, 1000)))
      if (coin(0.4)) a$ppy <- zahl(pick(c(52, 12, 252)))
      inp <- list(sr = sr); xs <- "sr"
    } else {
      n <- pick(c(30, 250)); Nc <- pick(c(1, 3, 8)); R <- rmat(n, Nc, 0.15); a$frequency <- text("day")
      inp <- list(R = R); xs <- "R"
    }
    fuzz_case(id, r = sprintf("{ h <- sharpe_haircut(%s%s); list(h, attr(h, 'n_tests'), attr(h, 'n_obs')) }", xs, arg_r(a)),
              py = paste0(if (xs == "sr") vpy("sr") else PY, sprintf("h = OF.sharpe_haircut(%s%s)\nresult = [h, h.attrs['n_tests'], h.attrs['n_obs']]", xs, arg_py(a))),
              jl = paste0(if (xs == "sr") vjl("sr") else JL, sprintf("h = OF.sharpe_haircut(%s%s)\nresult = Any[h, SL.attrs(h)[\"n_tests\"], SL.attrs(h)[\"n_obs\"]]", xs, arg_jl(a))),
              inputs = inp, conds = TRUE)
  } else if (art == "a") {
    k <- pick(c(1, 2, 5, 12, 40)); p <- runif(k)
    if (coin(0.4)) p <- round(p, 1)
    if (coin(0.2)) p[sample.int(k, 1)] <- pick(c(0, 1))
    M <- pick(c(1, k, k + 3, 1000)); meth <- pick(c("bonferroni", "holm", "BY"))
    if (coin(0.5)) {
      fuzz_case(id, r = sprintf("SimLev:::.of_p_adjust(p, '%s', %d)", meth, M),
                py = paste0(vpy("p"), sprintf("result = OF._of_p_adjust(p, '%s', %d)", meth, M)),
                jl = paste0(vjl("p"), sprintf("result = OF._of_p_adjust(p, \"%s\", %d)", meth, M)), inputs = list(p = p), conds = TRUE)
    } else {
      lp <- log(p); if (coin(0.5)) lp[sample.int(k, 1)] <- pick(c(-700, -680, -1000, 0))
      fuzz_case(id, r = sprintf("SimLev:::.of_p_adjust_log(lp, '%s', %d)", meth, M),
                py = paste0(vpy("lp"), sprintf("result = OF._of_p_adjust_log(lp, '%s', %d)", meth, M)),
                jl = paste0(vjl("lp"), sprintf("result = OF._of_p_adjust_log(lp, \"%s\", %d)", meth, M)), inputs = list(lp = lp), conds = TRUE)
    }
  } else if (art == "t") {
    k <- pick(c(1, 2, 5, 20)); v <- rnorm(k)
    if (k > 1 && coin(0.5)) v[sample.int(k, 1)] <- max(v) * (1 + pick(c(1e-13, -1e-13, 1e-11, 0)))
    if (k > 1 && coin(0.3)) v[sample.int(k, 1)] <- pick(list(NA, NaN))
    if (coin(0.15)) v[sample.int(k, 1)] <- pick(c(Inf, -Inf))
    if (all(is.na(v))) v[1] <- 0.5
    j <- sample.int(k, 1)
    fuzz_case(id, r = sprintf("list(as.numeric(SimLev:::.of_which_max_tol(v)), SimLev:::.of_rank_tol(v, %d))", j),
              py = paste0(vpy("v"), sprintf("w = OF._of_which_max_tol(v)\nresult = [NA if w is None else float(w + 1), OF._of_rank_tol(v, %d)]", j - 1)),
              jl = paste0(vjl("v"), sprintf("w = OF._of_which_max_tol(v)\nresult = Any[w === nothing ? SL.NA : Float64(w), OF._of_rank_tol(v, %d)]", j)),
              inputs = list(v = v), conds = TRUE)
  } else {
    k <- pick(c(1, 3, 10)); a <- rnorm(k, 0, pick(c(1, 1e6)))
    b <- a * (1 + pick(c(0, 1e-13, -1e-13, 1e-11))) + pick(c(0, 1e-13))
    if (coin(0.4)) { i <- sample.int(k, 1); a[i] <- pick(list(NA, NaN, Inf, -Inf)); if (coin(0.5)) b[i] <- pick(list(NA, Inf, 0)) }
    tl <- pick(list(NULL, 1e-9, 0))
    tr <- if (is.null(tl)) "" else sprintf(", tol = %s", num(tl)); tp <- if (is.null(tl)) "" else sprintf(", tol=%s", num(tl))
    tj <- if (is.null(tl)) "" else sprintf(", %s", num(tl))
    fuzz_case(id, r = sprintf("{ e <- SimLev:::.near_eq(a, b%s); list(e %%in%% TRUE, is.na(e)) }", tr),
              py = paste0(vpy("a", "b"), sprintf("e = np.asarray(SE._near_eq(a, b%s), dtype=bool)\nt = %s\nwith np.errstate(all='ignore'):\n    na = np.isnan(a) | np.isnan(b) | np.isnan(np.abs(a - b)) | np.isnan(t * np.maximum(np.maximum(1.0, np.abs(a)), np.abs(b)))\nresult = [e, na]",
                                         tp, if (is.null(tl)) "1e-12" else num(tl))),
              jl = paste0(vjl("a", "b"), sprintf("e = Bool[SE._near_eq(x, y%s) for (x, y) in zip(a, b)]\nt = %s\nresult = Any[e, Bool[isnan(x) || isnan(y) || isnan(abs(x - y)) || isnan(t * max(1.0, abs(x), abs(y))) for (x, y) in zip(a, b)]]",
                                      tj, if (is.null(tl)) "1e-12" else num(tl))),
              inputs = list(a = a, b = b), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

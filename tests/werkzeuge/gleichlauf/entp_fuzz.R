# tests/werkzeuge/gleichlauf/entp_fuzz.R – Fuzz der Rechnungen von Entnahme, Tarif, Zielplanung und Regimemodell, die seit
# 1.7.0 im Kern liegen (core/slc_ent_wd.cpp, core/slk_ent_withdrawal.h, core/slk_sim_tariff.h, research_vec und
# slk_por_research.h; bis 1.6.6 rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/entp_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul entp_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   l  .wd_lots und .wd_held: 1 bis 4 Anlagen, 0 bis 6 Lots (Stück auch 0, negativ, winzig), Geldrest positiv, negativ über
#      mehrere Lots und Anlagen, nahe der Toleranz, gleiche Werte, Wert NA/Inf, Wertreihe leer;
#   h  .draw_horizon: alle Typen, Startwerte, min == max, mode am Rand, sd 0, Gewichte mit Nullen, Stichprobe mit Doppelten;
#   t  .tariff_x, .tariff_income_tax, .tariff_soli, .tariff_marginal für die mitgelieferten Tarife (Zonengrenzen,
#      gebrochen, negativ, groß); selten nicht endliche Werte;
#   r  regime_states (type, output, lag, state_prob, Datum als Date, Text oder Tabelle, vor und nach den Perioden, NA) auf
#      kleinen Modellen; .hmm_init_cl (Zufallsklassen, leere Klasse, eine Zeile), .hmm_init_rank (Bindungen, konstant);
#   s  .ls_summary (Gleichstand, NA, Länge 1) und .tax_rates (alle Zweige).
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261139)
ref_bereich("entp_fuzz", alle = TRUE); ref_init("entp_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- paste0("import numpy as np\nimport pandas as pd\nimport simlev\nimport simlev._ent_withdrawal as W\nimport simlev._pz_sim as TT\n",
             "import simlev._sim_phases as SP\nimport simlev._pla_sensitivity as SE\nfrom simlev import _reg_regimes as RG\nNA = simlev._r.fmt.NA_REAL\n")
JL <- "W = SL.Withdrawal\nRG = SL.Regimes\nSE = SL.Sensitivity\n"
vr <- function(v) if (length(v)) sprintf("c(%s)", paste(num(v), collapse = ", ")) else "numeric(0)"
vp <- function(v) sprintf("np.array([%s], dtype=np.float64)", paste(gsub("^NA$", "NA", num(v)), collapse = ", "))
vj <- function(v) sprintf("Float64[%s]", paste(gsub("^NA$", "SL.NA", num(v)), collapse = ", "))
lg3 <- function(b) list(r = if (b) "TRUE" else "FALSE", py = if (b) "True" else "False", jl = if (b) "true" else "false")
nul3 <- function(v) if (is.null(v)) list(r = "NULL", py = "None", jl = "nothing") else list(r = num(v), py = num(v), jl = num(v))
JAHRE <- c(2000, 2001, 2002, 2003, 2005, 2010, 2013, 2019, 2023, 2024, 2025, 2026)
GRENZEN <- c(0, 1, 7235, 7236, 7664, 9984, 12095, 12096, 13499 / 1.95583, 13554 / 1.95583, 17005, 17443, 17799, 17800,
             52881, 61131, 61972, 66760, 68480, 69878, 69879, 250730, 265326, 277825, 277826, 18130, 33912)
zve_reihe <- function(k) {
  u <- runif(k)
  ifelse(u < 0.3, sample(GRENZEN, k, replace = TRUE) + sample(c(0, 1e-10, -1e-10, 0.5, 0.999999, -0.5), k, TRUE),
  ifelse(u < 0.4, -runif(k, 0, 5e4), ifelse(u < 0.9, runif(k, 0, 4e5), exp(runif(k, log(4e5), log(5e9))))))
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("l", "l", "h", "h", "t", "t", "r", "r", "s")[kk %% 9 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "l") {
    na <- pick(1:4); nms <- c("A", "B", "C", "D")[seq_len(na)]
    inp <- list(); rc <- pc <- jc <- character(0); rr <- pr <- jr <- character(0); wsum <- 0
    for (j in seq_len(na)) {
      nl <- pick(c(0, 1, 1, 2, 3, 6))
      u <- round(runif(nl, 0, 50), pick(c(0, 3, 8)))
      if (nl && coin(0.2)) u[sample.int(nl, 1)] <- pick(c(0, -1e-12, 1e-14, -2))
      L <- data.frame(units = u, price = round(runif(nl, 10, 200), 2), vp = round(runif(nl, 0, 3), 2) * rbinom(nl, 1, 0.5))
      inp[[paste0("L", j)]] <- L
      wv <- if (nl == 0) 0 else round(sum(pmax(u, 0)) * runif(1, 50, 250), pick(c(2, 6)))
      if (coin(0.08)) wv <- pick(list(NA_real_, Inf, 0))
      if (coin(0.15) && j > 1 && length(inp) > 1 && is.finite(wv)) wv <- wsum / (j - 1)   # gleiche Werte möglich
      wl <- if (coin(0.05)) numeric(0) else if (coin(0.2)) c(round(runif(1, 1, 99), 2), wv) else wv
      inp[[paste0("w", j)]] <- wl
      if (length(wl) && is.finite(wl[length(wl)])) wsum <- wsum + wl[length(wl)]
      rc <- c(rc, sprintf("%s = list(lots = L%d, cash = 0)", nms[j], j)); rr <- c(rr, sprintf("%s = list(worth = w%d)", nms[j], j))
      pc <- c(pc, sprintf("'%s': {'lots': L%d, 'cash': 0.0}", nms[j], j)); pr <- c(pr, sprintf("'%s': {'worth': np.atleast_1d(np.asarray(w%d, dtype=np.float64))}", nms[j], j))
      jc <- c(jc, sprintf("\"%s\" => SL.RList(\"lots\" => L%d, \"cash\" => 0.0)", nms[j], j)); jr <- c(jr, sprintf("\"%s\" => SL.RList(\"worth\" => (w%d isa AbstractVector ? collect(Float64, w%d) : [Float64(w%d)]))", nms[j], j, j, j))
    }
    dl <- switch(pick(1:6), 0, runif(1, 1, 500), -runif(1, 0.01, 30), -wsum * runif(1, 0.3, 0.9), -wsum * 1e-13, wsum * 2e-12)
    sv <- if (wsum > 0) wsum + dl else pick(c(1, 1000))
    tol <- pick(c(1e-12, 1e-12, 0, 1e-6, abs(dl) / max(sv, 1e-300)))
    fn <- if (coin(0.25)) "held" else "lots"
    rcall <- if (fn == "held") ".wd_held" else ".wd_lots"
    fuzz_case(id,
      r = sprintf("ol <- list(%s); rep <- list(%s)\nSimLev:::%s(ol, rep, %s, tol = %s)", paste(rc, collapse = ", "), paste(rr, collapse = ", "), rcall, num(sv), num(tol)),
      py = paste0(PY, sprintf("ol = {%s}\nrep = {%s}\nresult = W._wd_%s(ol, rep, %s, tol=%s)", paste(pc, collapse = ", "), paste(pr, collapse = ", "), fn, num(sv), num(tol))),
      jl = paste0(JL, sprintf("ol = SL.RList(%s)\nrep = SL.RList(%s)\nresult = W._wd_%s(ol, rep, %s; tol = %s)", paste(jc, collapse = ", "), paste(jr, collapse = ", "), fn, num(sv), num(tol))),
      inputs = inp, conds = TRUE)
  } else if (art == "h") {
    ty <- pick(c("fixed", "uniform", "discrete", "normal", "triangular", "sample"))
    n <- pick(c(1, 2, 7, 50, 500, 5000)); sd_ <- sample.int(99999, 1)
    a <- switch(ty,
      fixed = list(years = pick(1:60)),
      uniform = { lo <- pick(1:40); list(min = lo, max = lo + pick(c(0, 0, 1, 5, 40))) },
      discrete = { k <- pick(1:8); list(years = sort(sample.int(80, k)), prob = round(runif(k), 2) * rbinom(k, 1, 0.8) + c(0.01, rep(0, k - 1))) },
      normal = { lo <- pick(1:30); hi <- lo + pick(c(0, 3, 20)); list(mean = lo + (hi - lo) * runif(1), sd = pick(c(0, 0.5, 4, 30)), min = lo, max = hi) },
      triangular = { lo <- pick(1:30); hi <- lo + pick(c(0, 1, 10, 50)); list(min = lo, mode = pick(c(lo, hi, round(lo + (hi - lo) * runif(1), 2))), max = hi) },
      sample = list(years = sample(c(1:40, 5, 5, 10), pick(1:9), replace = TRUE)))
    f3 <- function(L) {
      vals <- vapply(a, function(v) if (length(v) == 1) num(v) else switch(L, r = vr(v), py = sprintf("[%s]", paste(num(v), collapse = ", ")), jl = sprintf("[%s]", paste(num(v), collapse = ", "))), "")
      paste(sprintf(switch(L, r = "%s = %s", py = "%s=%s", jl = "%s = %s"), names(a), vals), collapse = ", ")
    }
    fuzz_case(id,
      r = sprintf("SimLev:::.draw_horizon(withdrawal_horizon('%s', %s, seed = %d), %d)", ty, f3("r"), sd_, n),
      py = paste0(PY, sprintf("result = W._draw_horizon(W.withdrawal_horizon(type='%s', %s, seed=%d), %d)", ty, f3("py"), sd_, n)),
      jl = paste0(JL, sprintf("result = W._draw_horizon(W.withdrawal_horizon(\"%s\"; %s, seed = %d), %d)", ty, f3("jl"), sd_, n)),
      inputs = list(), conds = TRUE)
  } else if (art == "t") {
    y <- pick(JAHRE); k <- pick(c(1, 3, 10, 40)); z <- zve_reihe(k)
    roh <- coin(0.06)
    if (roh) z[sample.int(k, 1)] <- pick(c(NA, Inf, -Inf, NaN))
    fn <- pick(c("x", "income_tax", "income_tax", "soli", "marginal"))
    arg <- if (fn == "soli") "v / 3" else "v"
    fuzz_case(id,
      r = sprintf("t <- tax_tariff(year = %d)\nvapply(z, function(v) SimLev:::.tariff_%s(t, %s), 0)", y, fn, arg),
      py = paste0(PY, sprintf("t = simlev.tax_tariff(year=%d)\nresult = np.array([TT._tariff_%s(t, %s) for v in np.atleast_1d(np.asarray(z, dtype=np.float64))])", y, fn, if (fn == "soli") "float(v) / 3" else "float(v)")),
      jl = paste0(JL, sprintf("t = SL.tax_tariff(; year = %d)\nresult = [SL._tariff_%s(t, %s) for v in (z isa AbstractVector ? collect(Float64, z) : [Float64(z)])]", y, fn, arg)),
      inputs = list(z = z), conds = TRUE)
  } else if (art == "r") {
    if (coin(0.4)) {
      n <- pick(c(3, 20, 80)); d <- pick(1:3); k <- pick(2:4)
      X <- matrix(round(rnorm(n * d, 0, 0.01), pick(c(4, 10))), n, d)
      if (coin(0.15)) X[, 1] <- rep(c(0.01, -0.01), length.out = n)
      ridge <- diag(1e-6, d)
      if (coin(0.5)) {
        cl <- sample.int(k, n, replace = TRUE); if (coin(0.3)) cl[cl == k] <- 1L
        fuzz_case(id, r = sprintf("SimLev:::.hmm_init_cl(X, cl, %dL, rg)", k),
                  py = paste0(PY, sprintf("result = RG._hmm_init_cl(X, np.asarray(cl, dtype=np.int64), %d, rg)", k)),
                  jl = paste0(JL, sprintf("result = RG._hmm_init_cl(X, Int.(cl isa AbstractVector ? cl : [cl]), %d, rg)", k)),
                  inputs = list(X = X, cl = as.integer(cl), rg = ridge), conds = TRUE)
      } else {
        win <- pick(c(1, 4, 5, 21, n + 5))
        fuzz_case(id, r = sprintf("SimLev:::.hmm_init_rank(X, %dL, %d, rg)", k, win),
                  py = paste0(PY, sprintf("result = RG._hmm_init_rank(X, %d, %d, rg)", k, win)),
                  jl = paste0(JL, sprintf("result = RG._hmm_init_rank(X, %d, %d, rg)", k, win)),
                  inputs = list(X = X, rg = ridge), conds = TRUE)
      }
    } else {
      n <- pick(c(160, 300)); k <- pick(c(2, 2, 3))
      vol <- rep(rep(c(0.005, 0.02), each = pick(c(20, 60))), length.out = n)
      dd <- data.frame(date = seq.Date(as.Date("2010-01-01") + sample.int(500, 1), by = "day", length.out = n),
                       a = round(100 * exp(cumsum(rnorm(n, 0, vol))), 6))
      ty <- pick(c("filtered", "filtered", "smoothed", "viterbi")); out <- if (ty == "viterbi") "state" else pick(c("state", "probability"))
      sp <- pick(seq_len(k)); lag <- pick(c(0, 1, 3, 40))
      nq <- pick(c(1, 5, 30)); q <- dd$date[1] + sort(sample(-30:(n + 30), nq, replace = TRUE))
      form <- pick(c("date", "date", "text", "frame"))
      if (form == "date" && coin(0.3)) q[sample.int(nq, 1)] <- NA
      qs <- format(q)
      dq <- switch(form,
        date = list(r = "qd", py = "np.atleast_1d(np.array(qd, dtype='datetime64[D]'))", jl = "(qd isa AbstractVector ? qd : Union{Date,Missing}[qd])"),
        text = list(r = "format(qd)", py = "[str(x)[:10] for x in np.atleast_1d(np.array(qd, dtype='datetime64[D]'))]", jl = "string.(qd isa AbstractVector ? qd : [qd])"),
        frame = list(r = "data.frame(date = qd)", py = "pd.DataFrame({'date': np.atleast_1d(np.array(qd, dtype='datetime64[D]'))})", jl = "SL.RFrame(\"date\" => (qd isa AbstractVector ? qd : [qd]))"))
      if (form == "text") qs <- qs[!is.na(qs)]
      ms <- pick(c(1, 1, 2))
      fuzz_case(id,
        r = sprintf("h <- regime_hmm(dd, 'a', k = %dL, frequency = 'day', n_start = %dL, max_iter = 15L, seed = 3L)\nregime_states(h, %s, type = '%s', output = '%s', state_prob = %dL, lag = %dL)", k, ms, dq$r, ty, out, sp, lag),
        py = paste0(PY, sprintf("h = RG.regime_hmm(dd, 'a', k=%d, frequency='day', n_start=%d, max_iter=15, seed=3)\nresult = RG.regime_states(h, %s, type='%s', output='%s', state_prob=%d, lag=%d)", k, ms, dq$py, ty, out, sp, lag)),
        jl = paste0(JL, sprintf("h = RG.regime_hmm(dd, \"a\"; k = %d, frequency = \"day\", n_start = %d, max_iter = 15, seed = 3)\nresult = RG.regime_states(h, %s; type = \"%s\", output = \"%s\", state_prob = %d, lag = %d)", k, ms, dq$jl, ty, out, sp, lag)),
        inputs = list(dd = dd, qd = q), conds = TRUE)
    }
  } else {
    if (coin(0.5)) {
      n <- pick(c(1, 2, 5, 40)); adv <- round(rnorm(n, 0, 0.05), pick(c(2, 6, 14)))
      if (coin(0.3)) adv[sample.int(n, 1)] <- pick(c(0, 1e-13, -1e-13))
      if (coin(0.08)) adv[sample.int(n, 1)] <- NA
      fuzz_case(id, r = "SimLev:::.ls_summary(adv)",
                py = paste0(PY, "result = SE._ls_summary(np.atleast_1d(np.asarray(adv, dtype=np.float64)))"),
                jl = paste0(JL, "result = SE._ls_summary(adv isa AbstractVector ? collect(Float64, adv) : [Float64(adv)])"),
                inputs = list(adv = adv), conds = TRUE)
    } else {
      rate <- pick(c(26.375, 25, 20)); ct <- pick(list(NULL, 0, 8, 9, 0.5)); gp <- coin(0.6)
      mr <- pick(list(NULL, 14, 30, 42, 0)); is_ <- coin(0.5); so <- pick(c(5.5, 0, 5.5))
      to <- coin(0.2); who <- pick(c("simulation", "withdrawal_simulation"))
      a <- list(rate = nul3(rate), ct = nul3(ct), gp = lg3(gp), mr = nul3(mr), is = lg3(is_), so = nul3(so), to = lg3(to))
      g <- function(L) paste(vapply(a[c("rate", "ct", "gp", "mr", "is", "so")], `[[`, "", L), collapse = ", ")
      fuzz_case(id,
        r = sprintf("SimLev:::.tax_rates(%s, '%s', tariff_on = %s)", g("r"), who, a$to$r),
        py = paste0(PY, sprintf("result = SP._tax_rates(%s, '%s', tariff_on=%s)", g("py"), who, a$to$py)),
        jl = paste0(JL, sprintf("result = SL._tax_rates(%s, \"%s\"; tariff_on = %s)", g("jl"), who, a$to$jl)),
        inputs = list(), conds = TRUE)
    }
  }
}
ref_done(); ref_schreiben()

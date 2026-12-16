# tests/werkzeuge/gleichlauf/wdp_fuzz.R – Fuzz der Entnahme-Kohorten und Entnahmepfade, deren Rechnungen seit 1.7.0 im
# Kern liegen (core/slc_ent_wd.cpp: Monatsraster, Kohorten, Periodenwerte der Pfade; Pfadtage über core/slc_gka_kal.cpp; bis
# 1.6.6 rechneten die Sprachen sie je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/wdp_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul wdp_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   k  withdrawal_cohorts: Tages-, Werktags-, Wochen- und Monatsdaten 1900 bis 2090 (1 bis 600 Monate), unsortierte
#      Zeilen, doppelte Tage; Kurs mit führenden, inneren und hinteren NA, NaN, ganz NA, unzulässigen Niveaus;
#      Monatslücke und Jahresdaten; Inflation NULL, Zahl, Preisindex (mit Lücken, unzulässig), Rate p. a. (auch mit
#      Monatsfaktor <= 0); years oder periods, frequency, step, wrap, cape, base_rate (auch Kohorten von einem Monat);
#   p  withdrawal_paths auf bootstrap()-Pfaden (raw, stationary, wild): dates NULL mit start am 29.02./31. oder
#      gegebene Tage (Werktage), falsche Länge, fehlendes Datum, unsortiert; Inflation Zahl, Niveau, Rate (auch
#      Faktor <= 0), mit und ohne aux_type; cape; frequency; eine Periode; zu kurz;
#   l  withdrawal_paths aus Listen von simulation()-Ergebnissen: Inflation NULL oder Zahl, frequency, ungleiche Längen;
#   s  withdrawal_paths aus bootstrap_study() mit keep_returns und keep_aux: Inflation Zahl oder gespeicherte Faktoren.
# Warnungen und Fehler mit ihren Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261150)
ref_bereich("wdp_fuzz", alle = TRUE); ref_init("wdp_fuzz")

num <- function(v) { s <- sprintf("%.17g", v); s[s == "-0"] <- "-0.0"; s }
PY <- "import warnings\nimport numpy as np\nimport pandas as pd\nimport simlev\nfrom simlev import _ent_withdrawal as W\n"
JL <- "W = SL.Withdrawal\nB = SL.Bootstrap\n"
# Argumente als Tripel (R, Python, Julia)
A <- list(r = character(0), py = character(0), jl = character(0))
arg <- function(a, k, r, py = r, jl = r) {
  a$r <- c(a$r, sprintf("%s = %s", k, r)); a$py <- c(a$py, sprintf("%s=%s", k, py)); a$jl <- c(a$jl, sprintf("%s = %s", k, jl))
  a
}
txt <- function(a, k, v) arg(a, k, sprintf("'%s'", v), sprintf("'%s'", v), sprintf("\"%s\"", v))
lgl <- function(a, k, v) arg(a, k, if (v) "TRUE" else "FALSE", if (v) "True" else "False", if (v) "true" else "false")
zahl <- function(a, k, v) arg(a, k, num(v), num(v), num(v))
ganz <- function(a, k, v) arg(a, k, sprintf("%d", v), sprintf("%d", v), sprintf("%d", v))
kurs <- function(n, s = 0.02) 100 * exp(cumsum(rnorm(n, 0.003, s)))

# Tage der Kohortendaten: Kalender, Werktage, Wochen, Monatsenden, Monatsmitte; mm Monate ab einem Jahr 1900 ... 2090
kohorten_tage <- function(mm) {
  y0 <- sample(1900:2090 - mm %/% 12, 1); m0 <- sample.int(12, 1)
  a <- as.Date(sprintf("%04d-%02d-01", y0, m0)); e <- seq.Date(a, by = "month", length.out = mm + 1)[mm + 1] - 1
  switch(pick(c("tag", "werktag", "woche", "ende", "mitte", "ende")),
         tag = seq.Date(a, e, by = "day"),
         werktag = { x <- seq.Date(a, e, by = "day"); x[as.integer(format(x, "%u")) < 6] },
         woche = seq.Date(a + sample(0:6, 1), e, by = "week"),
         ende = seq.Date(a, by = "month", length.out = mm + 1)[-1] - 1,
         mitte = seq.Date(a + 14, by = "month", length.out = mm))
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("k", "k", "k", "k", "p", "p", "p", "l", "l", "s")[kk %% 10 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "k") {
    mm <- pick(c(2, 13, 24, 40, 120, 250, 600))
    dts <- kohorten_tage(mm)
    if (length(dts) > 2600) dts <- dts[seq_len(2600)]
    if (length(dts) > 3 && coin(0.05)) dts <- dts[format(dts, "%m") != format(dts[length(dts) %/% 2], "%m") |
                                                  format(dts, "%Y") != format(dts[length(dts) %/% 2], "%Y")]
    if (coin(0.03)) dts <- seq.Date(as.Date("1950-12-31"), by = "year", length.out = pick(c(5, 40)))
    n <- length(dts)
    if (n >= 3 && coin(0.03)) dts[2] <- dts[1]
    d <- data.frame(date = dts, px = kurs(n))
    if (n && coin(0.3)) d$px[seq_len(sample.int(n, 1) %/% pick(c(1, 3, 10)))] <- NA
    if (n && coin(0.3)) d$px[sample.int(n, min(n, pick(c(1, 5, 50))))] <- NA
    if (n && coin(0.1)) d$px[seq(sample.int(n, 1), n)] <- NA
    if (n && coin(0.05)) d$px[sample.int(n, 1)] <- pick(c(0, -2, Inf, NaN))
    if (coin(0.02)) d$px <- NA_real_
    a <- txt(A, "price", "px")
    it <- pick(c("null", "null", "zahl", "level", "rate", "rate"))
    if (it == "zahl") a <- zahl(a, "inflation", pick(c(2, -1.5, 0, 7.25, -99)))
    if (it == "level") {
      d$cpi <- 100 * cumprod(1 + rnorm(n, 0.002, 0.003))
      if (n && coin(0.3)) d$cpi[seq_len(sample.int(n, 1) %/% 3)] <- NA
      if (n && coin(0.3)) d$cpi[sample.int(n, min(n, 7))] <- NA
      if (n && coin(0.05)) d$cpi[sample.int(n, 1)] <- pick(c(0, -1, Inf))
      a <- txt(a, "inflation", "cpi")
    }
    if (it == "rate") {
      d$rt <- 2 + 3 * sin(seq_len(n) / pick(c(5, 40)))
      if (n && coin(0.3)) d$rt[seq_len(sample.int(n, 1) %/% 3)] <- NA
      if (n && coin(0.05)) d$rt[sample.int(n, 1)] <- pick(c(-1300, -100, Inf))
      a <- txt(a, "inflation", "rt"); a <- txt(a, "inflation_type", "rate_pa")
    }
    fr <- pick(c("year", "quarter", "month")); ppy <- c(year = 1, quarter = 4, month = 12)[[fr]]
    a <- txt(a, "frequency", fr)
    if (coin(0.4)) a <- txt(a, "step", pick(c("month", "year")))
    if (coin(0.25)) a <- lgl(a, "wrap", TRUE)
    mpp <- 12 / ppy; kurz <- coin(0.1)
    if (coin(0.3)) a <- ganz(a, "periods", if (coin(0.4)) 1L else
                               as.integer(if (kurz) mm else sample.int(max(1, min(30, mm %/% mpp)), 1)))
    else if (coin(0.9)) a <- ganz(a, "years", as.integer(if (kurz) pick(c(10, 50)) else sample.int(max(1, min(10, mm %/% 12)), 1)))
    if (coin(0.2)) { d$cp <- 15 + 10 * sin(seq_len(n) / 30); a <- txt(a, "cape", "cp") }
    if (coin(0.15)) { d$br <- round(2 + sin(seq_len(n) / 50), 2); a <- txt(a, "base_rate", "br") }
    if (n >= 3 && coin(0.1)) { d <- d[sample.int(n), , drop = FALSE]; rownames(d) <- NULL }
    fuzz_case(id,
      r = sprintf("withdrawal_cohorts(d, %s)", paste(a$r, collapse = ", ")),
      py = paste0(PY, sprintf("result = W.withdrawal_cohorts(d, %s)", paste(a$py, collapse = ", "))),
      jl = paste0(JL, sprintf("result = W.withdrawal_cohorts(d; %s)", paste(a$jl, collapse = ", "))),
      inputs = list(d = d), conds = TRUE)
  } else if (art == "p") {
    nb <- pick(c(300, 700, 1200))
    db <- data.frame(us = 100 * cumprod(c(1, 1 + rnorm(nb, 3e-4, 0.01))), cpi = 100 * 1.02^((0:nb) / 365),
                     infl = 2 + sin((0:nb) / 60), zins = 2 + sin((0:nb) / 40), cp = 20 + 5 * cos((0:nb) / 90))
    if (coin(0.05)) db$zins[sample.int(nb, 3)] <- -1300
    if (coin(0.05)) db$cpi[sample.int(nb, 1)] <- -5
    at <- coin(0.5)
    me <- pick(c("raw", "stationary", "stationary", "wild"))
    pl <- if (me == "wild") nb else pick(c(100, 400, 800, 1500)); np_ <- pick(1:4); sd <- sample.int(1000, 1)
    cfg_r <- sprintf("bootstrap_config(c(us = 'us'), aux = c(cpi = 'cpi', infl = 'infl', zins = 'zins', cp = 'cp'), input = 'prices'%s)",
                     if (at) ", aux_type = c(infl = 'rate', cpi = 'level')" else "")
    cfg_p <- sprintf("simlev.bootstrap_config({'us': 'us'}, aux={'cpi': 'cpi', 'infl': 'infl', 'zins': 'zins', 'cp': 'cp'}, input='prices'%s)",
                     if (at) ", aux_type={'infl': 'rate', 'cpi': 'level'}" else "")
    cfg_j <- sprintf("SL.bootstrap_config((us = \"us\",), aux = (cpi = \"cpi\", infl = \"infl\", zins = \"zins\", cp = \"cp\"), input = \"prices\"%s)",
                     if (at) ", aux_type = (infl = \"rate\", cpi = \"level\")" else "")
    par_r <- if (me == "stationary") ", params = list(L = 40)" else ""
    par_p <- if (me == "stationary") ", params={'L': 40}" else ""
    par_j <- if (me == "stationary") ", params = (L = 40,)" else ""
    b_r <- sprintf("b <- suppressWarnings(bootstrap(db, %s, '%s', n = %d%s, path_length = %d, seed = %d, progress = FALSE))\n",
                   cfg_r, me, np_, par_r, pl, sd)
    b_p <- sprintf("with warnings.catch_warnings():\n    warnings.simplefilter('ignore')\n    b = simlev.bootstrap(db, %s, method='%s', n=%d%s, path_length=%d, seed=%d, progress=False)\n",
                   cfg_p, me, np_, par_p, pl, sd)
    b_j <- sprintf("b = B._quiet(() -> SL.bootstrap(db, %s, \"%s\"; n = %d%s, path_length = %d, seed = %d, progress = false))\n",
                   cfg_j, me, np_, par_j, pl, sd)
    a <- txt(A, "column", "us")
    fr <- pick(c("year", "quarter", "month", "month")); a <- txt(a, "frequency", fr)
    iv <- pick(c("null", "zahl", "cpi", "infl", "zins", "zins"))
    if (iv == "zahl") a <- zahl(a, "inflation", pick(c(2, -3, 0, 12.5)))
    if (iv %in% c("cpi", "infl", "zins")) a <- txt(a, "inflation", iv)
    if (iv %in% c("infl", "zins") && coin(0.6)) a <- txt(a, "inflation_type", "rate_pa")
    if (iv == "cpi" && coin(0.3)) a <- txt(a, "inflation_type", "level")
    if (coin(0.25)) a <- txt(a, "cape", "cp")
    nr <- pl + 1
    dv <- pick(c("null", "null", "start", "tage", "tage", "falsch"))
    if (dv == "start") a <- txt(a, "start", pick(c("2000-02-29", "2001-01-31", "1999-08-31", "1960-03-15", "2099-12-31")))
    if (dv %in% c("tage", "falsch")) {
      z0 <- as.numeric(as.Date("1980-01-01")) + sample(0:20000, 1)
      z <- z0 + cumsum(sample(c(1, 1, 1, 3), nr, TRUE))
      if (coin(0.3)) z <- z0 + seq(0, by = pick(c(7, 30, 365)), length.out = nr)
      if (dv == "falsch") {
        switch(pick(c("laenge", "na", "na_laenge", "sortiert")),
               laenge = { z <- z[seq_len(max(1, nr - pick(c(1, 50))))] },
               na = { z[sample.int(nr, 1)] <- NA },
               na_laenge = { z <- z[seq_len(max(2, nr %/% 2))]; z[1] <- NA },
               sortiert = { z[c(1, 2)] <- z[c(2, 1)] })
      }
      zr <- sprintf("as.Date(c(%s), origin = '1970-01-01')", paste(ifelse(is.na(z), "NA", sprintf("%d", as.integer(z))), collapse = ", "))
      zp <- sprintf("np.array([%s], dtype='datetime64[D]')", paste(ifelse(is.na(z), "'NaT'", sprintf("'%s'", format(as.Date(z, origin = "1970-01-01")))), collapse = ", "))
      zj <- sprintf("Union{Missing, Date}[%s]", paste(ifelse(is.na(z), "missing", sprintf("Date(1970, 1, 1) + Day(%d)", as.integer(z))), collapse = ", "))
      a <- arg(a, "dates", zr, zp, zj)
    }
    fuzz_case(id,
      r = paste0(b_r, sprintf("withdrawal_paths(b, %s)", paste(a$r, collapse = ", "))),
      py = paste0(PY, b_p, sprintf("result = W.withdrawal_paths(b, %s)", paste(a$py, collapse = ", "))),
      jl = paste0(JL, b_j, sprintf("result = W.withdrawal_paths(b; %s)", paste(a$jl, collapse = ", "))),
      inputs = list(db = db), conds = TRUE)
  } else if (art == "l") {
    n <- pick(c(200, 500, 900)); z0 <- as.numeric(as.Date("1995-01-01")) + sample(0:9000, 1)
    d <- data.frame(date = as.Date(z0 + seq(0, length.out = n, by = pick(c(1, 1, 2))), origin = "1970-01-01"))
    d$ETF <- kurs(n, 0.01)
    k <- pick(1:3); kurz <- k >= 2 && coin(0.05)
    a <- list(r = character(0), py = character(0), jl = character(0))
    fr <- pick(c("year", "quarter", "month")); a <- txt(a, "frequency", fr)
    if (coin(0.6)) a <- zahl(a, "inflation", pick(c(2, -1, 0, 4.5)))
    sims <- sprintf("r%d", seq_len(k))
    pre_r <- "st <- create_strategy(ETF = asset_config('etf', 'bnh', spread = 0))\n"
    pre_p <- "st = simlev.create_strategy(ETF=simlev.asset_config(asset_class='etf', trading='bnh', spread=0))\n"
    pre_j <- "st = SL.create_strategy(ETF = SL.asset_config(\"etf\", \"bnh\", spread = 0))\n"
    for (i in seq_len(k)) {
      dca <- i %% 2 == 0; rows <- if (kurz && i == k) n - 10 else n
      pre_r <- paste0(pre_r, sprintf("r%d <- simulation(d[1:%d, ], st, start_value = 1000%s)\n", i, rows,
                                     if (dca) ", dca = dca_plan(value = 500, span = 1)" else ""))
      pre_p <- paste0(pre_p, sprintf("r%d = simlev.simulation(d.iloc[:%d], st, start_value=1000%s)\n", i, rows,
                                     if (dca) ", dca=simlev.dca_plan(value=500, span=1)" else ""))
      pre_j <- paste0(pre_j, sprintf("r%d = SL.simulation(SL.rows(d, 1:%d), st; start_value = 1000%s)\n", i, rows,
                                     if (dca) ", dca = SL.dca_plan(value = 500, span = 1)" else ""))
    }
    fuzz_case(id,
      r = paste0(pre_r, sprintf("withdrawal_paths(list(%s), %s)", paste(sims, collapse = ", "), paste(a$r, collapse = ", "))),
      py = paste0(PY, pre_p, sprintf("result = W.withdrawal_paths([%s], %s)", paste(sims, collapse = ", "), paste(a$py, collapse = ", "))),
      jl = paste0(JL, pre_j, sprintf("result = W.withdrawal_paths([%s]; %s)", paste(sims, collapse = ", "), paste(a$jl, collapse = ", "))),
      inputs = list(d = d), conds = TRUE)
  } else {
    nb <- pick(c(400, 800))
    db <- data.frame(us = 100 * cumprod(c(1, 1 + rnorm(nb, 3e-4, 0.01))), cpi = 100 * 1.02^((0:nb) / 365),
                     zins = 2 + sin((0:nb) / 40))
    kr <- pick(c("year", "quarter", "month")); ka <- pick(c("cpi", "zins")); sd <- sample.int(1000, 1)
    pl <- pick(c(500, 800))
    s_r <- sprintf("st <- suppressWarnings(bootstrap_study(db, bootstrap_config(c(us = 'us'), aux = c(cpi = 'cpi', zins = 'zins'), input = 'prices'), 'stationary', n = 2, params = list(L = 50), path_length = %d, seed = %d, progress = FALSE, keep_returns = '%s', keep_aux = '%s', strategies = list(a = create_strategy(us = asset_config('etf', 'bnh', spread = 0.1)))))\n", pl, sd, kr, ka)
    s_p <- sprintf("with warnings.catch_warnings():\n    warnings.simplefilter('ignore')\n    st = simlev.bootstrap_study(db, simlev.bootstrap_config({'us': 'us'}, aux={'cpi': 'cpi', 'zins': 'zins'}, input='prices'), 'stationary', n=2, params={'L': 50}, path_length=%d, seed=%d, progress=False, keep_returns='%s', keep_aux='%s', strategies={'a': simlev.create_strategy(us=simlev.asset_config(asset_class='etf', trading='bnh', spread=0.1))})\n", pl, sd, kr, ka)
    s_j <- sprintf("st = B._quiet(() -> SL.bootstrap_study(db, SL.bootstrap_config((us = \"us\",), aux = (cpi = \"cpi\", zins = \"zins\"), input = \"prices\"), \"stationary\"; n = 2, params = (L = 50,), path_length = %d, seed = %d, progress = false, keep_returns = \"%s\", keep_aux = \"%s\", strategies = (a = SL.create_strategy(us = SL.asset_config(\"etf\", \"bnh\", spread = 0.1)),)))\n", pl, sd, kr, ka)
    a <- list(r = character(0), py = character(0), jl = character(0))
    iv <- pick(c("null", "zahl", "aux"))
    if (iv == "zahl") a <- zahl(a, "inflation", pick(c(2, -0.5, 3.25)))
    if (iv == "aux") a <- txt(a, "inflation", ka)
    rr <- if (length(a$r)) paste0(", ", paste(a$r, collapse = ", ")) else ""
    rp <- if (length(a$py)) paste0(", ", paste(a$py, collapse = ", ")) else ""
    rj <- if (length(a$jl)) paste0("; ", paste(a$jl, collapse = ", ")) else ""
    fuzz_case(id,
      r = paste0(s_r, sprintf("withdrawal_paths(st%s)", rr)),
      py = paste0(PY, s_p, sprintf("result = W.withdrawal_paths(st%s)", rp)),
      jl = paste0(JL, s_j, sprintf("result = W.withdrawal_paths(st%s)", rj)),
      inputs = list(db = db), conds = TRUE)
  }
}
ref_done(); ref_schreiben()

# tests/werkzeuge/gleichlauf/ind_fuzz.R – Zufallsfamilie ind (seit 1.6.6; seit 1.6.6 alle Methoden von
# indicator_ma und indicator_rolling, dazu indicator_quantile, indicator_correlation, indicator_regression mit y als
# Vektor bzw. Spalte, cumulative, log und ppy; seit 1.6.6 in der Hälfte der Fälle i00001 … indicator_distance …
# indicator_stop; seit 1.6.6 zweiter Teil j00001 … mit indicator_sar, _ichimoku, _aroon, _adx, _efficiency, _drawdown,
# _sharpe, eigene Startwerte; seit 1.6.6 dritter Teil k00001 … mit indicator_adaptive_ma, _filter, _trend_mode, _cog,
# eigene Startwerte, Teil i und j unverändert; seit 1.6.6 vierter Teil l00001 … in ind_fuzz_i3c.R): Indikatorbibliothek im Kern (core/indicator_core_impl.h) und series_trading_days; Werte
# als Hex (ref_tools.R), Meldungen und Hinweise zeichengleich.
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/ind_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle als Modul ind_fuzz: 60 % Vektor (Länge 0 bis 3 000, Kurse, Renditen, konstante Abschnitte, ±0,
# NA/NaN/±Inf an zufälligen Stellen und als Block, führende NA, zufällige Maske trading in einem Teil der Fälle), 40 %
# Tabelle (Kalender-, Werktags-, Mo–Sa- und lückenhafte Daten, Jahre 1950 bis 2080, Attribut filled in einem Teil der Fälle,
# trading_days auto/filled/all, eine bis drei Spalten); Fenster 1 bis 400 und größer als die Reihe, alle Methoden und
# Starts, lambda, gelegentlich ungültige Argumente (Meldungen). Ergebnis je Fall list(Wert, Hinweise).
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): mit dem aktuellen R als Orakel (wie date_fuzz und rbase_fuzz;
# eine Referenz der Vorversion gibt es für die neuen Funktionen nicht), Python und Julia mit vergleich.py/vergleich.jl.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261125)
ref_bereich("ind_fuzz", alle = TRUE); ref_init("ind_fuzz")

lit <- function(v, L) {
  if (inherits(v, "roh")) return(unclass(v)[[L]])
  if (is.logical(v)) return(switch(L, r = if (v) "TRUE" else "FALSE", py = if (v) "True" else "False", jl = if (v) "true" else "false"))
  if (is.character(v)) return(if (L == "jl") sprintf("\"%s\"", v) else sprintf("'%s'", v))
  sprintf("%.17g", v)
}
argtxt <- function(a, L) {
  if (!length(a)) return("")
  nm <- names(a); if (L == "py") nm[nm == "lambda"] <- "lambda_"
  paste(sprintf(switch(L, r = ", %s = %s", py = ", %s=%s", jl = "%s = %s"), nm, vapply(a, lit, "", L = L)),
        collapse = if (L == "jl") ", " else "")
}
reihe <- function(n) {
  if (n == 0) return(numeric(0))
  v <- switch(pick(1:4),
              round(runif(1, 1, 500) * cumprod(1 + rnorm(n, 2e-4, 0.015)), pick(c(2, 4, 8))),
              rnorm(n, 0, pick(c(1e-3, 1, 100))),
              round(pick(c(1e4, 1e6)) + cumsum(rnorm(n, 0, 1e-3)), 6),
              rep(pick(c(0, 1, 100, -3)), n) + c(rep(0, n %/% 2), sample(c(0, 1), n - n %/% 2, TRUE)))
  if (coin(0.15)) v[sample.int(n, max(1, n %/% 10))] <- pick(list(0, -0))
  if (coin(0.3)) v[sample.int(n, max(1, n %/% 20))] <- NA
  if (coin(0.15)) v[sample.int(n, 1)] <- NaN
  if (coin(0.1)) v[sample.int(n, 1)] <- pick(list(Inf, -Inf))
  if (coin(0.15)) { s <- sample.int(n, 1); v[s:min(n, s + sample.int(30, 1))] <- NA }
  if (coin(0.1)) v[seq_len(sample.int(n, 1))] <- NA
  v
}
# y als Code (Vektor y der Eingaben) bzw. Spaltenname (Tabelle)
Y <- structure(list(r = "y", py = "y", jl = "y"), class = "roh")
# seit 1.6.6: Momentum, Volatilität, Bänder, Stopps (Hälfte der Fälle)
argumente_i2 <- function(n_len, spalten = NULL) {
  fn <- pick(c("indicator_distance", "indicator_macd", "indicator_trix", "indicator_roc", "indicator_rsi",
               "indicator_stochastic", "indicator_connors_rsi", "indicator_tsi", "indicator_cci", "indicator_schaff",
               "indicator_volatility", "indicator_atr", "indicator_bands", "indicator_stop"))
  n <- pick(list(1, 2, 3, 5, 10, 20, 50, 200, max(1, n_len), n_len + 1))
  n2 <- function() max(2, n)
  mas <- c("sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median")
  a <- list()
  switch(fn,
    indicator_distance = {
      a$n <- n; a$unit <- pick(c("return", "ratio", "vol")); a$ma <- pick(mas)
      if (a$ma == "hma") a$n <- n2()
      if (a$unit == "vol" && coin(0.4)) a$vol_n <- pick(list(1, 3, 10))
      if (a$ma %in% c("tillson_gd", "tillson") && coin(0.5)) a$v <- pick(list(0, 0.5, 0.7, 1))
    },
    indicator_macd = {
      f <- pick(list(2, 3, 12)); a$fast <- f; a$slow <- f + pick(list(1, 3, 14)); a$signal <- pick(list(1, 2, 9))
      if (coin(0.4)) a$scale <- pick(c("price", "percent"))
      if (coin(0.4)) a$ma <- pick(c("ema", "sma", "wilder"))
      if (coin(0.2)) a <- a[c("scale", "ma")[c("scale", "ma") %in% names(a)]]
    },
    indicator_trix = { a$n <- n; a$signal <- pick(list(1, 3, 9)); if (coin(0.2)) a$n <- NULL },
    indicator_roc = {
      a$n <- n; if (coin(0.6)) a$type <- pick(c("return", "log", "diff", "sign"))
      if (n > 1 && coin(0.3)) a$skip <- pick(list(0, 1, n - 1))
      if (!is.null(spalten) && coin(0.5)) { a$unit <- pick(c("rows", "days", "months")); if (a$unit == "months") a$n <- pick(list(1, 2, 12)) }
    },
    indicator_rsi = {
      a$method <- pick(c("wilder", "cutler", "chande", "ehlers"))
      if (a$method == "ehlers") { if (coin(0.6)) a$gamma <- pick(list(0, 0.5, 0.8, 0.95)) } else a$n <- n
    },
    indicator_stochastic = {
      a$n <- n2(); a$scale <- pick(c("percent", "williams"))
      if (a$scale == "percent") { if (coin(0.5)) a$smooth_k <- pick(list(1, 3)); if (coin(0.5)) a$smooth_d <- pick(list(1, 3)) }
      if (coin(0.3)) { a$source <- "rsi"; if (coin(0.5)) a$rsi_n <- pick(list(2, 14)) }
    },
    indicator_connors_rsi = { a$n_rsi <- pick(list(2, 3)); a$n_streak <- pick(list(1, 2)); a$n_rank <- pick(list(1, 5, 20, 100)) },
    indicator_tsi = { a$long <- pick(list(2, 5, 25)); a$short <- pick(list(1, 3, 13)); a$signal <- pick(list(1, 3, 7)) },
    indicator_cci = { a$n <- n2(); if (coin(0.3)) a$c <- pick(list(0.015, 0.02, 1)) },
    indicator_schaff = { f <- pick(list(2, 5, 23)); a$fast <- f; a$slow <- f + pick(list(1, 5, 27)); a$cycle <- pick(list(1, 3, 10))
      if (coin(0.3)) a$factor <- pick(list(0.25, 0.5, 1)) },
    indicator_volatility = {
      a$method <- pick(c("close", "ewma", "chaikin"))
      if (a$method == "close") a$n <- n2()
      if (a$method == "chaikin") { a$n <- n; a$roc_n <- pick(list(1, 3, 10)) }
      if (a$method == "ewma" && coin(0.5)) a$lambda <- pick(list(0.5, 0.94, 0.99))
      if (a$method != "chaikin" && (is.null(spalten) || coin(0.3))) a$ppy <- pick(list(252, 365.25, 12))
      if (coin(0.3)) { a$output <- "percentile"; if (coin(0.5)) a$regime_n <- pick(list(1, 5, 50)) }
    },
    indicator_atr = { a$output <- pick(c("atr", "tr", "natr")); if (a$output != "tr") a$n <- n },
    indicator_bands = {
      a$type <- pick(c("bollinger", "keltner", "donchian", "envelope"))
      a$n <- if (a$type == "bollinger") n2() else n
      if (a$type %in% c("bollinger", "keltner", "envelope") && (a$type == "envelope" || coin(0.4))) {
        a$ma <- pick(mas); if (a$ma == "hma") a$n <- n2()
      }
      if (a$type != "donchian" && (a$type == "envelope" || coin(0.4))) a$k <- pick(list(0, 0.05, 1, 2))
      if (a$type == "keltner" && coin(0.4)) a$atr_n <- pick(list(1, 5))
      if (coin(0.3)) a$lag <- pick(list(0, 1, 3))
    },
    indicator_stop = { a$type <- pick(c("chandelier", "supertrend")); a$n <- n; if (coin(0.5)) a$k <- pick(list(0.5, 1, 3)) })
  if (coin(0.04) && length(a)) a[[pick(names(a))]] <- pick(list(0, -1, 2.5, "x", TRUE, 1))
  list(fn = fn, a = a)
}
argumente <- function(n_len, spalten = NULL) {
  if (coin(0.5)) return(argumente_i2(n_len, spalten))
  fn <- pick(c("indicator_ma", "indicator_ma", "indicator_rolling", "indicator_quantile", "indicator_correlation",
               "indicator_regression"))
  n <- pick(list(1, 2, 3, 5, 10, 20, 50, 200, 400, max(1, n_len), n_len + 1))
  a <- list(n = n)
  yy <- if (is.null(spalten)) Y else pick(spalten)
  if (fn == "indicator_ma") {
    m <- pick(c("sma", "ema", "wilder", "wma", "alma", "dema", "tema", "tillson_gd", "tillson", "hma", "zlema", "median"))
    if (coin(0.8) || !(m %in% c("sma", "ema", "wilder"))) a$method <- m
    if (m %in% c("ema", "wilder", "dema", "tema", "tillson_gd", "tillson", "zlema") && coin(0.4))
      a$start <- pick(c("sma", "first"))
    if (m == "ema" && coin(0.3)) {
      a$lambda <- pick(list(0.94, 0.5, 0.97, 1 - 1 / n, 0.1))
      if (identical(a$start, "first") && coin(0.8)) a$n <- NULL
    }
    if (m %in% c("tillson_gd", "tillson") && coin(0.5)) a$v <- pick(list(0, 0.5, 0.7, 1, -0.3, 1.5))
    if (m == "alma" && coin(0.5)) { a$offset <- pick(list(0, 0.5, 0.85, 1)); a$sigma <- pick(list(1, 6, 0.5)) }
    if (m == "zlema" && coin(0.5)) {
      a$zlema_form <- pick(c("integer_lag", "fractional_lag"))
      if (a$zlema_form == "fractional_lag" && identical(a$start, "first") && coin(0.7)) a$start <- NULL
    }
    if (m == "hma" && a$n < 2 && coin(0.8)) a$n <- 2
  } else if (fn == "indicator_rolling") {
    s <- pick(c("sum", "mean", "min", "max", "range", "var", "sd", "zscore", "wilder_sum"))
    a$stat <- s
    if (s %in% c("var", "sd", "zscore")) { a$sample <- coin(0.5); if (a$n < 2 && coin(0.8)) a$n <- 2 }
    if (s %in% c("var", "sd") && coin(0.15)) a$sample <- NULL   # Standard TRUE (TTR)
    if (s %in% c("sum", "mean", "min", "max") && coin(0.3)) a$cumulative <- coin(0.8)
  } else if (fn == "indicator_quantile") {
    s <- pick(c("median", "quantile", "mad", "percent_rank"))
    a$stat <- s
    if (s == "quantile" && coin(0.8)) a$prob <- pick(list(0, 0.1, 0.25, 0.5, 0.9, 1, 1 / 3))
    if (s == "mad" && coin(0.3)) a$constant <- pick(list(1, 1.4826, 2.5))
    if (s == "percent_rank") {
      if (coin(0.5)) a$ties <- pick(c("half", "below"))
      if (coin(0.5)) a$current <- pick(c("include", "exclude"))
    }
  } else if (fn == "indicator_correlation") {
    a$y <- yy
    if (coin(0.6)) a$output <- pick(c("cor", "cov"))
    if (a$n < 2 && coin(0.8)) a$n <- 2
  } else {
    o <- pick(c("value", "forecast", "angle", "t", "slope", "intercept", "r2", "cor", "clenow"))
    a$output <- o
    if (o %in% c("t", "slope", "intercept", "r2", "cor") && coin(0.4)) a$y <- yy
    if (o != "clenow" && coin(0.15)) a$log <- coin(0.7)
    if (o == "clenow" && (is.null(spalten) || coin(0.3)) && coin(0.85)) a$ppy <- pick(list(252, 365.25, 12))
    if (a$n < 3 && coin(0.8)) a$n <- 3
  }
  if (coin(0.12) && !(fn == "indicator_rolling" && identical(a$stat, "zscore")) &&
      !(fn == "indicator_regression" && a$output %in% c("t", "r2"))) a$n <- NULL   # Standards
  if (coin(0.04)) a[[pick(names(a))]] <- pick(list(0, -1, 2.5, "x", TRUE, 1))
  list(fn = fn, a = a)
}
datum <- function(n) {
  start <- as.Date("1950-01-01") + sample(0:47000, 1)
  art <- pick(1:4)
  step <- switch(art, rep(1, n), NULL, sample(c(1, 1, 1, 2, 5), n, TRUE), NULL)
  if (is.null(step)) {   # Werktage (Mo–Fr) bzw. Mo–Sa ohne Sonntage (Samstagshandel)
    d <- start + 0:(2 * n + 10); d <- d[as.integer(format(d, "%u")) <= (if (art == 4) 6 else 5)][seq_len(n)]
    return(d)
  }
  start + cumsum(step) - step[1]
}

# seit 1.6.6: Argumente der Trend-, Regime- und Drawdown-Funktionen (zweiter Teil, Kennungen j…); Kurse für Drawdown und Sharpe meist >= 0
argumente_i3a <- function(n_len, spalten = NULL) {
  fn <- pick(c("indicator_sar", "indicator_ichimoku", "indicator_aroon", "indicator_adx", "indicator_efficiency",
               "indicator_drawdown", "indicator_drawdown", "indicator_sharpe"))
  nn <- function() pick(list(1, 2, 3, 5, 9, 14, 26, 52, 200, max(1, n_len), n_len + 1))
  a <- list()
  if (fn == "indicator_sar") {
    if (coin(0.4)) a$af_start <- pick(list(0.02, 0.01, 0.1, 0.25))
    if (coin(0.4)) a$af_step <- pick(list(0, 0.02, 0.005, 0.1))
    if (coin(0.4)) a$af_max <- pick(list(0.2, 0.1, 0.5, 1))
  } else if (fn == "indicator_ichimoku") {
    for (k in c("tenkan", "kijun", "senkou")) if (coin(0.5)) a[[k]] <- nn()
  } else if (fn %in% c("indicator_aroon", "indicator_adx")) {
    if (coin(0.8)) a$n <- nn()
  } else if (fn == "indicator_efficiency") {
    a$type <- pick(c("dreiss", "kaufman", "white"))
    if (coin(0.8)) a$n <- nn()
    if (a$type == "dreiss" && identical(a$n, 1) && coin(0.8)) a$n <- 2
  } else if (fn == "indicator_drawdown") {
    o <- pick(c("depth", "duration", "max", "ulcer", "vix_fix"))
    if (coin(0.8) || o != "depth") a$output <- o
    if (coin(0.4)) a$window <- nn()
    if (o == "ulcer" || (o == "max" && coin(0.7))) a$n <- nn()
  } else {
    a$n <- nn(); if (a$n < 2 && coin(0.8)) a$n <- 2
    if (coin(0.5)) a$method <- pick(c("sharpe", "sortino"))
    a$rf <- pick(list(0, 0.02, 0.03125, -0.5, 1))
    if (is.null(spalten) || coin(0.3)) a$ppy <- pick(list(252, 12, 365.25))
  }
  if (length(a) && coin(0.04)) a[[pick(names(a))]] <- pick(list(0, -1, 2.5, "x", TRUE, 1))
  list(fn = fn, a = a)
}
# seit 1.6.6: Argumente der Ehlers-Funktionen (dritter Teil, Kennungen k…; Argumente aus
# tests/werkzeuge/gleichlauf/ind_fuzz_i3b.R)
source("tests/werkzeuge/gleichlauf/ind_fuzz_i3b.R")
kurse_i3a <- function(v, fn) {
  if (!(fn %in% c("indicator_drawdown", "indicator_sharpe")) || !coin(0.85)) return(v)
  v <- abs(v)
  if (fn == "indicator_sharpe") v <- v + 0.5
  v
}

for (fall in seq_len(3L * N)) {   # Teile i (bis I2), j (I3a), k (seit 1.6.6) mit eigenen Startwerten
  teil <- (fall - 1L) %/% N; kk <- (fall - 1L) %% N + 1L
  i3a <- teil == 1L; i3b <- teil == 2L
  set.seed(if (i3b) seed0 + 1000000L + kk else if (i3a) seed0 + 500000L + kk else seed0 + kk)
  if (coin(0.6)) {
    m <- pick(c(0, 1, 2, 7, 30, 100, 400, 1500, 3000))
    x <- reihe(m)
    g <- if (i3b) argumente_i3b(m) else if (i3a) argumente_i3a(m) else argumente(m)
    if (i3a) x <- kurse_i3a(x, g$fn)
    if (!is.null(g$a$y)) x_y <- if (coin(0.95)) reihe(m) else reihe(m + 1)
    tr <- if (m > 0 && coin(0.25)) sample(c(TRUE, TRUE, TRUE, FALSE), m, TRUE) else NULL
    ex <- if (!is.null(tr)) list(trading = tr) else list()
    if (coin(0.1)) g$a$trading_days <- pick(c("all", "auto"))
    inp <- c(list(x = x), ex, if (!is.null(g$a$y)) list(y = x_y))
    ta_r <- if (!is.null(tr)) ", trading = trading" else ""
    ta_p <- if (!is.null(tr)) ", trading=np.atleast_1d(np.asarray(trading, dtype=bool))" else ""
    ta_j <- if (!is.null(tr)) "trading = Bool.(trading)" else ""
    cr <- sprintf("%s(x%s%s)", g$fn, argtxt(g$a, "r"), ta_r)
    cp <- sprintf("simlev.%s(x%s%s)", g$fn, argtxt(g$a, "py"), ta_p)
    kw_j <- c(argtxt(g$a, "jl"), ta_j); kw_j <- kw_j[nzchar(kw_j)]   # ohne Argumente (Standards) kein leeres "; ,"
    cj <- sprintf("SL.%s(x%s)", g$fn, if (length(kw_j)) paste0("; ", paste(kw_j, collapse = ", ")) else "")
  } else {
    m <- pick(c(1, 3, 20, 120, 600))
    d <- data.frame(date = datum(m))
    k <- pick(1:3); nm <- c("spx", "dax", "gld")[seq_len(k)]
    for (s in nm) d[[s]] <- reihe(m)
    if (coin(0.3) && m > 2) for (s in nm) { w <- as.integer(format(d$date, "%u")) >= 6; for (i in which(w)[which(w) > 1]) d[[s]][i] <- d[[s]][i - 1] }
    fl <- if (coin(0.35)) sample(c(FALSE, FALSE, FALSE, TRUE), m, TRUE) else NULL
    g <- if (i3b) argumente_i3b(m, nm) else if (i3a) argumente_i3a(m, nm) else argumente(m, nm)
    if (i3a) for (s in nm) d[[s]] <- kurse_i3a(d[[s]], g$fn)
    g$a$columns <- NULL
    if (coin(0.4)) g$a$trading_days <- pick(c("auto", "filled", "all"))
    inp <- c(list(d = d), if (!is.null(fl)) list(fl = fl))
    cols_r <- sprintf("c(%s)", paste0("'", nm, "'", collapse = ", ")); cols_p <- sprintf("[%s]", paste0("'", nm, "'", collapse = ", "))
    cols_j <- sprintf("[%s]", paste0("\"", nm, "\"", collapse = ", "))
    pre_r <- if (!is.null(fl)) sprintf("attr(d, 'filled') <- matrix(rep(fl, %d), ncol = %d, dimnames = list(NULL, %s))\n", k, k, cols_r) else ""
    pre_p <- if (!is.null(fl)) sprintf("d = d.copy()\nd.attrs['filled'] = pd.DataFrame({c: np.atleast_1d(np.asarray(fl, dtype=bool)) for c in %s})\n", cols_p) else ""
    pre_j <- if (!is.null(fl)) sprintf("d = deepcopy(d)\nSL.attrs(d)[\"filled\"] = SL.RFrame(%s...)\n", sprintf("[c => Bool.(fl) for c in %s]", cols_j)) else ""
    if (coin(0.15)) {
      cr <- sprintf("%sseries_trading_days(d, '%s'%s)", pre_r, nm[1], if (!is.null(g$a$trading_days)) sprintf(", trading_days = '%s'", g$a$trading_days) else "")
      cp <- sprintf("%sr = simlev.series_trading_days(d, '%s'%s)", pre_p, nm[1], if (!is.null(g$a$trading_days)) sprintf(", trading_days='%s'", g$a$trading_days) else "")
      cj <- sprintf("%sr = SL.series_trading_days(d, \"%s\"%s)", pre_j, nm[1], if (!is.null(g$a$trading_days)) sprintf("; trading_days = \"%s\"", g$a$trading_days) else "")
      cr <- sub("series_trading_days", "r <- series_trading_days", cr, fixed = TRUE)
    } else {
      cr <- sprintf("%sr <- %s(d%s, columns = %s); list(r, as.data.frame(attr(r, 'filled')))", pre_r, g$fn, argtxt(g$a, "r"), cols_r)
      cp <- sprintf("%sr = simlev.%s(d%s, columns=%s); r = [r, r.attrs['filled']]", pre_p, g$fn, argtxt(g$a, "py"), cols_p)
      kw_t <- c(argtxt(g$a, "jl"), sprintf("columns = %s", cols_j)); kw_t <- kw_t[nzchar(kw_t)]   # seit 1.6.6: ohne Argumente kein "; ,"
      cj <- sprintf("%sr = SL.%s(d; %s); r = Any[r, SL.attrs(r)[\"filled\"]]", pre_j, g$fn, paste(kw_t, collapse = ", "))
    }
  }
  # Ergebnis mit den Hinweisen (message) als Zeilen
  if (!grepl("^r <-|\nr <-", cr) && !grepl("; list\\(r", cr)) cr <- paste0("r <- ", cr)
  rr <- sprintf("m <- character(0)\nr <- withCallingHandlers({%s}, message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\nlist(r, m)", cr)
  pz <- strsplit(cp, "\n", fixed = TRUE)[[1]]; lz <- pz[length(pz)]; pz <- pz[-length(pz)]
  if (!grepl("^r = ", lz)) lz <- paste0("r = ", lz)
  rp <- paste0("import io, contextlib\nimport numpy as np\nimport pandas as pd\n", paste0(pz, "\n", collapse = ""),
               "buf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    ", gsub("; ", "\n    ", lz, fixed = TRUE),
               "\nresult = [r, buf.getvalue().splitlines()]")
  jz <- strsplit(cj, "\n", fixed = TRUE)[[1]]; lj <- jz[length(jz)]; jz <- jz[-length(jz)]
  if (!grepl("^r = ", lj)) lj <- paste0("r = ", lj)
  rj <- paste0(paste0(jz, "\n", collapse = ""), "m = mktemp() do path, io\n    redirect_stderr(io) do\n        global ",
               gsub("; r = ", "\n        global r = ", lj, fixed = TRUE),
               "\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = Any[r, m]")
  fuzz_case(sprintf("%s%05d", c("i", "j", "k")[teil + 1L], kk), r = rr, py = rp, jl = rj, inputs = inp)
}
source("tests/werkzeuge/gleichlauf/ind_fuzz_i3c.R")   # seit 1.6.6: Teil l… (eigene Datei)
ref_done(); ref_schreiben()

# =============================================================================
#  ind_indicators.R  --  Indikatorbibliothek (seit 1.6.6: Geruest und Durchstich: Bausteine und
#                    Glaettung, indicator_quantile, indicator_correlation, indicator_regression: Trend,
#                    Regime, Drawdown, indicator_sar, _ichimoku, _aroon, _adx, _efficiency, _drawdown, _sharpe)
# -----------------------------------------------------------------------------
#  Seit 1.6.6: Momentum, Volatilitaet, Baender, Stopps (indicator_distance ... indicator_stop, Kerne
#  core/slk_ind_mom.h und core/slk_ind_vol.h), Regeln zwischen Argumenten und Kurse > 0 mit Meldungen i2.*.
#  Familie indicator_*: Indikatoren auf Schlusskursen nach dem Erfinder, gerechnet auf
#  Handelstagen im gemeinsamen Kern core/slk_ind_core.h (.Call C_ind_mask, C_ind_run). Diese
#  Datei rechnet nichts: .ind_call prueft die Argumente gegen die Spezifikation .IND_SPEC (R/indicators_spec.R,
#  erzeugt aus core/indikatoren.tsv) in fester Reihenfolge (gleiche erste Meldung in R, Python und Julia), setzt
#  NULL als NaN-Platz, erkennt die Eingabeform (Vektor bzw. data + columns), gibt die Hinweise zu Handelstagen und
#  zu Ergebnissen nur aus NA aus und baut die Ausgabe (Vektor bzw. Tabelle mit Spalten <spalte> oder
#  <spalte>.<ausgabe> und Attribut filled). Gegenstuecke: python/simlev/_ind_indicators.py, julia/src/ind_indicators.jl.
# =============================================================================


# Attribut filled der Tabelle fuer eine Spalte (logisch, eine Zeile je Zeile von data) oder NULL. Mit day (Tagesnummern
# der Zeilen; nur fuer den Modus "auto") seit 1.6.6 auch fuer eine Spalte ohne Eintrag in einem vorhandenen filled (z. B.
# eine Spalte aus series_align_macro()): alle Werktage zaehlen, Samstage und Sonntage nicht (nur bei Kalendertagsdaten
# mit Sonntagszeilen, sonst alle Zeilen); das Ergebnis traegt dann das Attribut "ergaenzt"
.ind_filled <- function(data, col, day = NULL) {
  f <- attr(data, "filled")
  if (is.null(f) || !is.matrix(f) || !is.logical(f) || nrow(f) != nrow(data)) return(NULL)
  if (!(col %in% colnames(f))) {
    if (is.null(day) || length(day) != nrow(data) || !nrow(data)) return(NULL)
    # Wochentag (floor(day) + 4) %% 7 (0 Sonntag ... 6 Samstag) seit 1.7.0 im Kern (research_vec op 65 Art 1)
    v <- as.logical(.svx_rv(1, day, NULL, length(day)))
    return(structure(v, ergaenzt = TRUE))
  }
  v <- f[, col]
  if (anyNA(v)) return(NULL)
  unname(v)
}

# Wert eines Arguments als Zahl im Parameterfeld (Pruefung mit den Meldungen der Tabelle eingabe)
.ind_arg <- function(v, A, j, fn, a) {
  lo <- A$lo[j]; hi <- A$hi[j]
  switch(A$typ,
    ganz = {
      # seit 1.6.6: mit oberer Grenze (poles) gleich die Meldung "ganze Zahl von lo bis hi"
      if (is.finite(hi)) chk_int1(v, fn, a, lo = lo, hi = hi) else .sig_win(v, fn, a, lo = lo)
      as.numeric(v)
    },
    zahl = {
      chk_num1(v, fn, a, lo = if (is.finite(lo)) lo, hi = if (is.finite(hi)) hi,
               lo_open = A$lo_offen[j], hi_open = A$hi_offen[j])
      as.numeric(v)
    },
    wahr = { chk_bool1(v, fn, a); if (v) 1 else 0 },
    auswahl = { chk_choice(v, fn, a, A$werte); as.numeric(match(v, A$werte)) },
    stop(sprintf("interner Fehler: %s: Typ %s von %s", fn, A$typ, a), call. = FALSE))
}

# Zweite Reihe (Argument vom Typ reihe, z. B. y; seit 1.6.6): bei einer Tabelle der Name einer Kursspalte von data, bei
# einem Vektor ein Zahlenvektor gleicher Laenge wie x (Pruefung wie .sig_x); Rueckgabe Spaltenname bzw. Zahlen
.ind_reihe <- function(v, fn, a, data, x) {
  if (!is.null(data)) {
    chk_name1(v, fn, a)
    chk_cols(data, v, fn)
    .e5_numcols(data, v, fn)
    return(v)
  }
  chk_nofactor(v, fn, a)
  if (!(is.null(dim(v)) && (is.numeric(v) || (is.logical(v) && all(is.na(v)))))) chk_stop("zahlen", fn, a)
  if (length(v) != length(x)) chk_stop("laenge", fn, a, length(x))
  as.numeric(v)
}

# Kurse > 0 an den endlichen Werten (Logarithmus; seit 1.6.6, Sonderfallliste A7, 4.8)
.ind_positiv <- function(v, fn, was, spalte = FALSE) {
  f <- v[is.finite(v)]
  if (any(f <= 0)) {
    if (spalte) chk_stop("i1b.kurs_positiv_spalte", fn, was) else chk_stop("i1b.kurs_positiv", fn, was)
  }
  invisible(v)
}

# Seit 1.6.6: Wert eines Arguments aus dem Parameterfeld (gesetzt) oder Standard der Methode j; NULL ohne beides
.ind_wert <- function(sp, par, a, j) {
  A <- sp$args[[a]]
  if (is.null(A) || !A$gilt[j]) return(NULL)
  v <- par[A$platz]
  if (!is.nan(v)) return(if (A$typ == "auswahl") A$werte[v] else v)
  if (is.na(A$std[j])) return(NULL)
  if (A$typ %in% c("ganz", "zahl")) as.numeric(A$std[j]) else A$std[j]
}
.ind_gesetzt <- function(sp, par, a) !is.null(sp$args[[a]]) && !is.nan(par[sp$args[[a]]$platz])

# Seit 1.6.6: Regeln zwischen Argumenten (nach den Pruefungen der einzelnen Argumente, gleiche Reihenfolge in Python und
# Julia): schnell < langsam, skip < n, Kalendereinheiten nur mit Tabelle, williams ungeglaettet, v und n zum Mittel ma
.ind_regeln_i2 <- function(fn, sp, j, wahl, par, tab) {
  w <- function(a) .ind_wert(sp, par, a, j)
  g <- function(a) .ind_gesetzt(sp, par, a)
  if (fn %in% c("indicator_macd", "indicator_schaff") && !(w("fast") < w("slow"))) chk_stop("i2.fast_slow", fn)
  if (fn == "indicator_roc") {
    if (g("skip") && !(w("skip") < w("n"))) chk_stop("i2.skip_n", fn)
    u <- w("unit")
    if (!tab && u == "months") chk_stop("i2.roc_unit_vektor", fn, u)   # "days" zaehlt Handelstage
    # seit 1.7.1: Glaettung nur mit der Beschleunigung, Art des Mittels nur mit Glaettung
    if (g("smooth") && !g("accel")) chk_stop("i2.roc_smooth", fn)
    if (g("ma") && !g("smooth")) chk_stop("i2.roc_ma", fn)
  }
  if (fn == "indicator_stochastic" && wahl == "williams" && w("smooth_k") != 1) chk_stop("i2.williams_glatt", fn)
  if (fn %in% c("indicator_distance", "indicator_bands") && sp$args$ma$gilt[j]) {
    ma <- w("ma")
    if (g("v") && !(ma %in% c("tillson_gd", "tillson"))) chk_stop("i2.v_ma", fn, ma)
    lo <- .IND_SPEC$indicator_ma$args$n$lo[match(ma, .IND_SPEC$indicator_ma$methoden)]
    n <- w("n")
    if (!is.null(n) && n < lo) chk_stop("i2.ma_n", fn, ma, chk_fmt(lo))
  }
  invisible(NULL)
}

# Seit 1.6.6: Methoden, die mit Verhaeltnissen oder Logarithmen der Kurse rechnen (Sonderfallliste A7)
.ind_pos_i2 <- function(fn, wahl, vals) {
  switch(fn,
    indicator_distance = wahl %in% c("return", "ratio"),
    indicator_macd = wahl == "percent",
    indicator_trix = TRUE,
    indicator_roc = wahl %in% c("return", "log", "sign"),
    indicator_connors_rsi = TRUE,
    indicator_volatility = wahl %in% c("close", "ewma"),
    indicator_atr = wahl == "natr",
    indicator_bands = wahl == "envelope",
    FALSE)
}
.ind_positiv_i2 <- function(v, fn, was, spalte = FALSE) {
  f <- v[is.finite(v)]
  if (any(f <= 0)) {
    if (spalte) chk_stop("i2.kurs_positiv_spalte", fn, was) else chk_stop("i2.kurs_positiv", fn, was)
  }
  invisible(v)
}

# Gemeinsame Huelle aller indicator_*: wahl = Wert des Auswahlarguments, vals = benannte Liste der uebrigen Argumente
.ind_call <- function(fn, x, wahl, vals, trading = NULL, data = NULL, columns = NULL, trading_days = "auto") {
  sp <- .IND_SPEC[[fn]]
  # 1. Eingabeform: Tabelle (erstes Argument oder data) mit columns, sonst Vektor x
  if (is.data.frame(x)) {
    if (!is.null(data)) chk_stop("i1a.x_data", fn)
    data <- x; x <- NULL
  }
  tab <- !is.null(data)
  if (tab) {
    if (!is.null(x)) chk_stop("i1a.x_data", fn)
    chk_df(data, fn, "data")
    if (is.null(columns)) chk_stop("i1a.columns", fn)
    .e5_names(columns, fn, "columns")
    if (anyDuplicated(columns)) chk_stop("e1.doppelt", fn, "columns")
    chk_cols(data, c("date", columns), fn)
    .e5_numcols(data, columns, fn)
    if (!is.null(trading)) chk_stop("i1a.trading_tabelle", fn)
  } else {
    if (is.null(x)) chk_stop("fehlt", fn, "x")
    .sig_x(x, fn)
    if (!is.null(columns)) chk_stop("i1a.columns_vektor", fn)
  }
  # 2. Auswahl (nur umgesetzte Methoden)
  ms <- sp$methoden[sp$umgesetzt]
  if (is.null(sp$auswahl) || is.na(sp$auswahl)) {
    wahl <- sp$methoden[1L]
  } else {
    if (is.null(wahl)) {
      if (is.na(sp$auswahl_std)) chk_stop("fehlt", fn, sp$auswahl)
      wahl <- sp$auswahl_std
    } else if (identical(wahl, ms)) wahl <- ms[1L]
    chk_choice(wahl, fn, sp$auswahl, ms)
  }
  j <- match(wahl, sp$methoden)
  # 3. Argumente in der Reihenfolge der Plaetze: gesetzt und unpassend -> Fehler; NULL -> NaN-Platz (Pflicht: Fehler)
  ema_lambda <- fn == "indicator_ma" && wahl == "ema" && !is.null(vals$lambda)
  par <- rep(NaN, length(sp$args))
  reihen <- list()
  for (a in names(sp$args)) {
    A <- sp$args[[a]]
    v <- vals[[a]]
    if (is.null(v)) {
      if (A$pflicht[j]) chk_stop("fehlt", fn, a)
      next
    }
    if (!A$gilt[j]) chk_stop("i1a.arg_methode", fn, a, sp$auswahl, wahl)
    if (A$typ == "reihe") {
      reihen[[a]] <- .ind_reihe(v, fn, a, data, x)
      par[A$platz] <- 1
      next
    }
    par[A$platz] <- .ind_arg(v, A, j, fn, a)
  }
  # Regeln zwischen Argumenten (Skizze Par. 1 #5, S6; zlema seit 1.6.6)
  if (ema_lambda) {
    st <- if (is.null(vals$start)) "sma" else vals$start
    if (st == "first" && !is.null(vals$n)) chk_stop("i1a.lambda_first", fn)
  }
  if (fn == "indicator_ma" && wahl == "zlema" && identical(vals$zlema_form, "fractional_lag") &&
      identical(vals$start, "first")) chk_stop("i1b.zlema_first", fn)
  if (fn == "indicator_sar" && .ind_wert(sp, par, "af_start", j) > .ind_wert(sp, par, "af_max", j))
    chk_stop("i3a.af_max", fn)
  .ind_regeln_i2(fn, sp, j, wahl, par, tab)
  .ind_regeln_i3b(fn, sp, j, wahl, par)   # seit 1.6.6 (r/R/ind_indicators_ehlers.R)
  .ind_regeln_i3c(fn, sp, j, wahl, par, tab, columns)   # seit 1.6.6 (ind_indicators_persistence.R)
  if (fn == "indicator_roc" && .ind_gesetzt(sp, par, "accel")) .sl_experimentell("indicator_roc(accel)")   # seit 1.7.1
  mit_pos <- .ind_pos_i2(fn, wahl, vals)
  mit_ppy <- !is.null(sp$args$ppy) && sp$args$ppy$gilt[j] && is.null(vals$ppy)
  mit_log <- fn == "indicator_regression" && (wahl == "clenow" || isTRUE(vals$log))
  kurs <- .ind_kursart(fn)
  # 4. Handelstage
  trading_days <- if (identical(trading_days, c("auto", "filled", "all"))) "auto" else trading_days
  chk_choice(trading_days, fn, "trading_days", c("auto", "filled", "all"))
  if (!tab) {
    if (trading_days == "filled") chk_stop("i1a.filled_vektor", fn)
    xv <- as.numeric(x)
    if (!is.null(trading) && !(is.logical(trading) && is.null(dim(trading)) && length(trading) == length(xv) &&
                               !anyNA(trading))) chk_stop("i1a.trading", fn)
  }
  fam <- sp$fam; mid <- sp$ids[j]; aus <- sp$ausgaben[[j]]
  ncol1 <- 1L + length(reihen)
  # seit 1.6.6: Werte als Vektor mit c(n_out, k) (keine matrix()-Kopie), eine Ausgabe als Vektor
  lauf <- function(v, mask, day) .Call(C_ind_run, fam, mid, v, mask, day, par, c(length(aus), ncol1))
  if (!tab) {
    # seit 1.7.0 ohne ppy der gemeinsame Standard der Vektorform 252 mit Hinweis (bis 1.6.6 Fehler)
    if (mit_ppy) { par[sp$args$ppy$platz] <- 252; message(chk_msg("kal.ppy_vektor", fn)) }
    if (mit_log) {
      .ind_positiv(xv, fn, "x")
      for (a in names(reihen)) .ind_positiv(reihen[[a]], fn, a)
    }
    if (!is.null(kurs)) .ind_kurs(xv, fn, kurs)
    if (mit_pos) .ind_positiv_i2(xv, fn, "x")
    mask <- trading
    if (is.null(trading) && trading_days == "auto") {
      mk <- .Call(C_ind_mask, xv, NULL, NULL, .IND_MASK[["vektor"]], 0L)
      # Bedingung des Hinweises seit 1.7.0 im Kern (research_vec op 62 Art 1 wie in signals)
      h <- .tsp_rv(1, NULL, c(1, 0, mk$counts[4L], mk$counts[5L]), 3L)
      if (h[1L] == 1) message(chk_msg("i1a.hinweis_muster", fn, mk$counts[4L], mk$counts[5L]))
    }
    if (!is.null(mask) && ncol1 > 1L) mask <- rep(mask, ncol1)
    r <- lauf(if (ncol1 > 1L) c(xv, unlist(reihen, use.names = FALSE)) else xv, mask, NULL)
    # Hinweis "nur NA": erst der billige Vergleich des Anlaufs, dann die Pruefung aller Werte (seit 1.6.6)
    if (length(xv) && r$info[2L] < r$info[1L] && all(is.na(r$out))) message(chk_msg("i1a.hinweis_na", fn, r$info[1L], r$info[2L]))
    if (r$info[4L] > 0) message(.ind_flach_text(fn, wahl, NULL, r$info[4L]))
    return(if (length(aus) == 1L) r$out else stats::setNames(as.data.frame(r$out), aus))
  }
  # Tabelle: je Spalte Maske (Stufen mit Hinweisen), Rechnung, Ausgabe mit Attribut filled
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn); data <- s$data
  if (identical(sp$eingabe, "multi")) return(.sl_zurueck(.ind_multi(fn, sp, j, par, data, columns, trading_days), s$o))   # seit 1.6.6
  nr <- nrow(data)
  day <- if (nr) as.numeric(.e5_data_dates(data, fn, paste0(fn, ": data$date"))) else numeric(0)
  out <- data.frame(date = data$date)
  fl <- list()
  maske <- function(col) {
    xv <- as.numeric(data[[col]])
    mk <- .ind_spalte_maske(fn, col, xv, data, day, trading_days)
    list(x = if (is.null(mk$x)) xv else mk$x, mask = mk$mask, ppy = mk$ppy, stufe = isTRUE(mk$stufe), roh = xv)
  }
  # zweite Reihe (y): Spalte von data, Maske und Hinweise einmal vor den Kursspalten; Handelstage = Schnitt (A4)
  ry <- lapply(reihen, function(cy) {
    m <- maske(cy)
    if (mit_log) .ind_positiv(m$x, fn, cy, spalte = TRUE)
    m
  })
  for (col in columns) {
    mc <- maske(col)
    if (mit_log) .ind_positiv(mc$x, fn, col, spalte = TRUE)
    if (!is.null(kurs)) .ind_kurs(mc$x, fn, kurs, col)
    if (mit_pos) .ind_positiv_i2(mc$x, fn, col, spalte = TRUE)
    if (mit_ppy && is.na(mc$ppy)) chk_stop("i1a.ppy_unbestimmt", fn, col)
    if (length(ry)) {
      xv <- c(mc$x, unlist(lapply(ry, `[[`, "x"), use.names = FALSE))
      mask <- c(mc$mask, unlist(lapply(ry, `[[`, "mask"), use.names = FALSE))
    } else {
      xv <- mc$x; mask <- mc$mask                                  # seit 1.6.6: ohne c()-Kopie
    }
    hd <- mc$mask
    for (m in ry) hd <- hd & m$mask
    # seit 1.7.0: Spalte (und zweite Reihen) mit Rolle "stufe": Fenster in Kalendertagen ueber das Kalenderraster des
    # Kerns (sl_kal_raster; Wert gilt bis zum naechsten), Ergebnis an den Rastertagen der Zeilen
    R <- if (mc$stufe && all(vapply(ry, `[[`, NA, "stufe")) && nr)
      .Call(C_sl_kal_raster, day, c(mc$roh, unlist(lapply(ry, `[[`, "roh"), use.names = FALSE)), as.double(ncol1))
    if (!is.null(R)) {
      zl <- R[[1L]]; dg <- R[[3L]]
      mg <- lapply(R[[2L]], function(v) .Call(C_ind_mask, v, NULL, dg, .IND_MASK[["all"]], .HANDEL[["wert"]])$mask)
      r <- lauf(unlist(R[[2L]], use.names = FALSE), unlist(mg, use.names = FALSE), dg)
      r$out <- if (is.matrix(r$out)) r$out[zl, , drop = FALSE] else r$out[zl]
      hd <- mg[[1L]]
      for (m in mg[-1L]) hd <- hd & m
      hd <- hd[zl]
    } else {
      r <- lauf(xv, mask, day)
    }
    if (nr && r$info[2L] < r$info[1L] && all(is.na(r$out))) message(chk_msg("i1a.hinweis_na_spalte", fn, col, r$info[1L], r$info[2L]))
    if (r$info[4L] > 0) message(.ind_flach_text(fn, wahl, col, r$info[4L]))
    nm <- if (length(aus) == 1L) col else paste0(col, ".", aus)
    if (length(aus) == 1L) { out[[nm]] <- r$out; fl[[nm]] <- !hd }
    else for (i in seq_along(nm)) { out[[nm[i]]] <- r$out[, i]; fl[[nm[i]]] <- !hd }
  }
  attr(out, "filled") <- do.call(cbind, fl)
  .sl_zurueck(out, s$o)
}

#' Gleitende Mittel
#'
#' Siehe die Hilfeseite \code{indicator_ma}.
#' @export
indicator_ma <- function(x = NULL, n = NULL,
                         method = c("sma", "wma", "alma", "ema", "wilder", "dema", "tema", "tillson_gd", "tillson",
                                    "hma", "zlema", "median"),
                         lambda = NULL, start = NULL, v = NULL, offset = NULL, sigma = NULL, zlema_form = NULL,
                         trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_ma", x, method, list(n = n, lambda = lambda, start = start, v = v, offset = offset,
                                            sigma = sigma, zlema_form = zlema_form),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Rollierende Fensterstatistik
#'
#' Siehe die Hilfeseite \code{indicator_rolling}.
#' @export
indicator_rolling <- function(x = NULL, n = NULL, stat = NULL, sample = NULL, cumulative = NULL, trading = NULL,
                              data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_rolling", x, stat, list(n = n, sample = sample, cumulative = cumulative),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Rollierende Ordnungsstatistik
#'
#' Siehe die Hilfeseite \code{indicator_quantile}.
#' @export
indicator_quantile <- function(x = NULL, n = NULL, stat = NULL, prob = NULL, constant = NULL, ties = NULL,
                               current = NULL, trading = NULL, data = NULL, columns = NULL,
                               trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_quantile", x, stat, list(n = n, prob = prob, constant = constant, ties = ties,
                                                current = current),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Rollierende Korrelation und Kovarianz
#'
#' Siehe die Hilfeseite \code{indicator_correlation}.
#' @export
indicator_correlation <- function(x = NULL, y = NULL, output = c("cor", "cov"), n = NULL, trading = NULL,
                                  data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_correlation", x, output, list(y = y, n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Rollierende lineare Regression
#'
#' Siehe die Hilfeseite \code{indicator_regression}.
#' @export
indicator_regression <- function(x = NULL, n = NULL, output = NULL, y = NULL, log = NULL, ppy = NULL,
                                 trading = NULL, data = NULL, columns = NULL,
                                 trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_regression", x, output, list(n = n, y = y, log = log, ppy = ppy),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

# --- Seit 1.6.6: Momentum, Volatilitaet, Baender, Stopps (Hilfeseiten r/man/indicator_<name>.Rd) ---

#' Abstand zum gleitenden Mittel
#'
#' Siehe die Hilfeseite \code{indicator_distance}.
#' @export
indicator_distance <- function(x = NULL, n = NULL, unit = NULL, ma = NULL, vol_n = NULL, v = NULL, trading = NULL,
                               data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_distance", x, unit, list(n = n, ma = ma, vol_n = vol_n, v = v),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' MACD, APO und PPO
#'
#' Siehe die Hilfeseite \code{indicator_macd}.
#' @export
indicator_macd <- function(x = NULL, fast = NULL, scale = c("price", "percent"), slow = NULL, signal = NULL, ma = NULL,
                           trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_macd", x, scale, list(fast = fast, slow = slow, signal = signal, ma = ma),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' TRIX
#'
#' Siehe die Hilfeseite \code{indicator_trix}.
#' @export
indicator_trix <- function(x = NULL, n = NULL, signal = NULL, trading = NULL, data = NULL, columns = NULL,
                           trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_trix", x, NULL, list(n = n, signal = signal),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Aenderungsrate (Momentum)
#'
#' Siehe die Hilfeseite \code{indicator_roc}.
#' @export
indicator_roc <- function(x = NULL, n = NULL, type = c("return", "log", "diff", "sign"), skip = NULL, unit = NULL,
                          accel = NULL, smooth = NULL, ma = NULL, trading = NULL, data = NULL, columns = NULL,
                          trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_roc", x, type, list(n = n, skip = skip, unit = unit, accel = accel, smooth = smooth, ma = ma),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Relative Strength Index und Verwandte
#'
#' Siehe die Hilfeseite \code{indicator_rsi}.
#' @export
indicator_rsi <- function(x = NULL, n = NULL, method = c("wilder", "cutler", "chande", "ehlers"), gamma = NULL,
                          trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_rsi", x, method, list(n = n, gamma = gamma),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Stochastik und Williams %R
#'
#' Siehe die Hilfeseite \code{indicator_stochastic}.
#' @export
indicator_stochastic <- function(x = NULL, n = NULL, scale = c("percent", "williams"), smooth_k = NULL, smooth_d = NULL,
                                 source = NULL, rsi_n = NULL, trading = NULL, data = NULL, columns = NULL,
                                 trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_stochastic", x, scale, list(n = n, smooth_k = smooth_k, smooth_d = smooth_d, source = source,
                                                   rsi_n = rsi_n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' ConnorsRSI
#'
#' Siehe die Hilfeseite \code{indicator_connors_rsi}.
#' @export
indicator_connors_rsi <- function(x = NULL, n_rsi = NULL, n_streak = NULL, n_rank = NULL, trading = NULL, data = NULL,
                                  columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_connors_rsi", x, NULL, list(n_rsi = n_rsi, n_streak = n_streak, n_rank = n_rank),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' True Strength Index
#'
#' Siehe die Hilfeseite \code{indicator_tsi}.
#' @export
indicator_tsi <- function(x = NULL, long = NULL, short = NULL, signal = NULL, trading = NULL, data = NULL,
                          columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_tsi", x, NULL, list(long = long, short = short, signal = signal),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Commodity Channel Index
#'
#' Siehe die Hilfeseite \code{indicator_cci}.
#' @export
indicator_cci <- function(x = NULL, n = NULL, c = NULL, trading = NULL, data = NULL, columns = NULL,
                          trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_cci", x, NULL, list(n = n, c = c),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Schaff Trend Cycle
#'
#' Siehe die Hilfeseite \code{indicator_schaff}.
#' @export
indicator_schaff <- function(x = NULL, fast = NULL, slow = NULL, cycle = NULL, factor = NULL, trading = NULL,
                             data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_schaff", x, NULL, list(fast = fast, slow = slow, cycle = cycle, factor = factor),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Volatilitaet
#'
#' Siehe die Hilfeseite \code{indicator_volatility}.
#' @export
indicator_volatility <- function(x = NULL, n = NULL, method = c("close", "ewma", "chaikin"), lambda = NULL,
                                 roc_n = NULL, output = NULL, regime_n = NULL, ppy = NULL, trading = NULL, data = NULL,
                                 columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_volatility", x, method, list(n = n, lambda = lambda, roc_n = roc_n, output = output,
                                                    regime_n = regime_n, ppy = ppy),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Average True Range auf Schlusskursen
#'
#' Siehe die Hilfeseite \code{indicator_atr}.
#' @export
indicator_atr <- function(x = NULL, n = NULL, output = c("atr", "tr", "natr"), trading = NULL, data = NULL,
                          columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_atr", x, output, list(n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Baender und Kanaele
#'
#' Siehe die Hilfeseite \code{indicator_bands}.
#' @export
indicator_bands <- function(x = NULL, n = NULL, type = NULL, k = NULL, atr_n = NULL, ma = NULL, lag = NULL,
                            trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_bands", x, type, list(n = n, k = k, atr_n = atr_n, ma = ma, lag = lag),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Stopps: Chandelier Exit und Supertrend
#'
#' Siehe die Hilfeseite \code{indicator_stop}.
#' @export
indicator_stop <- function(x = NULL, n = NULL, type = NULL, k = NULL, trading = NULL, data = NULL, columns = NULL,
                           trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_stop", x, type, list(n = n, k = k),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

# =============================================================================
#  Trend, Regime, Drawdown (indicator_sar, indicator_ichimoku, indicator_aroon, indicator_adx,
#  indicator_efficiency, indicator_drawdown, indicator_sharpe; Kern core/slk_ind_trend.h, core/slk_ind_state.h)
# =============================================================================

# Pruefung der Kurse je Funktion (Sonderfallliste A7, 32.4, 33.4): "positiv" (Renditen, > 0), "nichtneg"
# (Drawdown, >= 0, Kurs 0 = Totalverlust); NULL ohne Pruefung
.ind_kursart <- function(fn) switch(fn, indicator_sharpe = "positiv", indicator_drawdown = "nichtneg",
                                    indicator_persistence = , indicator_variance_ratio = ,
                                    indicator_turbulence = "positiv", NULL)   # seit 1.6.6: Log-Renditen

.ind_kurs <- function(v, fn, art, spalte = NULL) {
  f <- v[is.finite(v)]
  bad <- if (art == "positiv") any(f <= 0) else any(f < 0)
  if (!bad) return(invisible(v))
  key <- if (art == "positiv") "i3a.kurs_positiv" else "i3a.kurs_negativ"
  if (is.null(spalte)) chk_stop(key, fn) else chk_stop(paste0(key, "_spalte"), fn, spalte)
}

# Hinweis zu Zeilen ohne Schwankung (indicator_sharpe; Sonderfallliste 33.1, 33.2; Text je
# Funktion: indicator_persistence je Methode, indicator_variance_ratio, indicator_turbulence, seit 1.7.0 indicator_rsi
# nach Ehlers; Zahl aus dem Kern, info[4])
.ind_flach_msg <- function(fn, wahl, spalte) {
  key <- switch(fn,
                indicator_rsi = "k.hinweis_rsi",
                indicator_persistence = if (wahl == "peng") "i3c.hinweis_peng" else "i3c.hinweis_hurst",
                indicator_variance_ratio = "i3c.hinweis_vr",
                indicator_turbulence = "i3c.hinweis_turbulenz",
                if (wahl == "sortino") "i3a.hinweis_abwaerts" else "i3a.hinweis_flach")
  if (spalte) paste0(key, "_spalte") else key
}

# Text des Hinweises zu Zeilen ohne Schwankung (col NULL: Vektor); seit 1.7.1 indicator_roc mit accel: die gemeinsame
# Meldung k.flach_hinweis (Reihe ohne Schwankung, Beschleunigung dort genau 0; Vektor als Spalte 'x')
.ind_flach_text <- function(fn, wahl, col, k) {
  if (fn == "indicator_roc") return(chk_msg("k.flach_hinweis", fn, paste0("'", if (is.null(col)) "x" else col, "'")))
  if (is.null(col)) chk_msg(.ind_flach_msg(fn, wahl, FALSE), fn, k) else chk_msg(.ind_flach_msg(fn, wahl, TRUE), fn, col, k)
}

#' Parabolic SAR
#'
#' Siehe die Hilfeseite \code{indicator_sar}.
#' @export
indicator_sar <- function(x = NULL, af_start = NULL, af_step = NULL, af_max = NULL, trading = NULL, data = NULL,
                          columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_sar", x, NULL, list(af_start = af_start, af_step = af_step, af_max = af_max),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Ichimoku (kausal)
#'
#' Siehe die Hilfeseite \code{indicator_ichimoku}.
#' @export
indicator_ichimoku <- function(x = NULL, tenkan = NULL, kijun = NULL, senkou = NULL, trading = NULL, data = NULL,
                               columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_ichimoku", x, NULL, list(tenkan = tenkan, kijun = kijun, senkou = senkou),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Aroon
#'
#' Siehe die Hilfeseite \code{indicator_aroon}.
#' @export
indicator_aroon <- function(x = NULL, n = NULL, trading = NULL, data = NULL, columns = NULL,
                            trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_aroon", x, NULL, list(n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' ADX auf Schlusskursen
#'
#' Siehe die Hilfeseite \code{indicator_adx}.
#' @export
indicator_adx <- function(x = NULL, n = NULL, trading = NULL, data = NULL, columns = NULL,
                          trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_adx", x, NULL, list(n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Effizienz- und Trendmasse
#'
#' Siehe die Hilfeseite \code{indicator_efficiency}.
#' @export
indicator_efficiency <- function(x = NULL, n = NULL, type = NULL, trading = NULL, data = NULL, columns = NULL,
                                 trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_efficiency", x, type, list(n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Drawdown-Kennzahlen
#'
#' Siehe die Hilfeseite \code{indicator_drawdown}.
#' @export
indicator_drawdown <- function(x = NULL, window = NULL, output = c("depth", "duration", "max", "ulcer", "vix_fix"),
                               n = NULL, trading = NULL, data = NULL, columns = NULL,
                               trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_drawdown", x, output, list(window = window, n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Rollierende Sharpe- und Sortino-Quote
#'
#' Siehe die Hilfeseite \code{indicator_sharpe}.
#' @export
indicator_sharpe <- function(x = NULL, n = NULL, method = c("sharpe", "sortino"), rf = NULL, ppy = NULL,
                             trading = NULL, data = NULL, columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_sharpe", x, method, list(n = n, rf = rf, ppy = ppy),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

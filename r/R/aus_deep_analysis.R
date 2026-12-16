# =============================================================================
#  aus_deep_analysis.R  —  Vertiefte Auswertung gespeicherter Ergebnisse
# -----------------------------------------------------------------------------
#  result_analysis() analysiert ein oder mehrere Ergebnisse von simulation()
#  (oder beliebige Kursreihen) nachtraeglich, im Umfang von Portfolio-
#  Backtestern wie testfol.io: Benchmark-Kennzahlen (Alpha, Beta, Capture,
#  Tracking Error, Information Ratio, M2), VaR/CVaR, Rendite- und
#  Monatstabellen, Saisonalitaet, Drawdown-Tabelle, rollierende Kennzahlen und
#  geldgewichtete Rendite (MWRR). simulation() selbst bleibt unveraendert.
# =============================================================================

#' Eine Reihe fuer die Analyse aufbereiten
#' @keywords internal
#' @noRd
.da_series <- function(x, name) {
  if (inherits(x, "SimLevResult")) {
    ix <- result_index(x); n <- length(ix$value)
    fl <- as.logical(x$filled); if (length(fl) != n) fl <- rep(FALSE, n)   # aeltere Ergebnisse ohne 'filled'
    fl[is.na(fl)] <- FALSE
    return(list(name = name, date = .to_date(ix$date, sprintf("'%s'", name)), value = ix$value, filled = fl,
                worth = ix$worth, flows = ix$flows, result = x,
                start_gross = if (length(x$invested)) x$invested[1] else NULL))   # Startbetrag brutto
  }
  if (is.data.frame(x)) {
    if (!"date" %in% names(x))
      stop(chk_msg("c.m_da_series", name, paste(names(x), collapse = ", "), if (ncol(x) == 1L) "; nur eine Spalte: Trennzeichen pr\u00fcfen (Semikolon-Dateien mit Semikolon als Trennzeichen und Dezimalkomma einlesen)" else ""))   # seit 1.6.5 sprachneutral
    vc <- if ("value" %in% names(x)) "value" else {
      txt <- .num_text_cols(x, "date"); if (length(txt)) .num_text_stop(x, txt, name)
      num <- setdiff(names(x)[vapply(x, is.numeric, TRUE)], "date")
      if (!length(num)) stop(chk_msg("c.m_da_series_2", name))
      if (length(num) > 1L) message(sprintf("Hinweis: '%s': Wertspalte '%s' verwendet (weitere numerische Spalten: %s).",
                                            name, num[1], paste(num[-1], collapse = ", ")))
      num[1]
    }
    if (is.factor(x[[vc]])) chk_stop("spalte_faktor", "result_analysis", vc)
    if (!is.numeric(x[[vc]])) {
      if (length(.num_text_cols(x[vc]))) .num_text_stop(x, vc, name)
      stop(chk_msg("c.m_da_series_3", name, vc))   # seit 1.6.4 ohne Klasse
    }
    if (is.factor(x$date)) chk_stop("spalte_faktor", "result_analysis", "date")   # seit 1.6.4 (bis 1.6.3 Text)
    v <- as.numeric(x[[vc]]); d <- .to_date(x$date, sprintf("'%s': Spalte 'date'", name))
    fm <- attr(x, "filled")                                   # gefuellte Tage aus series_align()
    j <- if (is.matrix(fm) && nrow(fm) == length(v)) { if (vc %in% colnames(fm)) vc else if (ncol(fm) == 1L) 1L else NULL } else NULL
    fl <- if (is.null(j)) rep(FALSE, length(v)) else as.logical(fm[, j]) %in% TRUE
    # seit 1.7.0 Zeilenauswahl im Kern (sl_da_reihe): Zeilen ohne Datum weg, stabil nach Datum sortiert, je Datum der
    # letzte vorhandene Wert (seit 1.6.5; bis 1.6.4 die letzte Zeile, auch mit NA), fuehrende und nachlaufende NA weg
    z <- .Call(C_sl_da_reihe, as.numeric(d), v)
    if (z$n_ohne > 0L) message(chk_msg("c.da_ohne_datum", name, z$n_ohne))   # seit 1.6.5: Hinweis auf Zeilen ohne Datum
    if (z$n_doppelt > 0L)
      message(sprintf("Hinweis: '%s' hat %d doppelte Daten; der letzte Wert je Datum wird verwendet.", name, z$n_doppelt))
    if (z$code == 1L) stop(chk_msg("c.m_da_series_4", name, vc))
    d <- d[z$rows]; v <- v[z$rows]; fl <- fl[z$rows]
    # innere Luecken: als aufgefuellt markiert (seit 1.7.0 ueber die Kernstelle der Handelstage: Zeilen mit Wert, ohne
    # aufgefuellte Tage), LOCF
    fl <- !.Call(C_gka_mask, v, fl, NULL, .IND_MASK[["filled"]], .HANDEL[["wert"]])$mask
    if (anyNA(v)) v <- .fill_na(v, "locf")
    bad <- which(!is.finite(v) | v <= 0)
    # seit 1.6.5 "nicht endlich oder <= 0" (bis 1.6.4 "<= 0" auch fuer Inf)
    if (length(bad)) stop(chk_msg("m.da_series", name, vc, length(bad), format(d[bad[1]])))   # seit 1.6.4 ohne den Wert
    if (length(v) < 2L) stop(chk_msg("c.m_da_series_5", name))
    return(list(name = name, date = d, value = v, filled = fl, worth = NULL, flows = NULL, result = NULL))
  }
  stop(chk_msg("c.m_da_series_6", name))
}

#' Risikoloser Zins je ausgewerteter Rendite
#'
#' Je Zeile aus dem Kalenderabstand zur Vorzeile, \eqn{(1 + rf)^{dt/365.25} - 1},
#' aufgezinst ueber alle Zeilen seit der vorigen ausgewerteten Zeile \code{kk}
#' (gefuellte Tage zaehlen also mit); real mit dem Deflator \code{defl}.
#' \code{cum} = kumulierter Log-Zins je Zeile (fuer Teilzeitraeume).
#' @keywords internal
#' @noRd
.da_rf <- function(date, rate, kk, defl = NULL) {
  # seit 1.7.0 im Kern (sl_da_rf, core/slc_aus_da.cpp); Warnungen von log1p bzw. log wie bisher aus dem Zaehler
  z <- .Call(C_sl_da_rf, as.numeric(date), as.double(rate), as.integer(kk), if (!is.null(defl)) as.double(defl))
  .da_nan_warn(z$n_nan)
  list(r = z$r, ann = z$ann, cum = z$cum)
}

# Rohwarnungen von R, die der Kern zaehlt (seit 1.7.0): log1p(rate / 100) und log(defl) mit NaN (.da_rf), max/min
# leerer Mengen (.da_metrics); Text und Aufruf wie bis 1.6.6
.da_nan_warn <- function(nn) {
  if (nn[1] > 0) warning(simpleWarning(gettext("NaNs produced", domain = "R"), quote(log1p(rate[-1] / 100))))
  if (nn[2] > 0) warning(simpleWarning(gettext("NaNs produced", domain = "R"), quote(log(defl))))
}

#' Reihe deflationieren (Kaufkraft des Startdatums)
#' @keywords internal
#' @noRd
.da_deflate <- function(s, inflation) {
  # seit 1.6.5: benannter Vektor (Datumsnamen) ist auch mit Laenge 1 ein Preisindex (wie Julia)
  sk <- is.numeric(inflation) && length(inflation) == 1L && is.null(names(inflation))
  cpi <- if (sk) numeric(0) else .cpi_level(inflation, data.frame(date = s$date), s$date, "inflation")
  # seit 1.7.0 im Kern (aus_da_deflate): Faktor (1 + inflation / 100)^(Tage / 365.25) bzw. Preisindex /
  # erster Stand, Wert, Depotwert und Zahlungen in Kaufkraft des Startdatums; NA im Preisindex mit erster Zeile mit Wert
  n <- length(s$date); nw <- length(s$worth); nf <- length(s$flows)
  z <- .Call(C_aus_da_deflate, as.double(c(as.numeric(s$date), cpi, s$value, s$worth, s$flows)), n, length(cpi), nw, nf,
             if (sk) inflation else 0, 2 + 2 * n + nw + nf)
  if (z[1] == 1) stop(chk_msg("m.da_deflate", format(s$date[if (z[2] > 0) z[2] else NA_integer_]), s$name, format(s$date[1])))
  s$defl <- z[2L + seq_len(n)]                               # fuer den realen risikolosen Zins
  s$value <- z[2L + n + seq_len(n)]
  if (!is.null(s$worth)) s$worth <- z[2L + 2L * n + seq_len(nw)]
  if (!is.null(s$flows)) s$flows <- z[2L + 2L * n + nw + seq_len(nf)]
  s
}

#' Wertreihe auf Perioden-Endwerte reduzieren (letzter verfuegbarer Tag)
#' @keywords internal
#' @noRd
.da_period_values <- function(date, value, unit) {
  # seit 1.7.0 Periodenenden im Kern (sl_da_periods ueber sl_kal_period_last); format() nur fuer die Periodenenden
  last <- .Call(C_sl_da_periods, as.numeric(date), as.double(value), match(unit, c("month", "year")))$idx
  key <- switch(unit, month = format(date[last], "%Y-%m"), year = format(date[last], "%Y"))
  list(key = key, date = date[last], value = value[last],
       start_value = value[1], start_date = date[1])
}

#' Interne-Zinsfuss-Rendite (MWRR, p. a.) eines Ergebnisses
#' @keywords internal
#' gleiche Konvention und gleiches Verfahren wie die Engine (simulation()$cagr): mit
#' Einzahlungen nach dem Starttag XIRR ueber .xirr_rate() (Startbetrag brutto, Kalendertage /
#' 365,25, adaptive Klammer, auch bei Beinahe-Totalverlust und sehr hohen Renditen), sonst die
#' CAGR aus dem Startbetrag brutto (seit 1.6.5: Kaufkosten am Starttag zaehlen
#' wie in simulation(); bis dahin aus dem Depotwert am Starttag), ohne invested aus dem Depotwert.
#' @noRd
.da_mwrr <- function(s) {
  if (is.null(s$worth)) return(NA_real_)
  n <- length(s$worth); if (n < 2L) return(NA_real_)
  start <- if (length(s$start_gross)) s$start_gross else s$worth[1]   # Start brutto wie cagr der Engine
  # seit 1.7.0 im Kern (aus_da_mwrr): Jahre seit Beginn (Kalendertage / 365,25), Zahlungen nach dem
  # Starttag (NA wie 0); ohne sie .cagr_q(Endwert / start, horizon), wenn start > 0, horizon > 0 und Endwert >= 0 (eine
  # fehlende Angabe: seit 1.7.0 Paketmeldung mwrr_na), sonst die Eingaben von .xirr_rate
  fl <- as.numeric(s$flows)
  z <- .Call(C_aus_da_mwrr, as.double(c(as.numeric(s$date), s$worth, fl)), n, length(fl), start, 5L + 2L * n)
  if (z[1] == 3) chk_stop("mwrr_na")
  if (z[1] < 2) return(z[2])
  m <- z[5]
  .xirr_rate(z[5L + seq_len(m)], z[5L + n + seq_len(m)], z[4], z[3])
}

#' Drawdown-Episoden
#' @keywords internal
#' @noRd
.da_drawdowns <- function(date, value, top = 10) {
  # seit 1.7.0 im Kern (sl_da_drawdowns): Laeufe unter dem Hoch, Tiefe (Hoch - Wert) / Hoch wie simulation(), stabil
  # nach Tiefe sortiert
  z <- .Call(C_sl_da_drawdowns, as.numeric(date), as.double(value))
  if (!length(z$depth)) return(data.frame(start = as.Date(character(0)), trough = as.Date(character(0)),
                                          end = as.Date(character(0)), depth = numeric(0), days_to_trough = numeric(0),
                                          days_to_recover = numeric(0), days_total = numeric(0)))
  ro <- z$rows; rec <- ro[, 3]; rec[rec == 0L] <- NA_integer_
  tab <- data.frame(start = date[ro[, 1]], trough = date[ro[, 2]], end = date[rec], depth = z$depth,
                    days_to_trough = z$days[, 1], days_to_recover = z$days[, 2], days_total = z$days[, 3])
  utils::head(tab, top)
}

#' Kennzahlen einer Reihe
#' @keywords internal
#' @noRd
.DA_KZ <- c("start_value", "end_value", "years", "total_return", "cagr", "volatility", "sharpe", "sortino", "calmar",
            "max_drawdown", "avg_drawdown", "ulcer_index", "upi", "longest_drawdown_days", "recovery_factor",
            "required_to_recover", "skewness", "excess_kurtosis", "best_day", "worst_day", "best_month", "worst_month",
            "best_year", "worst_year", "positive_months", "avg_gain", "avg_loss", "gain_loss_ratio")
.da_metrics <- function(s, rate, ppy, var_levels, dd_memo = NULL) {
  # seit 1.7.0 im Kern (sl_da_metrics, core/slc_aus_da.cpp) mit den Kennzahlformeln von simulation() (core/slc_gnu_num.h):
  # Renditen von echtem zu echtem Wert, Zins je Rendite, Sharpe (Streuung im Rundungsrauschen = 0), Sortino, Drawdowns
  # (Hoch - Wert) / Hoch, Ulcer Index ueber Zeilen mit echten Werten samt Startzeile, Episoden, Schiefe und Kurtosis
  # (Rauschschwelle wie simulation()), Monats- und Jahresrenditen, VaR und CVaR (Typ 7). dd_memo (bis 1.6.6 Merker der
  # Drawdown-Tabelle) wird nicht mehr gefuellt.
  # seit 1.6.5: bei einem Ergebnis von simulation() Bezug auf den Indexstand vor den
  # Kaufkosten des Starttags (Basis 100 von result_index(), wie ttwror bzw. cagr der Engine); bis dahin value[1]
  b0 <- if (!is.null(s$result)) 100 else s$value[1]
  hd <- !s$filled; hd[1] <- TRUE
  z <- .Call(C_sl_da_metrics, as.numeric(s$date), as.double(s$value), hd, as.double(rate),
             if (!is.null(s$defl)) as.double(s$defl), as.double(b0), as.double(ppy), as.double(var_levels))
  .da_nan_warn(z$rw[4:5])
  if (z$rw[1] > 0) warning(simpleWarning(gettext("no non-missing arguments to max; returning -Inf", domain = "R"), quote(max(abs(ex)))))
  if (z$rw[2] > 0) warning(simpleWarning(gettext("no non-missing arguments to max; returning -Inf", domain = "R"), quote(max(r))))
  if (z$rw[3] > 0) warning(simpleWarning(gettext("no non-missing arguments to min; returning Inf", domain = "R"), quote(min(r))))
  k <- stats::setNames(z$out[seq_along(.DA_KZ)], .DA_KZ); nl <- length(var_levels); v <- z$out[-seq_along(.DA_KZ)]
  v <- matrix(v, nrow = nl)                                   # je Stufe: VaR und CVaR Tag, VaR und CVaR Monat
  out <- c(k[1:5], mwrr = .da_mwrr(s), k[-(1:5)],
    stats::setNames(v[, 1L], sprintf("var_daily_%g", 100 * var_levels)),
    stats::setNames(v[, 2L], sprintf("cvar_daily_%g", 100 * var_levels)),
    stats::setNames(v[, 3L], sprintf("var_monthly_%g", 100 * var_levels)),
    stats::setNames(v[, 4L], sprintf("cvar_monthly_%g", 100 * var_levels)))
  tr <- if (!is.null(s$result)) s$result$tax_report else NULL
  c(out, taxes = if (!is.null(s$result)) tr$total_taxes_paid %||% 0 else NA_real_,   # Kaeufe und Verkaeufe seit 1.7.0 im Kern
    trades_per_year = if (!is.null(s$result)) .Call(C_aus_da_trades, as.double(c(s$result$buys, s$result$sells)),
                                                    length(s$result$buys), 1)
                      else NA_real_)
}

#' Benchmark-Kennzahlen (auf gemeinsamen Tagen)
#' @keywords internal
#' @noRd
.DA_BM <- c("alpha", "beta", "correlation", "r_squared", "correlation_up", "correlation_down", "up_capture", "down_capture",
            "capture_spread", "active_return", "tracking_error", "information_ratio", "m2", "treynor")
.DA_BM_COR <- list(quote(stats::cor(rs, rb)), quote(stats::cor(rs[rb > 0], rb[rb > 0])), quote(stats::cor(rs[rb < 0], rb[rb < 0])))
.da_benchmark <- function(s, b, rate, ppy, cagr_s, cagr_b) {
  # seit 1.7.0 im Kern (sl_da_benchmark, core/slc_aus_da.cpp): gemeinsame Tage, Renditen von echtem zu echtem gemeinsamen
  # Tag, Zins je Rendite (sl_da_rf), Beta, Alpha, Tracking Error, Capture auf Monatsbasis (sl_da_periods, geometrisches
  # Mittel), Korrelationen (seit 1.6.4 die gesamte einmal), Information Ratio, M2, Treynor (seit 1.6.4 NA bei Beta NaN);
  # Meldung und Warnungen wie bisher aus Code und Zaehlern
  z <- .Call(C_sl_da_benchmark, as.numeric(s$date), as.double(s$value), !s$filled, as.double(rate),
             if (!is.null(s$defl)) as.double(s$defl), as.numeric(b$date), as.double(b$value), !b$filled, as.double(ppy),
             as.double(cagr_s), as.double(cagr_b))
  if (z$code == 1L) stop(chk_msg("m.da_benchmark", b$name, s$name, z$nkeep), call. = FALSE)
  .da_nan_warn(z$n_nan)
  for (i in which(z$sd0)) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), .DA_BM_COR[[i]])
  stats::setNames(z$out, .DA_BM)
}

#' Monatsrenditen-Tabelle (Jahr x Monat, plus Jahr)
#' @keywords internal
#' @noRd
.da_monthly_table <- function(s) {
  m <- .da_period_values(s$date, s$value, "month")
  mr <- .Call(C_sl_da_periods, as.numeric(s$date), as.double(s$value), 1L)$ret   # seit 1.7.0 im Kern
  # Schlüssel "JJJJ-MM": Jahr = alles vor "-MM" (seit 1.6.4, RP; bis 1.6.3 fest die ersten vier Zeichen, damit
  # Abbruch vor dem Jahr 1000 und falsche Jahre ab 10000)
  nk <- nchar(m$key)
  yy <- as.integer(substr(m$key, 1L, nk - 3L)); mm <- as.integer(substr(m$key, nk - 1L, nk))
  years <- sort(unique(yy))
  M <- matrix(NA_real_, length(years), 12, dimnames = list(years, month.abb))
  M[cbind(match(yy, years), mm)] <- mr
  y <- .da_period_values(s$date, s$value, "year")
  yr <- .Call(C_sl_da_periods, as.numeric(s$date), as.double(s$value), 2L)$ret
  cbind(M, Year = yr[match(years, as.integer(y$key))])
}

#' Rollierende Kennzahlen auf Monatsbasis; \code{rf_cum} = kumulierter Log-Zins je
#' Zeile von \code{s} (.da_rf()$cum), die Sharpe Ratio zieht den Zins des Fensters ab
#' @keywords internal
#' @noRd
.da_rolling <- function(s, b, window_m, rf_cum) {
  # seit 1.7.0 im Kern (sl_da_rolling): Monatswerte (Startwert vorn), Benchmark as-of (letzter Wert am oder vor dem
  # Monatsende, ungueltige Werte NA), je Fenster CAGR, Volatilitaet, Sharpe mit dem Zins im Fenster, Drawdown wie
  # simulation(), Beta, Ueber-CAGR
  z <- .Call(C_sl_da_rolling, as.numeric(s$date), as.double(s$value), as.double(rf_cum),
             if (!is.null(b)) as.numeric(b$date), if (!is.null(b)) as.double(b$value), as.double(window_m))
  if (is.null(z)) return(NULL)
  # seit 1.7.0: nach dem letzten Benchmarktag kein Benchmarkwert (bis 1.6.6 fortgeschrieben), mit Hinweis
  if (!is.null(b) && z[[3L]] > 0) message(chk_msg("kal.bm_ende", s$name, b$name, format(b$date[length(b$date)]), z[[3L]]))
  out <- z$out; colnames(out) <- c("cagr", "volatility", "sharpe", "max_drawdown", "beta", "excess_cagr")
  data.frame(date = s$date[z$row], out)
}


#' Vertiefte Analyse von Simulationsergebnissen
#'
#' Wertet ein oder mehrere gespeicherte Ergebnisse von [simulation()] (oder
#' Kursreihen) aus, im Umfang gaengiger Portfolio-Backtester wie testfol.io.
#' Bei \code{SimLevResult} ist Grundlage der zeitgewichtete Wertindex
#' ([result_index()]); Sparplaene und Entnahmen verzerren die Renditen daher
#' nicht. Tage, die [simulation()] per LOCF aufgefuellt hat, werden aus den
#' Tagesrenditen fuer Volatilitaet, Sharpe, VaR usw. ausgeschlossen.
#'
#' Akzeptierte Eingaben (je Reihe):
#' \itemize{
#'   \item ein \code{SimLevResult} aus [simulation()], [tactical_simulation()]
#'     usw.; nur hier gibt es MWRR, Steuern und Transaktionen (aeltere
#'     Ergebnisse ohne Element \code{filled} gelten als ungefuellt);
#'   \item ein \code{data.frame} mit Spalte \code{date} (Date, POSIXct mit
#'     dem Kalendertag in seiner Zeitzone oder \code{"JJJJ-MM-TT"}) und einer
#'     Wertspalte (positive Niveaus, keine Renditen): \code{value}, sonst die
#'     erste numerische Spalte ausser \code{date} (bei mehreren mit Hinweis
#'     auf die gewaehlte); weitere Spalten werden ignoriert. Zahlen als Text
#'     oder Faktor (etwa mit Dezimalkomma eingelesen) sind ein Fehler. Die
#'     Zeilen werden nach Datum sortiert, bei doppeltem Datum gilt der letzte
#'     Wert (mit Hinweis). Fuehrende und nachlaufende NA werden abgeschnitten,
#'     innere NA per LOCF gefuellt und wie gefuellte Tage behandelt. Traegt
#'     der data.frame das Attribut \code{filled} aus [series_align()] (Spalte
#'     der Wertspalte bzw. einzige Spalte), werden diese Tage aus den
#'     Tagesrenditen ausgeschlossen. Handelstagsdaten ohne Wochenenden sind
#'     zulaessig; z. B. eine eigene Kursreihe, ein Ergebnis von
#'     [series_splice()] oder [result_index()];
#'   \item eine Liste solcher Objekte (auch gemischt); Namen werden zu
#'     Spaltennamen; ist die Liste nicht vollstaendig benannt, heissen alle
#'     Reihen \code{S1}, \code{S2}, ... Ein einzelnes Objekt heisst
#'     \code{Strategie}.
#' }
#' Numerische Vektoren werden nicht akzeptiert (vorher als
#' \code{data.frame(date, value)} aufbereiten).
#'
#' Die Annualisierung (\code{ppy}) wird je Reihe aus den Daten ermittelt:
#' Anzahl nicht aufgefuellter Tagesrenditen je Jahr (rund 365 bei
#' Kalendertagen, rund 252 bei Handelstagen). Tagesrenditen laufen von
#' einem echten (nicht gefuellten) Wert zum naechsten. Monats- und Jahreswerte sind
#' die letzten vorhandenen Werte je Kalendermonat bzw. -jahr; das erste
#' Jahr und der erste Monat koennen daher unvollstaendig sein.
#'
#' Kennzahlen je Reihe: Gesamtrendite, CAGR, geldgewichtete Rendite (MWRR,
#' interner Zinsfuss der Ein- und Auszahlungen), Volatilitaet, Sharpe,
#' Sortino, Calmar, maximaler und mittlerer Drawdown, Ulcer Index, UPI,
#' laengste Drawdown-Dauer, Recovery Factor, noetige Rendite zur Erholung,
#' Schiefe, Kurtosis, beste und schlechteste Tage, Monate und Jahre, Anteil
#' positiver Monate, Gewinn/Verlust-Verhaeltnis, historischer VaR und CVaR
#' (taeglich und monatlich), bei SimLev-Ergebnissen auch Steuern und
#' Transaktionen.
#'
#' Bei einem \code{SimLevResult} zaehlen die Kaufkosten am Starttag (Spread,
#' Ordergebuehr) in Gesamtrendite, CAGR, MWRR, Calmar, UPI und Recovery
#' Factor mit, wie in \code{\link[=simulation]{simulation()}} (seit 1.6.5):
#' Bezug ist der Startbetrag brutto (\code{invested[1]}) bzw. der Indexstand
#' 100 vor den Kosten, nicht der Depotwert am Starttag (\code{start_value}
#' der Kennzahlen). Ohne Einzahlungen ist \code{mwrr} dann gleich
#' \code{simulation()$cagr} (nur ohne \code{inflation}; \code{simulation()} rechnet
#' nominal), die CAGR gleich \code{ttwror}.
#'
#' Gegen einen Benchmark: Alpha (annualisiert, CAPM auf Ueberschussrenditen),
#' Beta, Korrelation gesamt sowie in Auf- und Abwaertsphasen, R²,
#' Up-/Down-Capture (Monatsbasis), Capture Spread, aktive Rendite, Tracking
#' Error, Information Ratio, M² (Modigliani) und Treynor. Die aktive Rendite
#' \code{active_return} ist die Differenz der CAGR von Reihe und Benchmark (im
#' Druck seit 1.7.0 \dQuote{CAGR-Differenz p. a.}); die Information Ratio teilt
#' dagegen das arithmetische Mittel der Tagesdifferenzen (annualisiert) durch den
#' Tracking Error, daher koennen beide verschiedene Vorzeichen haben. Im Druck
#' heisst der mittlere Drawdown seit 1.7.0 \dQuote{Mittl. Drawdown je Phase} (Mittel
#' der tiefsten Stelle je Drawdown-Phase; \code{print(simulation)} mittelt dagegen
#' ueber die Tage unter dem Hoch) und die laengste Dauer \dQuote{Laengster DD, Hoch
#' bis Hoch} (Kalendertage vom Hoch bis zum neuen Hoch bzw. bis zum Datenende;
#' \code{simulation()} zaehlt die Tage unter dem Hoch).
#'
#' VaR und CVaR (historisch, je Tag und je Monat, Verluste positiv):
#' \eqn{VaR_\alpha = -q_\alpha} mit dem Quantil \eqn{q_\alpha} der Renditen nach
#' Typ 7 (lineare Interpolation, Standard von \code{quantile()}) und
#' \eqn{CVaR_\alpha} = minus dem Mittel aller Renditen \eqn{\le q_\alpha}. So
#' rechnen auch PerformanceAnalytics (\code{ES(method = "historical")}) und
#' empyrical; die Werte sind mit diesen Paketen vergleichbar.
#' \code{\link[=scenario_risk]{scenario_risk()}} rechnet dagegen nach Rockafellar & Uryasev (2002):
#' VaR als Quantil Typ 1, CVaR als Mittel ueber genau die
#' Wahrscheinlichkeitsmasse \eqn{\alpha} der schlechtesten Szenarien, das
#' Grenzszenario anteilig. Dieser Weg ist kohaerent, faellt monoton in
#' \eqn{\alpha} und passt zu ungleich gewichteten Szenarien (etwa nach
#' \code{\link[=scenario_entropy_pooling]{scenario_entropy_pooling()}}). Auf denselben Renditen
#' unterscheiden sich beide meist erst in der vierten Stelle.
#'
#' Formeln der Benchmark-Kennzahlen (Renditen \eqn{r_t} der Reihe und
#' \eqn{b_t} des Benchmarks auf den gemeinsamen echten Tagen, \eqn{r_f}
#' risikoloser Zins je Periode, \eqn{ppy} Perioden je Jahr, Mittelwerte
#' \eqn{\bar x} arithmetisch, \eqn{sd} mit Teiler \eqn{n - 1}):
#' \itemize{
#' \item Tracking Error \eqn{TE = sd(r - b)\sqrt{ppy}}, Information Ratio
#' \eqn{IR = \overline{(r - b)}\, ppy / TE} (Grinold & Kahn);
#' \item Beta \eqn{\beta = cov(r - r_f, b - r_f) / var(b - r_f)}, Treynor
#' \eqn{= \overline{(r - r_f)}\, ppy / \beta};
#' \item Up-Capture (Down-Capture): geometrisches Mittel der Monatsrenditen
#' der Reihe in den Monaten mit Benchmarkrendite \eqn{> 0} (\eqn{< 0}),
#' \eqn{(\prod (1 + r_m))^{1/n} - 1}, geteilt durch dasselbe Mittel des
#' Benchmarks in diesen Monaten (Art von Morningstar); Capture Spread =
#' Up- minus Down-Capture;
#' \item Sharpe \eqn{= \overline{(r - r_f)}\, ppy / (sd(r - r_f)\sqrt{ppy})}
#' (arithmetisch nach Sharpe 1994, wie quantstats und empyrical).
#' }
#' Schiefe und Kurtosis (Exzess) sind die stichprobenbereinigten Groessen
#' G1 und G2. PerformanceAnalytics rechnet Information Ratio, Treynor und
#' standardmaessig auch Sharpe geometrisch und die Capture-Kennzahlen auf
#' anderer Grundlage; die Werte weichen daher ab.
#'
#' @param x Ein \code{SimLevResult}, ein \code{data.frame(date, value)} oder
#'   eine (benannte) Liste davon, z. B. mehrere gespeicherte Laeufe (siehe
#'   Details).
#' @param benchmark Benchmark fuer die Benchmark-Kennzahlen: \code{NULL}
#'   (Standard; keine), ein Name aus \code{x} (Zeichenkette) oder ein
#'   eigenes \code{SimLevResult} bzw. \code{data.frame(date, value)}; dieses
#'   wird unter dem Namen \code{"Benchmark"} als weitere Reihe aufgenommen.
#'   Verglichen wird auf den gemeinsamen Daten (mindestens 3 gemeinsame
#'   Renditen). Enthaelt \code{x} schon eine Reihe \code{"Benchmark"}, ist
#'   ein eigenes Objekt hier ein Fehler.
#' @param risk_free Risikoloser Zins in Prozent p. a. (1 = 1 %): Skalar
#'   (Standard 0), \code{data.frame(date, rate)} oder benannter Vektor mit
#'   Datumsnamen (jeweils Stufenfunktion: Wert gilt ab seinem Datum).
#'   Je ausgewerteter Rendite gilt der Zins ueber den Kalenderabstand zur
#'   vorigen ausgewerteten Zeile, \eqn{(1 + Zins/100)^{Tage/365.25} - 1}
#'   (Handels- und Kalendertagsdaten ergeben so dieselbe Ueberschussrendite;
#'   in 0.5.0 (Vorfassung vor den Korrekturen) je Zeile Zins / 100 / 365.25, bei Handelstagen also
#'   nur rund 69 %
#'   des Zinses). Mit \code{inflation} wird auch der Zins
#'   deflationiert (real). \code{upi}, rollierende Sharpe und M² verwenden
#'   den daraus aufgezinsten Zins p. a. \code{upi} = (CAGR - dieser Zins) / Ulcer Index;
#'   \code{martin_ratio} in [simulation()] zieht dagegen das Mittel der Jahreszinsen der
#'   ausgewerteten Renditen ab (bei festem Zins derselbe Wert). [simulation()] zieht ausserdem je
#'   Rendite \eqn{(1 + Zins/100)^{1/P} - 1} ab, mit \eqn{P} = Zahl der ausgewerteten Renditen je
#'   Jahr, statt ueber den Kalenderabstand aufzuzinsen.
#'   Seit 1.7.0 gilt eine Tabelle bzw. ein benannter Vektor erst ab dem ersten Datum (kein Rueckwaertsfuellen,
#'   Hinweis); fuer eine Reihe, die vorher beginnt, sind die Kennzahlen mit Zins NA (bis 1.6.6 galt davor der
#'   erste Wert).
#' @param rolling_years Fensterlaenge der rollierenden Kennzahlen in Jahren
#'   (auf ganze Monate gerundet, mindestens 2 Monate, endlich; Standard 3).
#' @param var_levels Wahrscheinlichkeiten fuer VaR und CVaR als Anteile
#'   (Standard \code{c(0.01, 0.05, 0.10)}); historisch aus Tages- und
#'   Monatsrenditen. Keine doppelten Werte.
#' @param top_drawdowns Anzahl Eintraege der Drawdown-Tabelle je Reihe
#'   (Standard 10, nach Tiefe sortiert); eine ganze Zahl \code{>= 0} oder
#'   \code{Inf} (alle). \code{risk_free} und \code{inflation} als einzelne
#'   Zahl muessen endlich sein (\code{inflation > -100}); Faktoren sind ein Fehler.
#' @param inflation Optional: Inflation in Prozent p. a. (Skalar, 2 = 2 %)
#'   oder ein Preisindex-Niveau als \code{data.frame(date, value)} bzw.
#'   benannter Vektor mit Datumsnamen (z. B. mit [series_align_macro()]
#'   vorbereitet). Dann werden alle Kennzahlen real (in Kaufkraft des
#'   Startdatums) berechnet, auch die MWRR und der risikolose Zins. Ein
#'   Preisindex muss am Start jeder Reihe bekannt sein. Standard
#'   \code{NULL} = nominal.
#' @return Objekt der Klasse \code{SimLevAnalysis}, eine Liste mit
#'   \describe{
#'     \item{metrics}{Matrix Kennzahl x Reihe. Renditen, Volatilitaet,
#'       Drawdowns, VaR/CVaR (\code{var_daily_5}, \code{cvar_monthly_5} usw.)
#'       als Anteile (0.07 = 7 %),
#'       Drawdowns positiv; \code{years} in
#'       Jahren, \code{longest_drawdown_days} in Kalendertagen;
#'       \code{taxes} in Waehrungseinheiten und \code{trades_per_year} nur bei
#'       \code{SimLevResult}, sonst NA (ebenso \code{mwrr}).
#'       \code{required_to_recover} = \eqn{1/(1 - d) - 1} mit dem Drawdown \eqn{d} am
#'       Datenende (0 ohne Drawdown).}
#'     \item{benchmark_metrics}{Matrix Kennzahl x Reihe (ohne Benchmark):
#'       \code{alpha}, \code{beta}, \code{correlation}, \code{r_squared},
#'       \code{correlation_up}, \code{correlation_down}, \code{up_capture},
#'       \code{down_capture}, \code{capture_spread}, \code{active_return},
#'       \code{tracking_error}, \code{information_ratio}, \code{m2},
#'       \code{treynor}; \code{NULL} ohne Benchmark.
#'       \code{correlation_up} und \code{correlation_down}: Korrelation auf den Renditen mit
#'       Benchmarkrendite > 0 bzw. < 0, nur bei mindestens 3 solchen Renditen (sonst NA).
#'       \code{m2} = annualisierte Sharpe Ratio der Ueberschussrenditen mal annualisierte
#'       Volatilitaet des Benchmarks plus Zins p. a.
#'       Seit 1.6.4 rechnet die Funktion auch mit einem Benchmark ohne Schwankung (Ueberschussrendite konstant):
#'       \code{alpha} und \code{beta} sind dann NaN, \code{treynor} NA (bis 1.6.3 Abbruch in R und Python).}
#'     \item{benchmark}{Name der Benchmark-Reihe oder \code{NULL}.}
#'     \item{annual}{Matrix Jahr x Reihe der Jahresrenditen (Anteile); Zeilen
#'       = alle Jahre aller Reihen, NA, wo eine Reihe kein Jahr hat.}
#'     \item{monthly}{Liste je Reihe: Matrix Jahr x Monat (\code{Jan} bis
#'       \code{Dec}) plus Spalte \code{Year} (Anteile).}
#'     \item{seasonality}{Matrix Monat x Reihe: mittlere Monatsrendite
#'       (arithmetisches Mittel ueber die Jahre ohne fehlende Werte).}
#'     \item{drawdowns}{Liste je Reihe: data.frame mit \code{start},
#'       \code{trough}, \code{end} (NA, solange nicht erholt), \code{depth}
#'       (negativer Anteil), \code{days_to_trough}, \code{days_to_recover},
#'       \code{days_total} (Kalendertage).}
#'     \item{rolling}{Liste je Reihe: data.frame (Monatsende) mit
#'       \code{cagr}, \code{volatility}, \code{sharpe}, \code{max_drawdown},
#'       \code{beta}, \code{excess_cagr} ueber \code{rolling_years}
#'       (\code{sharpe} = (CAGR - risikoloser Zins im Fenster p. a.) /
#'       Volatilitaet); \code{NULL}, wenn die Reihe zu kurz ist.}
#'     \item{rolling_years, risk_free, var_levels}{die Eingaben.}
#'     \item{correlation}{Liste \code{daily} und \code{monthly}:
#'       Korrelationsmatrizen der Renditen auf gemeinsamen Daten (bei
#'       mindestens zwei Reihen und mehr als 30 gemeinsamen Tagen, sonst
#'       \code{NULL}).}
#'     \item{series}{Liste je Reihe: \code{data.frame(date, value)} der
#'       ausgewerteten (ggf. realen) Wertreihe.}
#'     \item{real}{\code{TRUE}, wenn \code{inflation} gesetzt war.}
#'   }
#'   Ausgabe mit \code{print()}, \code{summary()} und \code{plot()}, siehe
#'   [SimLevAnalysis-methods].
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = 3000))
#' d$A <- 100 * cumprod(1 + rnorm(3000, 3e-4, 0.010))
#' d$B <- 100 * cumprod(1 + rnorm(3000, 2e-4, 0.006))
#' a <- simulation(d, create_strategy(A = asset_config("etf", "bnh")))
#' b <- simulation(d, create_strategy(A = asset_config("etf", "bnh", 0.6), B = asset_config("etf", "bnh", 0.4)), rebalance = rebalance_plan(span = 1, unit = "year"))
#' da <- result_analysis(list(Aktien = a, Mischung = b), benchmark = "Aktien", risk_free = 1)
#' da
#' # Eigene Kursreihe als Benchmark (data.frame mit date und Wertspalte), real mit 2 % Inflation
#' da2 <- result_analysis(a, benchmark = d[, c("date", "B")], inflation = 2)
#' da2$benchmark_metrics[c("beta", "tracking_error"), ]
#' head(da2$drawdowns$Strategie, 3)
#' plot(da, type = "annual")
#' @seealso [result_index()], [simulation()], [tactical_simulation()],
#'   [series_align()] fuer eigene Kursreihen
#' @encoding UTF-8
#' @export
result_analysis <- function(x, benchmark = NULL, risk_free = 0, rolling_years = 3,
                          var_levels = c(0.01, 0.05, 0.10), top_drawdowns = 10, inflation = NULL) {
  if (inherits(x, "SimLevResult") || is.data.frame(x)) x <- list(Strategie = x)
  if (!is.list(x) || !length(x)) stop(chk_msg("c.m_result_analysis"))
  if (is.null(names(x)) || any(names(x) == "")) names(x) <- paste0("S", seq_along(x))
  fn <- "result_analysis"
  if (!is.numeric(rolling_years) || length(rolling_years) != 1L || is.na(rolling_years) || round(12 * rolling_years) < 2)
    stop(chk_msg("c.m_result_analysis_2"))   # seit 1.6.4 ohne Eingabewert
  chk_num1(rolling_years, fn, "rolling_years")   # seit 1.6.4 endlich (Inf lief still ohne rollierende Kennzahlen)
  chk_max(rolling_years, SL_MAX_JAHRE, fn, "rolling_years")
  if (!is.numeric(var_levels) || !length(var_levels) || anyNA(var_levels) || any(var_levels <= 0 | var_levels >= 1))
    stop(chk_msg("c.m_result_analysis_3"))
  # seit 1.6.4: var_levels ohne doppelte Werte (doppelte Kennzahlnamen), top_drawdowns eine
  # ganze Zahl >= 0 oder Inf (alle; bis 1.6.3 schnitt R gebrochene Werte ab und nahm -2 als "alle bis auf zwei"),
  # risk_free und inflation als einzelne Zahl endlich (inflation > -100)
  if (anyDuplicated(var_levels)) chk_stop("e1.doppelt", fn, "var_levels")
  if (!(is.numeric(top_drawdowns) && length(top_drawdowns) == 1L && !is.na(top_drawdowns) &&
        (identical(as.numeric(top_drawdowns), Inf) || (is.finite(top_drawdowns) && top_drawdowns == trunc(top_drawdowns) &&
                                                       top_drawdowns >= 0))))
    chk_stop("e1.ganz_inf", fn, "top_drawdowns", chk_fmt(0))
  for (a in list(risk_free, inflation)) {   # kein Faktor
    if (is.factor(a)) chk_stop("faktor", fn, if (identical(a, risk_free)) "risk_free" else "inflation")
    .no_factor_df(a, fn)
  }
  if (is.numeric(risk_free) && length(risk_free) == 1L && is.null(names(risk_free)) && !is.data.frame(risk_free))
    chk_num1(risk_free, fn, "risk_free")
  if (is.numeric(inflation) && length(inflation) == 1L && is.null(names(inflation)) && !is.data.frame(inflation))
    chk_num1(inflation, fn, "inflation", lo = -100, lo_open = TRUE)
  ser <- mapply(.da_series, x, names(x), SIMPLIFY = FALSE)
  bname <- NULL; bser <- NULL
  if (!is.null(benchmark)) {
    if (is.character(benchmark)) {
      if (length(benchmark) != 1L || !benchmark %in% names(ser))
        stop(chk_msg("c.m_result_analysis_4", paste(names(ser), collapse = ", ")))
      bname <- benchmark; bser <- ser[[benchmark]]
    } else {
      bname <- "Benchmark"
      if (bname %in% names(ser)) stop(chk_msg("c.m_result_analysis_5"))
      bser <- .da_series(benchmark, bname); ser[[bname]] <- bser
    }
  }
  for (s in ser) if (sum(!s$filled[-1]) < 2L)
    stop(chk_msg("m.result_analysis", s$name, sum(!s$filled[-1])))
  if (!is.null(inflation)) {
    ser <- lapply(ser, .da_deflate, inflation = inflation)
    if (!is.null(bname)) bser <- ser[[bname]]
  }
  # seit 1.7.0 ohne Rueckwaertsfuellen: risk_free gilt erst ab seinem ersten Datum (davor kein Wert, Kennzahlen mit
  # Zins dann NA; Hinweis einmal gegen das erste Datum aller Reihen; bis 1.6.6 galt davor still der erste Wert)
  .step_start_warn(risk_free, data.frame(date = min(do.call(c, lapply(ser, function(s) s$date[1L])))), fn, "risk_free",
                   vorher = FALSE)
  # Prozent p. a. je Zeile; seit 1.6.4 je Datumsreihe gemerkt, wenn die Rechnung ohne Meldung blieb (sonst je
  # Aufruf neu wie bisher, Meldungen in gleicher Zahl)
  rf_memo <- list()
  rf_of <- function(s) {
    for (e in rf_memo) if (identical(e[[1L]], s$date)) return(e[[2L]])
    ok <- TRUE
    v <- withCallingHandlers(.resolve_series(risk_free, data.frame(date = s$date), "risk_free", vorher = FALSE),
                             message = function(m) ok <<- FALSE, warning = function(w) ok <<- FALSE)
    if (ok) rf_memo[[length(rf_memo) + 1L]] <<- list(s$date, v)
    v
  }
  # Perioden je Jahr: echte Renditen je Jahr der Spanne (seit 1.7.0 sl_kal_ppy, Regel 1)
  ppy_of <- function(s) .Call(C_sl_kal_ppy, as.numeric(s$date), c(0L, as.integer(!s$filled[-1])), 1L)
  # Kennzahlen je Reihe; die der ersten Reihe dienen als Vorlage von vapply und werden seit 1.6.3 nicht ein zweites Mal
  # gerechnet, wenn ihre Rechnung ohne Meldung blieb (sonst wie bisher erneut, Meldungen in gleicher Zahl)
  quiet <- TRUE
  m1 <- withCallingHandlers(.da_metrics(ser[[1]], rf_of(ser[[1]]), ppy_of(ser[[1]]), var_levels),
                            message = function(m) quiet <<- FALSE, warning = function(w) quiet <<- FALSE)
  f_met <- function(s) .da_metrics(s, rf_of(s), ppy_of(s), var_levels)
  met <- if (quiet) matrix(c(m1, vapply(ser[-1], f_met, m1)), nrow = length(m1), dimnames = list(names(m1), names(ser)))
         else vapply(ser, f_met, m1)
  # seit 1.6.5: Hinweis je Reihe mit Sharpe NA bei bestimmter Volatilitaet (Ueberrendite ohne Schwankung)
  # seit 1.7.0 nicht, wenn risk_free fuer die Reihe fehlt (dann ist die Ueberrendite unbestimmt, nicht ohne Schwankung)
  for (nm in colnames(met)) if (is.na(met["sharpe", nm]) && !is.na(met["volatility", nm]) && !anyNA(rf_of(ser[[nm]])))
    message(chk_msg("c.da_sharpe", nm))
  bm <- NULL
  if (!is.null(bser)) {
    others <- setdiff(names(ser), bname)
    bm <- vapply(others, function(nm) .da_benchmark(ser[[nm]], bser, rf_of(ser[[nm]]), ppy_of(ser[[nm]]),
                                                    met["cagr", nm], met["cagr", bname]), numeric(14))
    if (!is.matrix(bm)) bm <- matrix(bm, ncol = length(others), dimnames = list(NULL, others))
    rownames(bm) <- .DA_BM
  }
  monthly <- lapply(ser, .da_monthly_table)
  yrs_all <- sort(unique(unlist(lapply(monthly, rownames))))   # Jahre aller Reihen, je Reihe per Jahr zugeordnet
  annual <- vapply(monthly, function(M) unname(M[, "Year"])[match(yrs_all, rownames(M))], numeric(length(yrs_all)))
  if (!is.matrix(annual)) annual <- matrix(annual, ncol = length(ser))
  dimnames(annual) <- list(yrs_all, names(ser))
  # colMeans(M[, 1:12], na.rm = TRUE) seit 1.7.0 im Kern (aus_season_means)
  seasonality <- vapply(monthly, function(M) stats::setNames(.Call(C_aus_season_means, as.double(M[, 1:12]), nrow(M), 12),
                                                             colnames(M)[1:12]),
                        numeric(12))
  dds <- lapply(ser, function(s) .da_drawdowns(s$date, s$value, top_drawdowns))
  rolling <- lapply(ser, function(s) .da_rolling(s, if (!is.null(bser) && !identical(s, bser)) bser else NULL,
                                                 round(12 * rolling_years), .da_rf(s$date, rf_of(s), 1L, s$defl)$cum))
  # Korrelationen der Tages- und Monatsrenditen auf den gemeinsamen Tagen aller Reihen (bei mehr als einer Reihe und mehr
  # als 30 gemeinsamen Tagen; seit 1.7.0 im Kern, sl_da_cor); Warnungen und Fehler von cor() wie bisher aus Merkern
  # seit 1.7.0: Tagesrenditen nur von echtem zu echtem gemeinsamen Tag (aufgefuellte Tage zaehlen nicht)
  cz <- .Call(C_sl_da_cor, vapply(ser, function(s) length(s$date), 0L),
              unlist(lapply(ser, function(s) as.numeric(s$date)), use.names = FALSE),
              unlist(lapply(ser, function(s) as.double(s$value)), use.names = FALSE),
              unlist(lapply(ser, function(s) !s$filled), use.names = FALSE))
  cor_d <- cor_m <- NULL
  if (cz$code != 1L) {
    if (cz$sd0[1]) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(R)))
    cor_d <- cz$Cd; dimnames(cor_d) <- list(names(ser), names(ser))
    if (cz$code == 2L)   # eine Monatsrendite: vapply() liefert einen Vektor, cor() bricht ab (seit 1.5.1)
      .sl_st_stop(gettext("supply both 'x' and 'y' or a matrix-like 'x'", domain = "R-stats"), quote(stats::cor(Rm)))
    if (cz$sd0[2]) .sl_st_warn(gettext("the standard deviation is zero", domain = "stats"), quote(stats::cor(Rm)))
    cor_m <- cz$Cm; dimnames(cor_m) <- list(names(ser), names(ser))
  }
  structure(list(metrics = met, benchmark_metrics = bm, benchmark = bname, annual = annual,
                 monthly = monthly, seasonality = seasonality, drawdowns = dds, rolling = rolling,
                 rolling_years = rolling_years, correlation = list(daily = cor_d, monthly = cor_m),
                 series = lapply(ser, function(s) data.frame(date = s$date, value = s$value)),
                 risk_free = risk_free, var_levels = var_levels, real = !is.null(inflation)),
            class = "SimLevAnalysis")
}

#' Methoden fuer SimLevAnalysis
#'
#' Ausgabe eines Ergebnisses von [result_analysis()]. \code{print()} zeigt die
#' wichtigsten Kennzahlen je Reihe (Renditen in Prozent) und, falls
#' vorhanden, die Benchmark-Kennzahlen. \code{summary()} druckt zusaetzlich
#' die Jahresrenditen in Prozent und je Reihe die fuenf groessten
#' Drawdowns. \code{plot()} zeichnet Wertentwicklung (logarithmisch, Start =
#' 1), Drawdowns, rollierende Kennzahlen, Jahresrenditen oder eine
#' Monats-Heatmap.
#'
#' @param x,object Ein \code{SimLevAnalysis}-Objekt.
#' @param type Grafik: \code{"overview"} (Standard; 2x2 aus Wachstum,
#'   Drawdown, rollierend und Jahresrenditen), \code{"growth"},
#'   \code{"drawdown"}, \code{"rolling"}, \code{"annual"} oder
#'   \code{"monthly"} (Heatmap der Monatsrenditen von \code{series}). Bei
#'   \code{"annual"} erscheint ein Jahr ohne Rendite einer Reihe als Balken
#'   der Hoehe 0 (in \code{x$annual} NA).
#' @param series Reihe fuer die Monats-Heatmap: Nummer oder Name (Standard
#'   1 = erste Reihe).
#' @param metric Kennzahl der rollierenden Grafik: \code{"cagr"} (Standard),
#'   \code{"volatility"}, \code{"sharpe"}, \code{"max_drawdown"},
#'   \code{"beta"} oder \code{"excess_cagr"} (\code{beta} und
#'   \code{excess_cagr} nur mit Benchmark).
#' @param ... Nicht verwendet.
#' @return \code{print()} und \code{plot()}: das Objekt (unsichtbar);
#'   \code{summary()}: unsichtbar eine Liste mit \code{metrics},
#'   \code{benchmark}, \code{annual} und \code{drawdowns}.
#' @name SimLevAnalysis-methods
#' @keywords internal
NULL

.da_fmt <- function(k, v) {
  pct <- c("total_return", "cagr", "mwrr", "volatility", "max_drawdown", "avg_drawdown", "ulcer_index",
           "required_to_recover", "best_day", "worst_day", "best_month", "worst_month", "best_year", "worst_year",
           "positive_months", "avg_gain", "avg_loss", "alpha", "active_return", "tracking_error", "m2", "treynor")
  if (is.na(v)) return("\u2013")
  if (k %in% pct || grepl("^c?var_", k)) return(sprintf("%.2f %%", 100 * v))
  if (k %in% c("start_value", "end_value", "taxes")) return(formatC(v, format = "f", digits = 0, big.mark = " "))   # Tabelle, Leerzeichen als Tausendertrenner
  if (k %in% c("longest_drawdown_days")) return(sprintf("%.0f T.", v))
  sprintf("%.3f", v)
}

.da_labels <- c(
  total_return = "Gesamtrendite", cagr = "CAGR (TWR)", mwrr = "MWRR (geldgewichtet)", volatility = "Volatilit\u00e4t p. a.",
  sharpe = "Sharpe", sortino = "Sortino", calmar = "Calmar", max_drawdown = "Max. Drawdown",
  avg_drawdown = "Mittl. Drawdown je Phase", ulcer_index = "Ulcer Index", upi = "Ulcer Performance Index",
  longest_drawdown_days = "L\u00e4ngster DD, Hoch bis Hoch", recovery_factor = "Recovery Factor",
  best_year = "Bestes Jahr", worst_year = "Schlechtestes Jahr", worst_month = "Schlechtester Monat",
  positive_months = "Positive Monate", var_daily_5 = "VaR 5 % (Tag)", cvar_daily_5 = "CVaR 5 % (Tag)",
  var_monthly_5 = "VaR 5 % (Monat)", cvar_monthly_5 = "CVaR 5 % (Monat)", taxes = "Steuern",
  alpha = "Alpha p. a.", beta = "Beta", correlation = "Korrelation", r_squared = "R\u00B2",
  up_capture = "Up-Capture", down_capture = "Down-Capture", capture_spread = "Capture Spread",
  active_return = "CAGR-Differenz p. a.", tracking_error = "Tracking Error", information_ratio = "Information Ratio",
  m2 = "M\u00B2 (Modigliani)", treynor = "Treynor")

#' @rdname SimLevAnalysis-methods
#' @export
print.SimLevAnalysis <- function(x, ...) {
  M <- x$metrics
  show <- intersect(c("total_return", "cagr", "mwrr", "volatility", "sharpe", "sortino", "calmar", "max_drawdown",
                      "avg_drawdown", "ulcer_index", "upi", "longest_drawdown_days", "best_year", "worst_year",
                      "worst_month", "positive_months", "var_daily_5", "cvar_daily_5", "var_monthly_5",
                      "cvar_monthly_5", "taxes"), rownames(M))
  w <- max(12, max(nchar(colnames(M))) + 1)
  cat("\n\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  cat("                    SimLev Detailanalyse                       \n")
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  # seit 1.7.0: bei verschiedenen Zeitraeumen eine Zeile je Reihe (bis 1.6.6 nur der Zeitraum der ersten Reihe)
  real <- if (isTRUE(x$real)) ", real (Kaufkraft zu Beginn)" else ""
  spanne <- vapply(x$series, function(s) paste(format(min(s$date)), "bis", format(max(s$date))), "")
  if (length(unique(spanne)) <= 1L) {
    cat(sprintf("  Zeitraum: %s (%.1f Jahre)%s\n\n", spanne[1], M["years", 1], real))
  } else {
    cat(sprintf("  Zeitr\u00e4ume je Reihe%s:\n", real))
    for (j in seq_along(spanne)) cat(sprintf("    %s: %s (%.1f Jahre)\n", colnames(M)[j], spanne[j], M["years", j]))
    cat("\n")
  }
  cat(sprintf("  %-26s%s\n", "", paste(formatC(colnames(M), width = w), collapse = "")))
  for (k in show) cat(sprintf("  %s%s\n", format(.da_labels[[k]], width = 26),
                              paste(formatC(vapply(M[k, ], function(v) .da_fmt(k, v), ""), width = w), collapse = "")))
  if (!is.null(x$benchmark_metrics)) {
    B <- x$benchmark_metrics
    cat(sprintf("\n  Gegen Benchmark '%s'\n", x$benchmark))
    cat(sprintf("  %-26s%s\n", "", paste(formatC(colnames(B), width = w), collapse = "")))
    for (k in c("alpha", "beta", "correlation", "r_squared", "up_capture", "down_capture", "capture_spread",
                "active_return", "tracking_error", "information_ratio", "m2"))
      cat(sprintf("  %s%s\n", format(.da_labels[[k]], width = 26),
                  paste(formatC(vapply(B[k, ], function(v) .da_fmt(k, v), ""), width = w), collapse = "")))
  }
  cat("\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\n")
  invisible(x)
}

#' @rdname SimLevAnalysis-methods
#' @export
summary.SimLevAnalysis <- function(object, ...) {
  print(object)
  cat("\n  Jahresrenditen (%)\n")
  print(round(100 * object$annual, 2))
  for (nm in names(object$drawdowns)) {
    cat(sprintf("\n  Gr\u00f6\u00dfte Drawdowns: %s\n", nm))
    d <- object$drawdowns[[nm]]
    if (!nrow(d)) { cat("  (keine Drawdowns)\n"); next }      # seit 1.6.5 statt der leeren Tabelle
    d$depth <- sprintf("%.2f %%", 100 * d$depth)
    print(utils::head(d, 5), row.names = FALSE)
  }
  invisible(list(metrics = object$metrics, benchmark = object$benchmark_metrics, annual = object$annual,
                 drawdowns = object$drawdowns))
}

#' @rdname SimLevAnalysis-methods
#' @export
plot.SimLevAnalysis <- function(x, type = c("overview", "growth", "drawdown", "rolling", "annual", "monthly"),
                                series = 1, metric = "cagr", ...) {
  type <- .sl_arg(type, "plot.SimLevAnalysis")
  # seit 1.6.5: genau ein Name oder eine ganze Zahl 1..k, in allen drei Sprachen gleich geprueft
  if (type == "monthly" && !(length(series) == 1L && !is.na(series) &&
                             ((is.character(series) && series %in% names(x$monthly)) ||
                              (is.numeric(series) && !is.factor(series) && series == trunc(series) &&
                               series >= 1 && series <= length(x$monthly)))))
    stop(chk_msg("c.m_plot_simlevanalysis", paste(names(x$monthly), collapse = ", ")))
  if (type %in% c("overview", "rolling") && !metric %in% c("cagr", "volatility", "sharpe", "max_drawdown", "beta", "excess_cagr"))
    stop(chk_msg("c.m_plot_simlevanalysis_2"))
  old <- graphics::par(no.readonly = TRUE); on.exit(graphics::par(old))
  cols <- rep_len(c("#2C6E9B", "#B5562B", "#3E8E5A", "#8A5BA8", "#C49A2C", "#4A4A4A"), length(x$series))   # seit 1.6.5
  nms <- names(x$series)
  base_par <- function() graphics::par(mar = c(3.6, 4.4, 2.4, 1), mgp = c(2.5, 0.6, 0), las = 1, cex.axis = 0.85)
  p_growth <- function() {
    rng <- range(unlist(lapply(x$series, function(s) s$value / s$value[1])), finite = TRUE)
    plot(range(do.call(c, lapply(x$series, `[[`, "date"))), rng, type = "n", log = "y",
         xlab = "", ylab = "Wachstum (log)", main = "Wertentwicklung (TWR, Start = 1)")
    for (i in seq_along(x$series)) graphics::lines(x$series[[i]]$date, x$series[[i]]$value / x$series[[i]]$value[1], col = cols[i], lwd = 1.3)
    graphics::legend("topleft", legend = nms, col = cols, lwd = 1.5, bty = "n", cex = 0.85)
  }
  p_dd <- function() {
    dd <- lapply(x$series, function(s) 100 * .Call(C_aus_dd_line, as.double(s$value), length(s$value)))   # Kern (aus_dd_line)
    plot(range(do.call(c, lapply(x$series, `[[`, "date"))), c(min(unlist(dd)), 0), type = "n",
         xlab = "", ylab = "Drawdown (%)", main = "Drawdowns")
    for (i in seq_along(dd)) graphics::lines(x$series[[i]]$date, dd[[i]], col = cols[i], lwd = 1)
  }
  p_roll <- function() {
    rl <- Filter(Negate(is.null), x$rolling)
    if (!length(rl)) { plot.new(); graphics::title("Rollierend: Zeitraum zu kurz"); return(invisible()) }
    yl <- range(unlist(lapply(rl, function(r) r[[metric]])), na.rm = TRUE) * (if (metric %in% c("beta", "sharpe")) 1 else 100)
    plot(range(do.call(c, lapply(rl, `[[`, "date"))), yl, type = "n", xlab = "",
         ylab = if (metric %in% c("beta", "sharpe")) metric else paste(metric, "(%)"),
         main = sprintf("Rollierend %g J.: %s", x$rolling_years, metric))
    for (nm in names(rl)) graphics::lines(rl[[nm]]$date, rl[[nm]][[metric]] * (if (metric %in% c("beta", "sharpe")) 1 else 100),
                                           col = cols[match(nm, nms)], lwd = 1.2)
    graphics::abline(h = 0, col = "grey60", lty = 3)
  }
  p_annual <- function() {
    A <- t(100 * x$annual); A[is.na(A)] <- 0
    graphics::barplot(A, beside = TRUE, col = cols, border = NA, ylab = "Rendite (%)", main = "Jahresrenditen",
                      names.arg = colnames(A), cex.names = 0.7)
    graphics::abline(h = 0, col = "grey40")
  }
  p_monthly <- function() {
    M <- 100 * x$monthly[[series]][, 1:12, drop = FALSE]
    lim <- max(abs(M), na.rm = TRUE)
    pal <- grDevices::colorRampPalette(c("#B5562B", "#F7F3EE", "#2C6E9B"))(41)
    graphics::image(1:12, seq_len(nrow(M)), t(M), col = pal, zlim = c(-lim, lim), axes = FALSE,
                    xlab = "", ylab = "", main = sprintf("Monatsrenditen: %s", if (is.character(series)) series else names(x$monthly)[series]))
    graphics::axis(1, 1:12, .monate_kurz, cex.axis = 0.75); graphics::axis(2, seq_len(nrow(M)), rownames(M), cex.axis = 0.6)
    if (nrow(M) <= 30) graphics::text(rep(1:12, each = nrow(M)), rep(seq_len(nrow(M)), 12),
                                      ifelse(is.na(M), "", sprintf("%.1f", M)), cex = 0.5)
  }
  if (type == "overview") {
    graphics::par(mfrow = c(2, 2)); base_par()
    p_growth(); p_dd(); p_roll(); p_annual()
  } else {
    base_par()
    switch(type, growth = p_growth(), drawdown = p_dd(), rolling = p_roll(), annual = p_annual(), monthly = p_monthly())
  }
  invisible(x)
}

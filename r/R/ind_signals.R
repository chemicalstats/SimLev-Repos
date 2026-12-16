# =============================================================================
#  ind_signals.R  —  Parametrisierbare Signal-Bausteine
# -----------------------------------------------------------------------------
#  Jeder Baustein nimmt eine Kursreihe und liefert list(buy, sell) mit
#  logischen Vektoren gleicher Laenge (NA -> FALSE). Das ist genau das Format,
#  das bootstrap_study() und param_search() in einer Strategie-Spezifikation
#  ueber 'signal = function(df) ...' erwarten. Fenster zaehlen in Zeilen; bei
#  Kalendertagsdaten (Wochenenden per LOCF) also in Kalendertagen.
#
#  Semantik in simulation(): Kauf nur, wenn das Asset nicht gehalten wird und
#  'buy' TRUE ist; Verkauf, wenn es gehalten wird und 'sell' TRUE ist. Liegen
#  beide FALSE (Band/Hysterese), bleibt der Zustand unveraendert.
# =============================================================================


# Uebrige Rechnungen von signals, tactical, planning und tax_tariff im Kern (seit 1.7.0, research_vec op 62; Arten in
# core/slk_por_research.h)
.tsp_rv <- function(art, x, par, nout) .research_vec(62L, as.double(x), c(art, par), nout)

# Einfacher und exponentieller Durchschnitt der Signale seit 1.6.6 ueber den Indikatorkern (indicator_ma, Methoden sma
# und ema mit Start als SMA; dieselben Bits wie .roll_mean und .ema): SMA auf der ganzen Reihe (NA nur fuer Fenster
# mit fehlendem Wert); EMA von der ersten vorhandenen Zeile bis vor den naechsten fehlenden Wert, danach NA. Mit
# unendlichen Kursen rechnet die EMA wie bisher (.ema), weil der Kern dort einen Abschnitt beendet.
.sig_kern_ma <- function(x, n, ema) {
  par <- c(n, NaN, if (ema) 1 else NaN, NaN, NaN, NaN, NaN)
  .Call(C_ind_run, 5L, if (ema) 4L else 1L, x, NULL, NULL, par, c(1L, 1L))$out
}
.sig_sma <- function(x, n) .sig_kern_ma(as.numeric(x), as.numeric(n), FALSE)
# seit 1.7.0 im Kern (research_vec op 62 Art 0, dieselben Bits wie der Indikatorkern bzw. .ema)
.sig_ema <- function(x, n) {
  x <- as.numeric(x)
  .tsp_rv(0, x, c(as.numeric(n), 0), length(x))
}

# Hinweis bei fehlenden Kursen fuer den exponentiellen Durchschnitt (seit 1.6.5): fuehrende NA werden
# uebersprungen, ein NA danach beendet den Durchschnitt (Warnung mit der ersten Zeile)
.sig_ema_na <- function(x, fn) {
  i <- which(is.na(x))
  if (length(i)) warning(chk_msg("b2.ema_na", fn, i[1]), call. = FALSE)
  invisible(NULL)
}

#' Eingaben der Signal-Bausteine pruefen (seit 1.6.4)
#'
#' x: numerischer Vektor (keine Matrix, keine Tabelle, kein Text, kein Faktor; leer erlaubt; ein Vektor nur aus NA
#' zaehlt als Zahlenvektor). Fenster (n, fast, slow, window) eine einzelne endliche Zahl >= 1, lag >= 0, jeweils hoechstens .Machine$integer.max; seit 1.6.4 ganze Zahlen (bis dahin wurden
#' gebrochene Werte abgeschnitten).
#' @keywords internal
#' @noRd
.sig_x <- function(x, fn) {
  chk_nofactor(x, fn, "x")
  ok <- is.null(dim(x)) && (is.numeric(x) || (is.logical(x) && all(is.na(x))))
  if (!ok) chk_stop("zahlen", fn, "x")
  invisible(x)
}
# seit 1.6.4 ganze Zahl (bis 1.6.3 z. B. 20.7 auf 20 abgeschnitten)
.sig_win <- function(x, fn, arg, lo = 1, null_ok = FALSE) {
  chk_num1(x, fn, arg, lo = lo, hi = .Machine$integer.max, null_ok = null_ok)
  chk_int1(x, fn, arg, lo = lo, null_ok = null_ok)
}

# Signale auf Handelstagen (seit 1.6.6): Eingabe als Vektor x (optional mit Maske trading) oder
# als Tabelle data mit Spalte column (Handelstage wie die Indikatoren: Kern trading_mask, Modus "auto", Attribut filled,
# sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag). Erst die Tabelle pruefen (x muss dann fehlen), beim Vektor wie bisher .sig_x zuerst.
.sig_in_head <- function(fn, x, data, column, extra = NULL) {
  # seit 1.6.6 auch die Tabelle als erstes Argument (wie indicator_*): dann gilt sie als data
  if (is.data.frame(x)) {
    if (!is.null(data)) chk_stop("i1a.x_data", fn)
    data <- x; x <- NULL
  }
  if (is.null(data)) {
    if (is.null(x)) chk_stop("fehlt", fn, "x")
    .sig_x(x, fn)
    if (!is.null(column)) chk_stop("m2.column_vektor", fn)
    return(list(x = x, tab = FALSE, data = NULL))
  }
  if (!is.null(x)) chk_stop("i1a.x_data", fn)
  chk_df(data, fn, "data")
  if (is.null(column)) chk_stop("m2.column", fn)
  chk_name1(column, fn, "column")
  chk_cols(data, c("date", column), fn)
  .e5_numcols(data, column, fn)
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); buy/sell in der Folge von data (.sig_aus)
  s <- .sl_sort_rows(data, fn); data <- s$data
  inp <- list(x = as.numeric(data[[column]]), tab = TRUE, data = data, data0 = data, zeile = NULL, folge = s$o)
  # seit 1.7.0 Rolle "stufe" (series_roles): Fenster und lag in Kalendertagen. Die Spalte (und extra, z. B. y von
  # signal_cross) liegt dann auf allen Kalendertagen (Kern sl_kal_raster: Wert gilt bis zum naechsten, davor NA), das
  # Ergebnis gilt an den Zeilen (.sig_aus); stehen Tage doppelt, zaehlen die Zeilen mit dem Vorwert in Luecken
  if (identical(.sl_rolle(data, column), "stufe") && nrow(data)) {
    day <- as.numeric(.e5_data_dates(data, fn, paste0(fn, ": data$date")))
    ex <- if (is.character(extra) && length(extra) == 1L && !is.na(extra) && extra %in% names(data) &&
              is.numeric(data[[extra]]) && !is.factor(data[[extra]])) extra
    sp <- unique(c(column, ex))
    R <- .Call(C_sl_kal_raster, day, unlist(lapply(sp, function(k) as.numeric(data[[k]])), use.names = FALSE),
               as.double(length(sp)))
    if (!is.null(R)) {
      d2 <- data.frame(date = .Date(R[[3L]]))
      for (j in seq_along(sp)) d2[[sp[j]]] <- R[[2L]][[j]]
      d2 <- .sl_rollen_setzen(d2, stats::setNames("stufe", column))
      inp$x <- d2[[column]]; inp$data <- d2; inp$zeile <- R[[1L]]
    } else {
      inp$x <- .Call(C_sl_kal_spalte, inp$x, .ROLLEN[["stufe"]], 2L)
    }
  }
  inp
}
# Ergebnis an den Zeilen von data (Rolle "stufe": Rastertage der Zeilen) und lag in Handelstagen der Spalte lag_column
# (seit 1.7.0; Handelstage wie die Indikatoren im Modus auto, Regel "nur mit Wert"): Zeile i erhaelt das Signal des
# lag-ten Handelstags vor dem letzten Handelstag bis i (davor FALSE)
.sig_aus <- function(inp, res, lag = 0, lag_column = NULL) {
  if (!is.null(inp$zeile)) res <- list(buy = res$buy[inp$zeile], sell = res$sell[inp$zeile])
  if (is.null(lag_column)) return(.sl_zurueck(res, inp$folge))
  d0 <- inp$data0
  day <- as.numeric(.e5_data_dates(d0, "signal", "data$date"))
  mk <- .Call(C_ind_mask, as.numeric(d0[[lag_column]]), .ind_filled(d0, lag_column, day), day, .IND_MASK[["auto"]],
              .HANDEL[["wert"]])$mask
  .sl_zurueck(.Call(C_sl_sig_run, mk, as.logical(res$buy[mk]), as.logical(res$sell[mk]), as.double(lag), 0), inp$folge)
}
# lag_column pruefen (seit 1.7.0): nur mit Tabelle, Name einer Zahlenspalte von data; Rueckgabe: lag fuer den Kern (0,
# wenn lag in den Handelstagen von lag_column zaehlt). Seit 1.7.0 nach den Pruefungen ein Hinweis bei lag = 0 (Handel zum
# Schlusskurs des Signals; Standard bleibt, die Zahlen aendern sich nicht)
.sig_lag_pruefen <- function(fn, inp, lag, lag_column) {
  if (!is.null(lag_column)) {
    if (!inp$tab) chk_stop("kal.lag_column", fn)
    chk_name1(lag_column, fn, "lag_column")
    chk_cols(inp$data0, lag_column, fn)
    .e5_numcols(inp$data0, lag_column, fn)
  }
  if (lag == 0) message(chk_msg("k.lag0", fn))
  if (is.null(lag_column)) lag else 0
}
# Maske je Zeile (NULL = alle Zeilen) und ppy der Handelstage (NA ohne Datum); Hinweis bei Vektoren ohne Maske, die
# nach Kalendertagsdaten aussehen (Meldung der Indikatoren)
.sig_in_mask <- function(fn, inp, trading, data, column) {
  xv <- as.numeric(inp$x)
  if (inp$tab) {
    if (!is.null(trading)) chk_stop("i1a.trading_tabelle", fn)
    day <- if (nrow(data)) as.numeric(.e5_data_dates(data, fn, paste0(fn, ": data$date"))) else numeric(0)
    # seit 1.7.0 Rolle "stufe": alle Tage mit Wert (Kalenderraster aus .sig_in_head), ohne Hinweise
    if (identical(.sl_rolle(data, column), "stufe")) {
      mk <- .Call(C_ind_mask, xv, NULL, day, .IND_MASK[["all"]], .HANDEL[["wert"]])
      return(list(mask = mk$mask, ppy = mk$ppy, muster = NA))
    }
    # seit 1.7.0 ist eine Zeile ohne Kurs (NA, NaN) kein Handelstag (Regel "nur mit Wert"), mit Hinweis
    mk <- .Call(C_ind_mask, xv, .ind_filled(data, column, day), day, .IND_MASK[["auto"]], .HANDEL[["wert"]])
    # seit 1.6.6 Hinweis bei auffaellig vielen Werktagen mit unveraendertem Kurs (ruhige Reihe; Ergebnis unveraendert)
    # seit 1.7.0 Werktage und Bedingung im Kern (research_vec op 62 Art 1); nur fuer eine Spalte ohne Rolle
    k <- mk$counts[3L]; h <- .tsp_rv(1, day, c(0, k, 0, 0), 3L)
    if (h[1L] == 1 && is.na(.sl_rolle(data, column))) message(chk_msg("bs.hinweis_ruhig", fn, column, k, as.integer(h[2L])))
    if (mk$counts[6L] > 0) message(chk_msg("i1a.hinweis_ohne_kurs", fn, column, mk$counts[6L]))
    return(list(mask = mk$mask, ppy = mk$ppy, muster = NA))
  }
  if (!is.null(trading)) {
    if (!(is.logical(trading) && is.null(dim(trading)) && length(trading) == length(xv) && !anyNA(trading)))
      chk_stop("i1a.trading", fn)
    return(list(mask = trading, ppy = NA_real_, muster = NA))
  }
  mk <- .Call(C_ind_mask, xv, NULL, NULL, .IND_MASK[["vektor"]], 0L)
  # seit 1.7.0 Bedingung im Kern (research_vec op 62 Art 1)
  h <- .tsp_rv(1, NULL, c(1, 0, mk$counts[4L], mk$counts[5L]), 3L)
  if (h[1L] == 1) message(chk_msg("i1a.hinweis_muster", fn, mk$counts[4L], mk$counts[5L]))
  # muster: Wochenendmuster erkannt (TRUE), sicher keins (FALSE, ab 4 Wochen), sonst NA
  list(mask = NULL, ppy = NA_real_, muster = if (is.na(h[3L])) NA else h[3L] == 1)
}
# Seit 1.7.0 im Kern (sl_sig_signal, core/slc_ind_sig.cpp): Bedingungen der Art art auf den Handelstagen (x, y: Werte der
# Handelstage, par: Schwellen), lag in Handelstagen, dann auf alle Zeilen fortgeschrieben (vor dem ersten Handelstag
# FALSE). .sig_tage: Werte der Handelstage (mask NULL = alle Zeilen). Seit 1.7.0 Gleichstandsregel (letztes Argument 1;
# der Kern wendet sie auf Kurs gegen Mittel bzw. zweite Reihe an): relativ hoechstens 1e-12 auseinander ergibt weder
# Kauf noch Verkauf
.SIG_ART <- c(band = 1L, momentum = 2L, schwelle = 3L, kreuz = 4L, drawdown = 5L)
.sig_tage <- function(x, mask) as.numeric(if (is.null(mask)) x else x[mask])
.sig_kern <- function(art, mask, lag, x, y, par)
  .Call(C_sl_sig_signal, .SIG_ART[[art]], mask, x, y, as.double(par), as.double(lag), 1)

#' Signal-Bausteine
#'
#' Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das
#' [bootstrap_study()] und [param_search()] fuer \code{signal = function(df) ...}
#' erwarten: Die Elemente \code{buy} und \code{sell} werden dort als
#' gleichnamige Spalten an den Datensatz angehaengt. Fuer [simulation()]
#' haengt man sie selbst an und nennt sie in [asset_config()]
#' (\code{trading = "signal"}, \code{signal_buy}, \code{signal_sell});
#' fuer [tactical_rules()] lassen sie sich direkt als Bedingung verwenden.
#'
#' Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B.
#' eine Spalte aus [series_align()], oder eine Tabelle (\code{data} mit
#' \code{column}). Alle Fenster (\code{n}, \code{fast}, \code{slow},
#' \code{window}, \code{lag}) zaehlen Handelstage: bei einer Tabelle wie bei
#' den Indikatoren (siehe \code{data}), bei einem Vektor alle Zeilen bzw. die
#' Handelstage aus \code{trading}. Solange ein Fenster noch nicht gefuellt
#' ist, sind beide Signale \code{FALSE} (ausser bei \code{signal_drawdown},
#' das anfangs das Hoch der bisherigen Zeilen verwendet). \code{x} sollte
#' keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
#' Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei
#' \code{signal_drawdown} nur die Zeile mit NA (das Hoch wird ohne sie
#' fortgefuehrt).
#'
#' Eingaben (seit 1.6.4 geprueft): \code{x} ein numerischer Vektor (keine Matrix,
#' Tabelle, kein Text, Faktor oder Wahrheitswert; leer erlaubt); \code{n},
#' \code{fast}, \code{slow}, \code{window} je eine endliche Zahl \code{>= 1},
#' \code{lag >= 0} (seit 1.6.4 ganze Zahlen, gebrochene Werte sind ein Fehler; \code{lag} ab der
#' Laenge von \code{x} ergibt nur \code{FALSE}); \code{band >= 0};
#' \code{sell_dd}, \code{buy_dd} groesser 0 und hoechstens 100; bei
#' \code{signal_volatility} \code{threshold >= 0} und \code{ppy > 0}; bei
#' \code{signal_combine} \code{buy} und \code{sell} je TRUE/FALSE oder 0/1
#' (\code{NA} bleibt \code{NA}).
#'
#' \code{band} wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind
#' beide Signale \code{FALSE}, der Zustand in [simulation()] bzw.
#' [signal_state()] bleibt dann unveraendert. Bei Durchschnitten
#' (\code{signal_sma}, \code{signal_ema}, \code{signal_crossover}) ist
#' \code{band} relativ zum Durchschnitt in Prozent, bei
#' \code{signal_momentum} und \code{signal_volatility} ein Abstand in
#' Prozentpunkten zu \code{threshold}.
#'
#' \describe{
#'   \item{signal_sma}{Kurs ueber/unter dem einfachen gleitenden Durchschnitt
#'     der letzten \code{n} Zeilen (einschliesslich der aktuellen): Kauf ab
#'     \code{SMA * (1 + band/100)}, Verkauf unter \code{SMA * (1 - band/100)},
#'     dazwischen bleibt der Zustand.}
#'   \item{signal_ema}{Wie \code{signal_sma} mit exponentiellem Durchschnitt
#'     (Glaettung \eqn{2 / (n + 1)}, Start mit dem einfachen Mittel der ersten
#'     \code{n} Werte).}
#'   \item{signal_crossover}{Schneller ueber langsamem Durchschnitt: Kauf,
#'     wenn der schnelle mindestens das \code{(1 + band/100)}-fache des
#'     langsamen erreicht, Verkauf unter dem \code{(1 - band/100)}-fachen.}
#'   \item{signal_momentum}{Rendite ueber \code{n} Zeilen in Prozent: Kauf ab
#'     \code{threshold + band}, Verkauf unter \code{threshold - band}.}
#'   \item{signal_drawdown}{Verkauf ab \code{sell_dd} Prozent unter dem
#'     (rollierenden) Hoch, Kauf (Wiedereinstieg), solange der Abstand unter
#'     \code{buy_dd} Prozent liegt; dazwischen bleibt der Zustand.}
#'   \item{signal_volatility}{Realisierte Volatilitaet der Log-Renditen ueber
#'     \code{n} Zeilen, annualisiert mit \code{ppy}, in Prozent p. a.: Kauf bis
#'     \code{threshold - band}, Verkauf ueber \code{threshold + band}. Seit 1.7.0 ergibt
#'     ein Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal,
#'     mit Warnung (bis 1.6.6 still Rendite 0).}
#'   \item{signal_combine}{Verknuepft Signale: \code{"and"} kauft nur, wenn alle
#'     kaufen, und verkauft, sobald eines verkauft; \code{"or"} kauft, sobald
#'     eines kauft, und verkauft nur, wenn alle verkaufen.}
#' }
#'
#' Standardwerte: SimLev setzt sie selbst fuer Signale mit Schwelle, nicht nach
#' den Standards von Indikatorpaketen (TTR z. B. \code{ROC} mit \code{n = 1},
#' \code{volatility} mit \code{n = 10}): 200 bei \code{signal_sma} und
#' \code{signal_ema} und 50/200 bei \code{signal_crossover} (die verbreitete
#' 200-Tage-Linie), 250 bei \code{signal_momentum} (rund zwoelf Monate
#' Boersentage), \code{sell_dd = 20} bei \code{signal_drawdown} (20 % unter
#' dem Hoch gilt verbreitet als Grenze einer Baisse) mit Wiedereinstieg ab
#' \code{buy_dd = 10} (eigene Wahl), \code{n = 20} bei \code{signal_volatility}
#' (rund ein Boersenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne
#' Quelle).
#'
#' @param x Numerischer Vektor mit Kursniveaus (z. B. \code{df$eu}); seit 1.6.6 auch die Tabelle (wie \code{data}, Spalte
#'     ueber \code{column}; wie bei \code{indicator_*}). Seit 1.6.6
#'   alternativ \code{data} mit \code{column}; ohne \code{trading}
#'   zaehlt jede Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit
#'   Hinweis).
#' @param n Fensterlaenge in Zeilen bzw. Handelstagen (Standard: 200 bei \code{signal_sma}
#'   und \code{signal_ema}, 250 bei \code{signal_momentum}, 20 bei
#'   \code{signal_volatility}).
#' @param fast,slow Fensterlaengen in Zeilen fuer den schnellen und den
#'   langsamen Durchschnitt (Standard 50 und 200; \code{fast < slow}).
#' @param band Hysterese-Band (Standard 0 = keins): bei Durchschnitten in
#'   Prozent des Durchschnitts (1 = 1 %),
#'   bei \code{signal_momentum} und
#'   \code{signal_volatility} in Prozentpunkten um \code{threshold}.
#' @param threshold Schwelle in Prozent: bei \code{signal_momentum} fuer die
#'   Rendite ueber \code{n} Zeilen (Standard 0), bei
#'   \code{signal_volatility} fuer die Volatilitaet in Prozent p. a.
#'   (Standard 25).
#' @param sell_dd,buy_dd Abstand zum Hoch in Prozent (positiv, 20 = 20 %
#'   unter dem Hoch); \code{buy_dd} darf nicht groesser als \code{sell_dd}
#'   sein (Standard 20 und 10).
#' @param window Fenster in Zeilen fuer das rollierende Hoch (Standard
#'   \code{NULL} = laufendes Hoch seit Beginn).
#' @param type Art der Durchschnitte bei \code{signal_crossover}:
#'   \code{"sma"} (Standard) oder \code{"ema"}.
#' @param ppy Zeilen je Jahr fuer die Annualisierung der Volatilitaet. Standard
#'   \code{NULL}: mit \code{data} die Handelstage je Jahr aus den ganzen Daten
#'   (fruehe Werte aendern sich also, wenn Daten angehaengt werden; fuer
#'   Werte ohne Vorgriff \code{ppy} fest angeben); bei einem Vektor seit
#'   1.7.0 der gemeinsame Standard der Vektorform 252 mit Hinweis (bis 1.6.6
#'   365.25, mit \code{trading} Pflicht).
#' @param lag Verzoegerung der Signale in Zeilen (Standard 0; z. B. 1, um
#'   erst in der Folgezeile zu handeln). Die ersten \code{lag} Zeilen sind
#'   \code{FALSE}.
#'   Mit \code{lag = 0} handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
#'   kennt man erst nach Boersenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht trendenden
#'   Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit \code{lag = 0} im Median 5,5
#'   Prozentpunkte ueber \code{lag = 1}. Empfohlen ist \code{lag = 1} (Handel am Folgetag wie in
#'   \code{\link{tactical_simulation}}); seit 1.7.0 gibt \code{lag = 0} einen Hinweis, die Zahlen bleiben gleich.
#' @param lag_column Seit 1.7.0, nur mit \code{data}: Spalte (Anlage), in
#'   deren Handelstagen \code{lag} zaehlt (Handelstage wie bei den
#'   Indikatoren); Standard \code{NULL} = Handelstage von \code{column}.
#'   Damit wirkt ein Signal aus einer Hilfsreihe (z. B. einem Zins mit der
#'   Rolle \code{"stufe"}) erst am \code{lag}-ten Handelstag der Anlage; an
#'   den uebrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage.
#' @param ... Bei \code{signal_combine}: Signal-Listen \code{list(buy, sell)}
#'   gleicher Laenge (sonst Fehler).
#' @param op Verknuepfung bei \code{signal_combine}: \code{"and"} (Standard)
#'   oder \code{"or"}.
#' @param data,column Seit 1.6.6: Tabelle mit Spalte
#'   \code{date} und der Kursspalte \code{column} statt \code{x}. Handelstage wie
#'   bei den Indikatoren: Attribut \code{filled} aus \code{series_align}, ohne
#'   \code{filled} bei Kalendertagsdaten mit Sonntagszeilen Tage mit
#'   unveraendertem Kurs keine Handelstage, seit 1.7.0 auch Zeilen ohne Kurs
#'   (\code{NA}, \code{NaN}; Hinweis mit Spalte und Zahl); Rechnung wie bei \code{trading}.
#'   Ergebnis eine Zeile je Zeile von \code{data}. Seit 1.7.0 zaehlen Fenster und
#'   \code{lag} bei einer Spalte mit der Rolle \code{"stufe"} (\code{\link{series_roles}},
#'   z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum
#'   naechsten (auch zwischen den Zeilen einer Handelstagstabelle und in
#'   Zeilen ohne Wert), gerechnet wird auf allen Kalendertagen von der ersten
#'   bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von \code{data}
#'   (gleich fuer eine Kalender- und eine Handelstagstabelle mit denselben
#'   Werten).
#' @param trading Seit 1.6.6: nur bei einem Vektor \code{x}:
#'   Handelstage als logischer Vektor ohne NA, ein Wert je Zeile (z. B.
#'   \code{series_trading_days(data, "spx")}). Gerechnet wird nur auf den
#'   Handelstagen (Fenster, \code{lag} und Rendite in Handelstagen), an den
#'   uebrigen Zeilen gilt das Signal des vorigen Handelstags (davor
#'   \code{FALSE}). Standard \code{NULL}: alle Zeilen.
#' @return \code{list(buy, sell)} mit logischen Vektoren der Laenge von
#'   \code{x} (NA als \code{FALSE}). Seit 1.7.0 ergibt bei \code{signal_sma}, \code{signal_ema} und
#'   \code{signal_crossover} ein Gleichstand von Kurs und Mittel (relativ hoechstens 1e-12 auseinander, z. B. auf
#'   einem konstanten Kurs) weder ein Kauf- noch ein Verkaufssignal: der Zustand bleibt, auf einer von Beginn an
#'   konstanten Reihe also der Startzustand des verwendenden Bausteins (\code{\link{simulation}}: ohne Bestand, das
#'   Geld wartet auf das Kaufsignal; \code{\link{signal_state}}: \code{initial}). Gleichheit mit einer festen
#'   Schwelle (\code{signal_momentum}, \code{signal_drawdown}, \code{signal_volatility}) gilt wie bisher.
#' @seealso [signal_state()], [tactical_rules()], [signal_analysis()],
#'   [param_search()]
#' @examples
#' set.seed(1)
#' x <- 100 * cumprod(1 + rnorm(1000, 2e-4, 0.01))
#' s <- signal_sma(x, 200, band = 1)
#' table(s$buy)
#' both <- signal_combine(signal_sma(x, 200), signal_volatility(x, 20, threshold = 25))
#' # Direkt in simulation(): Signale als Spalten anhaengen
#' d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = 1000), A = x)
#' s <- signal_sma(d$A, 200, band = 1, lag = 1)
#' d$buy <- s$buy; d$sell <- s$sell
#' res <- simulation(d, create_strategy(A = asset_config("etf", "signal",
#'                     signal_buy = "buy", signal_sell = "sell")))
#' # In einer Strategie-Spezifikation:
#' spec <- list(strategy = create_strategy(A = asset_config("etf", "signal",
#'                signal_buy = "buy", signal_sell = "sell")),
#'              signal = function(df) signal_sma(df$A, 200))
#' @name signals
NULL

#' @rdname signals
#' @export
signal_sma <- function(x = NULL, n = 200, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL,
                         lag_column = NULL) {
  fn <- "signal_sma"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n"); chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  x <- .sig_tage(inp$x, mk$mask)
  .sig_aus(inp, .sig_kern("band", mk$mask, lk, x, .sig_sma(x, n), band), lag, lag_column)
}

#' @rdname signals
#' @export
signal_ema <- function(x = NULL, n = 200, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL,
                         lag_column = NULL) {
  fn <- "signal_ema"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n"); chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  .sig_ema_na(if (is.null(mk$mask)) inp$x else as.numeric(inp$x)[mk$mask], fn)
  x <- .sig_tage(inp$x, mk$mask)
  .sig_aus(inp, .sig_kern("band", mk$mask, lk, x, .sig_ema(x, n), band), lag, lag_column)
}

#' @rdname signals
#' @export
signal_crossover <- function(x = NULL, fast = 50, slow = 200, type = c("sma", "ema"), band = 0, lag = 0, trading = NULL,
                             data = NULL, column = NULL, lag_column = NULL) {
  fn <- "signal_crossover"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(fast, fn, "fast"); .sig_win(slow, fn, "slow")
  type <- .sl_arg(type, "signal_crossover")
  if (fast >= slow) stop(chk_msg("b2b.m_signal_crossover"))
  chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  if (type == "ema") .sig_ema_na(if (is.null(mk$mask)) inp$x else as.numeric(inp$x)[mk$mask], fn)
  x <- .sig_tage(inp$x, mk$mask)
  ma <- if (type == "sma") .sig_sma else .sig_ema
  .sig_aus(inp, .sig_kern("band", mk$mask, lk, ma(x, fast), ma(x, slow), band), lag, lag_column)
}

#' @rdname signals
#' @export
signal_momentum <- function(x = NULL, n = 250, threshold = 0, band = 0, lag = 0, trading = NULL, data = NULL,
                            column = NULL, lag_column = NULL) {
  fn <- "signal_momentum"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n"); chk_num1(threshold, fn, "threshold"); chk_num1(band, fn, "band", lo = 0)
  .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  .sig_aus(inp, .sig_kern("momentum", mk$mask, lk, .sig_tage(inp$x, mk$mask), NULL, c(n, threshold, band)), lag,
           lag_column)
}

#' @rdname signals
#' @export
signal_drawdown <- function(x = NULL, sell_dd = 20, buy_dd = 10, window = NULL, lag = 0, trading = NULL, data = NULL,
                            column = NULL, lag_column = NULL) {
  fn <- "signal_drawdown"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  chk_num1(sell_dd, fn, "sell_dd", lo = 0, lo_open = TRUE, hi = 100)
  chk_num1(buy_dd, fn, "buy_dd", lo = 0, lo_open = TRUE, hi = 100)
  .sig_win(window, fn, "window", null_ok = TRUE); .sig_win(lag, fn, "lag", lo = 0)
  if (buy_dd > sell_dd) stop(chk_msg("b2b.m_signal_drawdown"))
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  x <- .sig_tage(inp$x, mk$mask)
  # NA unterbricht das Hoch nicht (nur die eigene Zeile ohne Signal); laufendes Hoch seit 1.7.0 im Signal-Kern, mit
  # window seit 1.6.3 gleitendes Maximum im Kern (roll_max_core, O(m); bei Gleichstand das erste Auftreten wie max())
  peak <- if (!is.null(window)) .Call(C_roll_max_core, ifelse(is.na(x), -Inf, x), as.integer(window), 0L)
  .sig_aus(inp, .sig_kern("drawdown", mk$mask, lk, x, peak, c(sell_dd, buy_dd)), lag, lag_column)
}

#' @rdname signals
#' @export
signal_volatility <- function(x = NULL, n = 20, threshold = 25, band = 0, ppy = NULL, lag = 0, trading = NULL,
                              data = NULL, column = NULL, lag_column = NULL) {
  fn <- "signal_volatility"
  # seit 1.6.5: n >= 2 (Varianz eines Werts ist 0), Kurse > 0 (log)
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n", lo = 2); chk_num1(threshold, fn, "threshold", lo = 0); chk_num1(band, fn, "band", lo = 0)
  chk_num1(ppy, fn, "ppy", lo = 0, lo_open = TRUE, null_ok = TRUE); .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  x <- as.numeric(inp$x)
  if (any(x <= 0, na.rm = TRUE)) chk_stop("b2.kurs_positiv", fn)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  # ppy: Standard NULL bei einer Tabelle Handelstage je Jahr aus den Daten; seit 1.7.0 bei einem Vektor (mit und ohne
  # trading) der gemeinsame Standard der Vektorform 252 mit Hinweis (bis 1.6.6 365.25, mit trading Pflicht)
  if (is.null(ppy)) {
    if (inp$tab) {
      if (length(x) && !is.finite(mk$ppy)) chk_stop("i1a.ppy_unbestimmt", fn, column)
      ppy <- mk$ppy
    } else {
      ppy <- 252
      message(chk_msg("kal.ppy_vektor", fn))
    }
  }
  if (!length(x)) return(list(buy = logical(0), sell = logical(0)))   # seit 1.6.4: leer statt eines Phantomwerts
  # Volatilitaet der Log-Renditen auf den Handelstagen und Vergleiche (v <= threshold - band, v > threshold + band)
  # seit 1.7.0 im Kern (sig_volatility, core/slk_ind_signal.h)
  # seit 1.7.0 ergibt ein Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis
  # 1.6.6 still Rendite 0)
  z <- .Call(C_sig_cond, x, mk$mask, as.integer(n), as.double(ppy), as.double(threshold), as.double(band),
             as.double(lk), 1)
  if (z$fehl > 0) warning(chk_msg("kal.sig_fehlrendite", fn, as.integer(z$fehl)), call. = FALSE)
  .sig_aus(inp, list(buy = z$buy, sell = z$sell), lag, lag_column)
}

#' @rdname signals
#' @export
signal_combine <- function(..., op = c("and", "or")) {
  op <- .sl_arg(op, "signal_combine")
  s <- list(...)
  if (!length(s)) stop(chk_msg("b2b.m_signal_combine"))
  # seit 1.6.4: je Signal eine Liste mit buy und sell, jeweils TRUE/FALSE oder 0/1 (NA
  # erlaubt, bleibt NA); 0/1 als Wahrheitswerte (bis 1.6.3 wandelte R Zahlen mit Warnung, Python las NaN und Text
  # als TRUE)
  sig_ok <- function(v) is.null(dim(v)) && (is.logical(v) || (is.numeric(v) && !is.factor(v) && all(is.na(v) | v == 0 | v == 1)))
  for (i in seq_along(s)) {
    z <- s[[i]]
    if (!is.list(z) || is.data.frame(z) || !all(c("buy", "sell") %in% names(z)) || !sig_ok(z$buy) || !sig_ok(z$sell))
      chk_stop("e1.signal", "signal_combine", i)
    if (is.numeric(z$buy)) s[[i]]$buy <- as.logical(z$buy)
    if (is.numeric(z$sell)) s[[i]]$sell <- as.logical(z$sell)
  }
  len <- vapply(s, function(z) length(z$buy), 1L)
  if (any(len != len[1]) || any(vapply(s, function(z) length(z$sell), 1L) != len))
    stop(chk_msg("b2b.m_sig_ok", paste(len, collapse = ", ")))
  bs <- lapply(s, `[[`, "buy"); ss <- lapply(s, `[[`, "sell")
  # seit 1.7.0 im Kern (sl_sig_combine, dreiwertig wie & bzw. |): Mit Attributen an einer Eingabe (bis 1.6.6 der Weg
  # ueber cbind/apply) traegt das Ergebnis die Namen der ersten Eingabe mit Namen; zeilenweise, auch bei Zeitreihen
  plain <- function(l) all(vapply(l, function(z) is.logical(z) && is.null(attributes(z)), TRUE))
  allg <- !(plain(bs) && plain(ss))
  seite <- function(l, alle) {
    z <- .Call(C_sl_sig_combine, l, alle, allg)
    v <- z$werte
    if (z$quelle > 0L) names(v) <- names(l[[z$quelle]])
    v
  }
  list(buy = seite(bs, op == "and"), sell = seite(ss, op != "and"))
}

# --- Seit 1.6.6: Bindeglieder zwischen Indikatoren und Signalen (Skizze S1).
# Pegel wie signal_*: buy/sell gelten, solange der Wert auf der jeweiligen Seite liegt; Hysterese ueber die beiden
# Schwellen bzw. band. Eingabe, Handelstage und lag wie die Signale (lag in Handelstagen). Hilfeseite
# r/man/signal_threshold.Rd ---

#' Schwellensignal fuer Indikatoren
#'
#' Siehe die Hilfeseite \code{signal_threshold}.
#' @export
#' @noRd
signal_threshold <- function(x = NULL, buy = NULL, sell = NULL, band = 0, lag = 0, trading = NULL, data = NULL,
                             column = NULL, lag_column = NULL) {
  fn <- "signal_threshold"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  if (is.null(buy)) chk_stop("fehlt", fn, "buy")
  chk_num1(buy, fn, "buy")
  if (is.null(sell)) chk_stop("fehlt", fn, "sell")
  chk_num1(sell, fn, "sell")
  if (buy == sell) chk_stop("i2.buy_sell", fn)
  chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  # buy < sell: kaufen unterhalb (z. B. RSI 30/70), sonst oberhalb; Gleichheit mit der Kaufschwelle kauft, mit der
  # Verkaufsschwelle verkauft nicht (Sonderfallliste S1.2, S1.3)
  .sig_aus(inp, .sig_kern("schwelle", mk$mask, lk, .sig_tage(inp$x, mk$mask), NULL, c(buy, sell, band, buy < sell)),
           lag, lag_column)
}

#' Kreuzungssignal zweier Reihen
#'
#' Siehe die Hilfeseite \code{signal_threshold}.
#' @export
#' @noRd
signal_cross <- function(x = NULL, y = NULL, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL,
                         lag_column = NULL) {
  fn <- "signal_cross"
  inp <- .sig_in_head(fn, x, data, column, extra = y); data <- inp$data
  if (is.null(y)) chk_stop("fehlt", fn, "y")
  yv <- if (inp$tab) {
    chk_name1(y, fn, "y"); chk_cols(inp$data0, y, fn); .e5_numcols(inp$data0, y, fn)
    as.numeric(data[[y]])
  } else {
    chk_nofactor(y, fn, "y")
    if (!(is.null(dim(y)) && (is.numeric(y) || (is.logical(y) && all(is.na(y)))))) chk_stop("zahlen", fn, "y")
    if (length(y) != length(inp$x)) chk_stop("laenge", fn, "y", length(inp$x))
    as.numeric(y)
  }
  chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  lk <- .sig_lag_pruefen(fn, inp, lag, lag_column)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  # seit 1.6.6: Vergleich Zeile fuer Zeile (auch gegen eine Spalte y, die sich selten aendert); nur lag zaehlt
  # Handelstage von x (dann gilt an den uebrigen Zeilen das Signal des vorigen Handelstags)
  mask <- if (is.null(lag_column) && lag > 0) mk$mask
  # Band relativ zu |y|: fuer y >= 0 wie signal_crossover y (1 +- band/100)
  .sig_aus(inp, .sig_kern("kreuz", mask, lk, .sig_tage(inp$x, mask), .sig_tage(yv, mask), band), lag, lag_column)
}

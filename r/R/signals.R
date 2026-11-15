# =============================================================================
#  signals.R  —  Parametrisierbare Signal-Bausteine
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

#' Rollierender Mittelwert (Fenster n, inklusive aktueller Zeile; NA nur fuer
#' Fenster, die einen fehlenden Wert enthalten)
#' @keywords internal
#' @noRd
.roll_mean <- function(x, n) .roll_mean_core(as.numeric(x), as.integer(n))   # Kern in C++ (kompensierte Summe)

#' Rollierende Varianz/Kovarianz (Populationsform, Zwei-Pass in C++)
#' @keywords internal
#' @noRd
.roll_var <- function(x, n) { x <- as.numeric(x); .roll_cov_core(x, x, as.integer(n)) }
#' Rollierende Kovarianz (Populationsform, Zwei-Pass in C++)
#' @keywords internal
#' @noRd
.roll_cov <- function(x, y, n) .roll_cov_core(as.numeric(x), as.numeric(y), as.integer(n))

#' Exponentieller gleitender Durchschnitt (Start mit SMA der ersten n Werte)
#' @keywords internal
#' @noRd
# seit 1.6.5: fuehrende NA werden uebersprungen (Start mit dem SMA der ersten n
# vorhandenen Werte; bis 1.6.4 schaltete ein fehlender erster Kurs das Signal fuer die ganze Reihe ab)
.ema <- function(x, n) {
  m0 <- length(x); f <- which(!is.na(x))[1]
  if (!is.na(f) && f > 1L) { out <- rep(NA_real_, m0); out[f:m0] <- .ema(x[f:m0], n); return(out) }
  n <- as.integer(n); m <- length(x); out <- rep(NA_real_, m)
  if (n < 1L || n > m) return(out)
  a <- 2 / (n + 1)
  out[n] <- mean(x[1:n])
  if (n < m) out[(n + 1L):m] <- .sl_filter(a * x[(n + 1L):m], 1 - a, method = "recursive", init = out[n])
  out
}

# Einfacher und exponentieller Durchschnitt der Signale seit 1.6.6 ueber den Indikatorkern (indicator_ma, Methoden sma
# und ema mit Start als SMA; dieselben Bits wie .roll_mean und .ema): SMA auf der ganzen Reihe (NA nur fuer Fenster
# mit fehlendem Wert); EMA von der ersten vorhandenen Zeile bis vor den naechsten fehlenden Wert, danach NA. Mit
# unendlichen Kursen rechnet die EMA wie bisher (.ema), weil der Kern dort einen Abschnitt beendet.
.sig_kern_ma <- function(x, n, ema) {
  par <- c(n, NaN, if (ema) 1 else NaN, NaN, NaN, NaN, NaN)
  .Call(C_ind_run, 5L, if (ema) 4L else 1L, x, NULL, NULL, par, c(1L, 1L))$out
}
.sig_sma <- function(x, n) .sig_kern_ma(as.numeric(x), as.numeric(n), FALSE)
.sig_ema <- function(x, n) {
  x <- as.numeric(x)
  if (any(is.infinite(x))) return(.ema(x, n))
  m <- length(x); out <- rep(NA_real_, m)
  f <- which(!is.na(x))[1L]
  if (is.na(f)) return(out)
  g <- which(is.na(x[f:m]))[1L]
  e <- if (is.na(g)) m else f + g - 2L
  out[f:e] <- .sig_kern_ma(x[f:e], as.numeric(n), TRUE)
  out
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
#' zaehlt als Zahlenvektor). Fenster (n, fast, slow, window) eine einzelne endliche Zahl >= 1, lag
#' >= 0, jeweils hoechstens .Machine$integer.max; seit 1.6.4 ganze Zahlen (bis dahin wurden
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

#' Signale um k Zeilen verzoegern und NA bereinigen
#' @keywords internal
#' @noRd
.sig_out <- function(buy, sell, lag = 0L) {
  lag <- as.integer(lag)
  if (lag > 0L) {
    m <- length(buy)
    lag <- min(lag, m)   # seit 1.6.4: lag >= Laenge ergibt nur FALSE (bis 1.6.3 R-Fehler, Python falsche Laenge)
    buy <- c(rep(FALSE, lag), buy[seq_len(m - lag)])
    sell <- c(rep(FALSE, lag), sell[seq_len(m - lag)])
  }
  buy[is.na(buy)] <- FALSE; sell[is.na(sell)] <- FALSE
  list(buy = as.logical(buy), sell = as.logical(sell))
}

# Signale auf Handelstagen (seit 1.6.6): Eingabe als Vektor x (optional mit Maske trading) oder
# als Tabelle data mit Spalte column (Handelstage wie die Indikatoren: Kern trading_mask, Modus "auto", Attribut filled,
# sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag). Erst die Tabelle pruefen (x muss dann fehlen), beim Vektor wie bisher .sig_x zuerst.
.sig_in_head <- function(fn, x, data, column) {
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
  list(x = as.numeric(data[[column]]), tab = TRUE, data = data)
}
# Maske je Zeile (NULL = alle Zeilen) und ppy der Handelstage (NA ohne Datum); Hinweis bei Vektoren ohne Maske, die
# nach Kalendertagsdaten aussehen (Meldung der Indikatoren)
.sig_in_mask <- function(fn, inp, trading, data, column) {
  xv <- as.numeric(inp$x)
  if (inp$tab) {
    if (!is.null(trading)) chk_stop("i1a.trading_tabelle", fn)
    day <- if (nrow(data)) as.numeric(.e5_data_dates(data, fn, paste0(fn, ": data$date"))) else numeric(0)
    mk <- .Call(C_ind_mask, xv, .ind_filled(data, column, day), day, .IND_MASK[["auto"]])
    # seit 1.6.6 Hinweis bei auffaellig vielen Werktagen mit unveraendertem Kurs (ruhige Reihe; Ergebnis unveraendert)
    k <- mk$counts[3L]; w <- (floor(day) + 4) %% 7; nw <- sum(w >= 1 & w <= 5)
    if (k > 0 && 20 * k > nw) message(chk_msg("bs.hinweis_ruhig", fn, column, k, nw))
    return(list(mask = mk$mask, ppy = mk$ppy, muster = NA))
  }
  if (!is.null(trading)) {
    if (!(is.logical(trading) && is.null(dim(trading)) && length(trading) == length(xv) && !anyNA(trading)))
      chk_stop("i1a.trading", fn)
    return(list(mask = trading, ppy = NA_real_, muster = NA))
  }
  mk <- .Call(C_ind_mask, xv, NULL, NULL, .IND_MASK[["vektor"]])
  w <- mk$counts[5L]
  mu <- w >= 4 && 5 * mk$counts[4L] >= 4 * w
  if (mu) message(chk_msg("i1a.hinweis_muster", fn, mk$counts[4L], w))
  # muster: Wochenendmuster erkannt (TRUE), sicher keins (FALSE, ab 4 Wochen), sonst NA
  list(mask = NULL, ppy = NA_real_, muster = if (w >= 4) mu else NA)
}
# Rechnung f(x) -> list(buy, sell) (Bedingungen) auf den Handelstagen, lag in Handelstagen, dann auf alle Zeilen
# fortgeschrieben (vor dem ersten Handelstag FALSE)
.sig_run <- function(x, mask, lag, f) {
  if (is.null(mask) || all(mask)) { z <- f(x); return(.sig_out(z[[1L]], z[[2L]], lag)) }
  z <- f(x[mask]); o <- .sig_out(z[[1L]], z[[2L]], lag)
  k <- cumsum(mask)
  ex <- function(v) { r <- logical(length(k)); r[k > 0L] <- v[k[k > 0L]]; r }
  list(buy = ex(o$buy), sell = ex(o$sell))
}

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
#'     \code{threshold - band}, Verkauf ueber \code{threshold + band}.}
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
#' Boersentage), \code{sell_dd = 20} bei \code{signal_drawdown} (20 \% unter
#' dem Hoch gilt verbreitet als Grenze einer Baisse) mit Wiedereinstieg ab
#' \code{buy_dd = 10} (eigene Wahl), \code{n = 20} bei \code{signal_volatility}
#' (rund ein Boersenmonat) mit der Schwelle 25 \% p. a. (eigene Wahl ohne
#' Quelle).
#'
#' @param x Numerischer Vektor mit Kursniveaus (z. B. \code{df$eu}).
#' @param n Fensterlaenge in Zeilen (Standard: 200 bei \code{signal_sma}
#'   und \code{signal_ema}, 250 bei \code{signal_momentum}, 20 bei
#'   \code{signal_volatility}).
#' @param fast,slow Fensterlaengen in Zeilen fuer den schnellen und den
#'   langsamen Durchschnitt (Standard 50 und 200; \code{fast < slow}).
#' @param band Hysterese-Band (Standard 0 = keins): bei Durchschnitten in
#'   Prozent des Durchschnitts (1 = 1 %), bei \code{signal_momentum} und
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
#'   \code{NULL}: bei einem Vektor ohne \code{trading} 365.25 (wie bis 1.6.5),
#'   mit \code{data} seit 1.6.6 die Handelstage je Jahr aus den Daten,
#'   bei einem Vektor mit \code{trading} Pflicht. Zeigt ein Vektor ohne
#'   \code{trading} und \code{ppy} ab 4 Wochen kein Wochenendmuster (eher Handelstagsdaten), kommt ein
#'   Hinweis; das Ergebnis bleibt gleich.
#' @param trading,data,column Seit 1.6.6: Handelstage als
#'   logischer Vektor zu \code{x} oder Tabelle \code{data} mit Kursspalte
#'   \code{column} statt \code{x}; siehe die Hilfeseite.
#' @param lag Verzoegerung der Signale in Zeilen (Standard 0; z. B. 1, um
#'   erst in der Folgezeile zu handeln). Die ersten \code{lag} Zeilen sind
#'   \code{FALSE}.
#' @param ... Bei \code{signal_combine}: Signal-Listen \code{list(buy, sell)}
#'   gleicher Laenge (sonst Fehler).
#' @param op Verknuepfung bei \code{signal_combine}: \code{"and"} (Standard)
#'   oder \code{"or"}.
#' @return \code{list(buy, sell)} mit logischen Vektoren der Laenge von
#'   \code{x} (NA als \code{FALSE}).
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
signal_sma <- function(x = NULL, n = 200, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL) {
  fn <- "signal_sma"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n"); chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  .sig_run(inp$x, mk$mask, lag, function(x) {
    s <- .sig_sma(x, n)
    list(x >= s * (1 + band / 100), x < s * (1 - band / 100))
  })
}

#' @rdname signals
#' @export
signal_ema <- function(x = NULL, n = 200, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL) {
  fn <- "signal_ema"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n"); chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  .sig_ema_na(if (is.null(mk$mask)) inp$x else as.numeric(inp$x)[mk$mask], fn)
  .sig_run(inp$x, mk$mask, lag, function(x) {
    s <- .sig_ema(x, n)
    list(x >= s * (1 + band / 100), x < s * (1 - band / 100))
  })
}

#' @rdname signals
#' @export
signal_crossover <- function(x = NULL, fast = 50, slow = 200, type = c("sma", "ema"), band = 0, lag = 0, trading = NULL,
                             data = NULL, column = NULL) {
  fn <- "signal_crossover"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(fast, fn, "fast"); .sig_win(slow, fn, "slow")
  type <- match.arg(type)
  if (fast >= slow) stop(chk_msg("b2b.m_signal_crossover"))
  chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  if (type == "ema") .sig_ema_na(if (is.null(mk$mask)) inp$x else as.numeric(inp$x)[mk$mask], fn)
  .sig_run(inp$x, mk$mask, lag, function(x) {
    f <- if (type == "sma") .sig_sma(x, fast) else .sig_ema(x, fast)
    s <- if (type == "sma") .sig_sma(x, slow) else .sig_ema(x, slow)
    list(f >= s * (1 + band / 100), f < s * (1 - band / 100))
  })
}

#' @rdname signals
#' @export
signal_momentum <- function(x = NULL, n = 250, threshold = 0, band = 0, lag = 0, trading = NULL, data = NULL,
                            column = NULL) {
  fn <- "signal_momentum"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n"); chk_num1(threshold, fn, "threshold"); chk_num1(band, fn, "band", lo = 0)
  .sig_win(lag, fn, "lag", lo = 0)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  .sig_run(inp$x, mk$mask, lag, function(x) {
    x <- as.numeric(x); m <- length(x); n <- as.integer(n)
    r <- rep(NA_real_, m)
    if (n < m) r[(n + 1L):m] <- 100 * (x[(n + 1L):m] / x[1:(m - n)] - 1)
    list(r >= threshold + band, r < threshold - band)
  })
}

#' @rdname signals
#' @export
signal_drawdown <- function(x = NULL, sell_dd = 20, buy_dd = 10, window = NULL, lag = 0, trading = NULL, data = NULL,
                            column = NULL) {
  fn <- "signal_drawdown"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  chk_num1(sell_dd, fn, "sell_dd", lo = 0, lo_open = TRUE, hi = 100)
  chk_num1(buy_dd, fn, "buy_dd", lo = 0, lo_open = TRUE, hi = 100)
  .sig_win(window, fn, "window", null_ok = TRUE); .sig_win(lag, fn, "lag", lo = 0)
  if (buy_dd > sell_dd) stop(chk_msg("b2b.m_signal_drawdown"))
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  .sig_run(inp$x, mk$mask, lag, function(x) .sig_dd(x, sell_dd, buy_dd, window))
}

# Rechnung von signal_drawdown (Bedingungen buy, sell) auf einem Vektor
.sig_dd <- function(x, sell_dd, buy_dd, window) {
  x <- as.numeric(x)
  xp <- ifelse(is.na(x), -Inf, x)                              # NA unterbricht das Hoch nicht (nur die eigene Zeile ohne Signal)
  peak <- if (is.null(window)) cummax(xp) else {
    w <- as.integer(window); m <- length(x)
    # seit 1.6.3 gleitendes Maximum im Kern (roll_max_core, O(m); bei Gleichstand das erste Auftreten wie max());
    # Fenster < 1, NA oder mehrere Werte wie bisher
    if (length(w) == 1L && !is.na(w) && w >= 1L) .Call(C_roll_max_core, xp, w, 0L)
    else vapply(seq_len(m), function(i) max(xp[max(1L, i - w + 1L):i]), 0)
  }
  dd <- 100 * (1 - x / peak)
  list(dd < buy_dd, dd >= sell_dd)
}

#' @rdname signals
#' @export
signal_volatility <- function(x = NULL, n = 20, threshold = 25, band = 0, ppy = NULL, lag = 0, trading = NULL,
                              data = NULL, column = NULL) {
  fn <- "signal_volatility"
  # seit 1.6.5: n >= 2 (Varianz eines Werts ist 0), Kurse > 0 (log)
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  .sig_win(n, fn, "n", lo = 2); chk_num1(threshold, fn, "threshold", lo = 0); chk_num1(band, fn, "band", lo = 0)
  chk_num1(ppy, fn, "ppy", lo = 0, lo_open = TRUE, null_ok = TRUE); .sig_win(lag, fn, "lag", lo = 0)
  x <- as.numeric(inp$x)
  if (any(x <= 0, na.rm = TRUE)) chk_stop("b2.kurs_positiv", fn)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  # ppy seit 1.6.6: Standard NULL = 365.25 bei einem Vektor ohne trading (wie bisher), bei einer
  # Tabelle Handelstage je Jahr aus den Daten; Vektor mit trading: Pflicht (kein Datum)
  if (is.null(ppy)) {
    if (inp$tab) {
      if (length(x) && !is.finite(mk$ppy)) chk_stop("i1a.ppy_unbestimmt", fn, column)
      ppy <- mk$ppy
    } else if (!is.null(trading)) chk_stop("i1a.ppy_fehlt", fn)
    else {
      ppy <- 365.25
      # seit 1.6.6: Hinweis, wenn der Vektor kein Wochenendmuster zeigt (dann eher Handelstagsdaten; Ergebnis unveraendert)
      if (isFALSE(mk$muster)) message(chk_msg("bs.hinweis_ppy", fn))
    }
  }
  if (!length(x)) return(list(buy = logical(0), sell = logical(0)))   # seit 1.6.4: leer statt eines Phantomwerts
  .sig_run(x, mk$mask, lag, function(x) {
    r <- c(NA, diff(log(x)))
    r0 <- r; r0[is.na(r0)] <- 0
    v <- 100 * sqrt(pmax(.roll_var(r0, n), 0) * n / max(n - 1, 1) * ppy)
    v[seq_len(min(n, length(v)))] <- NA
    list(v <= threshold - band, v > threshold + band)
  })
}

#' @rdname signals
#' @export
signal_combine <- function(..., op = c("and", "or")) {
  op <- match.arg(op)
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
  # seit 1.6.3 fuer reine logische Vektoren (wie aus den signal_*-Funktionen) elementweise mit & bzw. |: gleiche Werte
  # wie apply(, 1, all/any), auch mit NA; sonst (Zahlen, Attribute) wie bisher zeilenweise
  plain <- function(l) all(vapply(l, function(z) is.logical(z) && is.null(attributes(z)), TRUE))
  if (plain(bs) && plain(ss)) {
    if (op == "and") return(list(buy = Reduce(`&`, bs), sell = Reduce(`|`, ss)))
    return(list(buy = Reduce(`|`, bs), sell = Reduce(`&`, ss)))
  }
  B <- do.call(cbind, bs); S <- do.call(cbind, ss)
  if (op == "and") list(buy = apply(B, 1, all), sell = apply(S, 1, any))
  else list(buy = apply(B, 1, any), sell = apply(S, 1, all))
}

# --- Seit 1.6.6: Bindeglieder zwischen Indikatoren und Signalen (Skizze S1).
# Pegel wie signal_*: buy/sell gelten, solange der Wert auf der jeweiligen Seite liegt; Hysterese ueber die beiden
# Schwellen bzw. band. Eingabe, Handelstage und lag wie die Signale (lag in Handelstagen). Hilfeseite
# r/man/signal_threshold.Rd ---

#' Schwellensignal fuer Indikatoren
#'
#' Siehe die Hilfeseite \code{signal_threshold}.
#' @export
signal_threshold <- function(x = NULL, buy = NULL, sell = NULL, band = 0, lag = 0, trading = NULL, data = NULL,
                             column = NULL) {
  fn <- "signal_threshold"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  if (is.null(buy)) chk_stop("fehlt", fn, "buy")
  chk_num1(buy, fn, "buy")
  if (is.null(sell)) chk_stop("fehlt", fn, "sell")
  chk_num1(sell, fn, "sell")
  if (buy == sell) chk_stop("i2.buy_sell", fn)
  chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  # buy < sell: kaufen unterhalb (z. B. RSI 30/70), sonst oberhalb; Gleichheit mit der Kaufschwelle kauft, mit der
  # Verkaufsschwelle verkauft nicht (Sonderfallliste S1.2, S1.3)
  .sig_run(inp$x, mk$mask, lag, function(x) {
    x <- as.numeric(x)
    if (buy < sell) list(x <= buy - band, x > sell + band) else list(x >= buy + band, x < sell - band)
  })
}

#' Kreuzungssignal zweier Reihen
#'
#' Siehe die Hilfeseite \code{signal_threshold}.
#' @export
signal_cross <- function(x = NULL, y = NULL, band = 0, lag = 0, trading = NULL, data = NULL, column = NULL) {
  fn <- "signal_cross"
  inp <- .sig_in_head(fn, x, data, column); data <- inp$data
  if (is.null(y)) chk_stop("fehlt", fn, "y")
  yv <- if (inp$tab) {
    chk_name1(y, fn, "y"); chk_cols(data, y, fn); .e5_numcols(data, y, fn)
    as.numeric(data[[y]])
  } else {
    chk_nofactor(y, fn, "y")
    if (!(is.null(dim(y)) && (is.numeric(y) || (is.logical(y) && all(is.na(y)))))) chk_stop("zahlen", fn, "y")
    if (length(y) != length(inp$x)) chk_stop("laenge", fn, "y", length(inp$x))
    as.numeric(y)
  }
  chk_num1(band, fn, "band", lo = 0); .sig_win(lag, fn, "lag", lo = 0)
  mk <- .sig_in_mask(fn, inp, trading, data, column)
  # seit 1.6.6: Vergleich Zeile fuer Zeile (auch gegen eine Spalte y, die sich selten aendert); nur lag zaehlt
  # Handelstage von x (dann gilt an den uebrigen Zeilen das Signal des vorigen Handelstags)
  mask <- if (lag > 0) mk$mask
  xv <- as.numeric(inp$x)
  # Band relativ zu |y|: fuer y >= 0 wie signal_crossover y (1 +- band/100)
  .sig_run(seq_along(xv), mask, lag, function(i) {
    a <- xv[i]; b <- yv[i]
    up <- ifelse(b >= 0, b * (1 + band / 100), b * (1 - band / 100))
    lo <- ifelse(b >= 0, b * (1 - band / 100), b * (1 + band / 100))
    list(a >= up, a < lo)
  })
}

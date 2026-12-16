# =============================================================================
#  idx_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
#  index_total_return()  Kurs- zu Total-Return-Index (Dividenden, Quellensteuer)
#
# .Call-Huellen: src/b_idx.cpp (C_sl_idx_total_return), registriert in src/init.cpp; Rechnung in slc_idx_idx.cpp,
#   slc_idx_idx.h (Kopien von core/).
# =============================================================================


#' Total-Return-Index aus Kursindex und Ausschuettungen
#'
#' \deqn{r_t = \frac{P_t + D_t (1 - w)}{P_{t-1}} - 1 + \frac{y_t}{100}(1-w)\frac{\Delta t}{365.25}}
#' mit Ausschuettung je Anteil \eqn{D_t} am Ex-Tag, Quellensteuer \eqn{w} und
#' alternativ laufend aufgezinster Dividendenrendite \eqn{y_t} (Prozent p. a.).
#' \eqn{\Delta t} ist der Abstand zur Vorzeile in Kalendertagen.
#'
#' Wandelt einen Kursindex (Preisindex ohne Ausschuettungen) in einen
#' Total-Return-Index um (Ausschuettungen nach Quellensteuer reinvestiert).
#' Arbeitet auf Vektoren; das Ergebnis kann direkt als neue Kursspalte in
#' den data.frame fuer [simulation()] geschrieben werden. Werden \code{dividends} und
#' \code{yield} zugleich angegeben, wirken beide.
#'
#' @param price Kursreihe als numerischer Vektor (Niveaus); NA werden per
#'   LOCF gefuellt.
#' @param dividends Ausschuettung je Anteil in Waehrungseinheiten am Ex-Tag
#'   (numerischer Vektor gleicher Laenge, 0 oder NA an Tagen ohne
#'   Ausschuettung). Standard \code{NULL} = keine.
#'   Seit 1.6.4 ein Fehler bei anderer Laenge.
#' @param yield Dividendenrendite in Prozent p. a. (2 = 2 %; Skalar oder
#'   Vektor gleicher Laenge), anteilig je Zeile aufgezinst. Standard
#'   \code{NULL} = keine.
#'   Seit 1.6.4 endlich, Laenge 1 oder wie price.
#' @param withholding Quellensteuer in Prozent (15 = 15 %), mindert
#'   \code{dividends} und \code{yield}. Standard 0.
#' @param dates Datumsvektor gleicher Laenge fuer \eqn{\Delta t},
#'   aufsteigend sortiert wie \code{price} (sonst Fehler); Standard
#'   \code{NULL} = seit 1.7.0 eine Zeile je Handelstag Montag bis Freitag,
#'   7/5 Kalendertage je Zeile, mit Hinweis (bis 1.6.6 1 Tag; nur fuer
#'   \code{yield} von Bedeutung).
#' @param start Startwert des Index (Standard \code{NULL} = erster Kurs).
#' @return Numerischer Indexvektor gleicher Laenge wie \code{price}.
#' @seealso [series_splice()], [series_convert_currency()], [series_align()]
#' @examples
#' p <- c(100, 101, 99, 100, 102, 103)
#' div <- c(0, 0, 0, 2, 0, 0)              # 2 je Anteil am Ex-Tag (Zeile 4)
#' index_total_return(p, dividends = div, withholding = 15)
#' # Laufende Dividendenrendite 2 % p. a. mit Kalenderdaten
#' dts <- seq.Date(as.Date("2024-01-01"), by = "day", length.out = 6)
#' index_total_return(p, yield = 2, dates = dts)
#' @export
index_total_return <- function(price, dividends = NULL, yield = NULL, withholding = 0, dates = NULL, start = NULL) {
  fn <- "index_total_return"
  # seit 1.6.4: Zahlenvektoren (kein Faktor), dividends gleich lang wie price, yield ein Wert
  # oder je Zeile und endlich, withholding 0 bis 100, start Zahl > 0
  chk_nofactor(price, fn, "price"); .e5_numvec(price, fn, "price")
  if (!is.null(dim(price))) chk_stop("zahlen", fn, "price")
  if (!is.null(dividends)) {
    chk_nofactor(dividends, fn, "dividends"); .e5_numvec(dividends, fn, "dividends")
    chk_len(dividends, length(price), fn, "dividends")
  }
  if (!is.null(yield)) {
    chk_nofactor(yield, fn, "yield"); .e5_numvec(yield, fn, "yield")
    if (!all(is.finite(yield))) chk_stop("e2.zahlen_endlich", fn, "yield")
    if (length(yield) != 1L) chk_len(yield, length(price), fn, "yield")
  }
  chk_num1(withholding, fn, "withholding", lo = 0, hi = 100)
  chk_num1(start, fn, "start", lo = 0, lo_open = TRUE, null_ok = TRUE)
  if (!is.null(dates)) chk_nofactor(dates, fn, "dates")
  p <- as.numeric(price); n <- length(p)
  if (anyNA(p)) p <- .fill_na(p, "locf")
  # seit 1.6.5: Kurse endlich und > 0 (bis 1.6.4 still NaN bzw. sinnlose Werte)
  bad <- which(!is.na(p) & (is.infinite(p) | p <= 0))
  if (length(bad)) chk_stop("a.werte_positiv", fn, "price", bad[1])
  if (!is.null(dates)) {
    dates <- .to_date(dates, "index_total_return: dates")
    if (length(dates) != n) stop(chk_msg("m.index_total_return", length(dates), n))   # Laengen, keine Eingabewerte
    if (anyNA(dates) || is.unsorted(dates)) stop(chk_msg("a.m_index_total_return"))
  }
  # seit 1.7.0 im Kern (sl_idx_total_return, core/slc_idx_idx.cpp): Dividenden ohne Angabe = 0, yield je Zeile, Quellensteuer,
  # Tagesabstand aus dates (sonst seit 1.7.0 eine Zeile = ein Handelstag Montag bis Freitag, 7/5 Tage, mit Hinweis; bis
  # 1.6.6 1 Tag); start NULL = erster Kurs
  if (!is.null(yield) && is.null(dates) && n > 1L) message(chk_msg("kal.itr_tage", fn))
  .Call(C_sl_idx_total_return, p, if (is.null(dividends)) NULL else as.numeric(dividends),
        if (is.null(yield)) NULL else as.numeric(yield), as.double(withholding),
        if (is.null(dates)) NULL else as.numeric(dates), if (is.null(start)) NULL else as.double(start))
}

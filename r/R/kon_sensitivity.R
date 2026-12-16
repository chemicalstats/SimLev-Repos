# =============================================================================
#  kon_sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#
# Diese Datei enthaelt:
#   .lev_check()
#   .lev_handel()
#   .lev_reihe()
# .Call-Huellen: src/b_kon.cpp (C_sl_idx_leverage), registriert in src/init.cpp; Rechnung in slc_kon_idx.cpp,
#   slc_kon_idx.h (Kopien von core/).
# =============================================================================


# Hebelreihe: data mit date und Indexspalte, Hebel, Zins, Kosten (series_leverage, sensitivity_leverage)
.lev_check <- function(fn, data, index, rate, expense, spread) {
  chk_df(data, fn, "data")
  chk_name1(index, fn, "index")
  chk_cols(data, c("date", index), fn)
  chk_col_nofactor(data, "date", fn)   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
  chk_col_nofactor(data, index, fn)
  chk_col_type(data, index, fn, "numerisch")
  if (is.numeric(rate) && length(rate) == 1L) chk_num1(rate, fn, "rate")
  else if (is.character(rate) && length(rate) == 1L && !is.na(rate) && rate %in% names(data)) {
    chk_col_nofactor(data, rate, fn); chk_col_type(data, rate, fn, "numerisch") }
  else chk_nofactor(rate, fn, "rate")
  chk_num1(expense, fn, "expense")
  chk_num1(spread, fn, "spread")
  # seit 1.6.5: Datum ohne NA und aufsteigend, Index nach dem Auffuellen endlich und > 0, Zinsreihe ohne
  # Luecke (bis 1.6.4 still NA, 0 bzw. negative Tagesabstaende; fuer Zinsreihen)
  if (nrow(data)) {
    dd <- .to_date(data$date, "data$date")
    if (anyNA(dd) || is.unsorted(dd)) chk_stop("e3.datum", fn)
    idx <- .fill_na(as.numeric(data[[index]]), "locf")
    bad <- which(!(is.finite(idx) & idx > 0))
    if (length(bad)) chk_stop("b2b.index_positiv", fn, index, bad[1])
    # seit 1.7.0 ohne Rueckwaertsfuellen: vor dem ersten Datum bzw. Wert des Zinses kein Wert (Reihe dort NA, Hinweis);
    # danach keine Luecke (bis 1.6.6 galt davor der erste Wert)
    rt <- .resolve_series(rate, data, "rate", vorher = FALSE)
    k0 <- which(!is.na(rt))[1L]
    if (is.na(k0)) chk_stop("a.mm_luecke", fn, "rate", format(dd[1L]))
    k <- which(is.na(rt) & seq_along(rt) > k0)
    if (length(k)) chk_stop("a.mm_luecke", fn, "rate", format(dd[k[1L]]))
    if (k0 > 1L) message(chk_msg("kal.stufe_vor", fn, "rate", format(dd[k0]), format(dd[1L])))
  }
  invisible(NULL)
}

#' Gehebelte Reihe aus einem Index erzeugen
#'
#' Bildet eine taeglich zurueckgesetzte Hebelreihe (Niveau) nach der
#' MSCI-Formel plus Fondskosten (wie die Ticker-Parameter L, E, SP und FR bei
#' testfol.io):
#' \deqn{r = L x + (1 - L) i T/360 - TER\cdot T/365 - s\cdot m(L) T/360}
#' mit Indexrendite \eqn{x}, Kalendertagen \eqn{T} seit der Vorzeile,
#' \eqn{m(L) = \max(L-1, 0) + \max(-L, 0)} und \eqn{i}, \eqn{TER}, \eqn{s}
#' als Anteil (Prozentangabe / 100); der Zins gilt fuer den Tag der Rendite.
#' Das Ergebnis kann als Kursspalte in [simulation()] dienen; fuer die
#' Anpassung an ein echtes Produkt siehe [backcast_fit()].
#'
#' @param data data.frame mit Spalte \code{date} und der Indexspalte.
#'   Seit 1.6.4 mindestens eine Datenzeile (vorher ergab R bei 0 Zeilen still 100).
#'   \code{date} ohne \code{NA}; seit 1.7.0 werden nicht aufsteigend sortierte Zeilen mit Hinweis sortiert (1.6.5 und
#'   1.6.6: Fehler).
#' @param index Spaltenname des Index (Niveau, nicht Rendite; Luecken werden
#'   mit dem letzten Wert gefuellt). Seit 1.7.0 rechnet die Reihe nur an den
#'   Handelstagen des Index (Attribut \code{filled} der Spalte bzw. Regel
#'   \code{auto} der Indikatoren): an Tagen ohne Handel steht der Vorwert,
#'   Zins und Kosten laufen ueber die Kalendertage seit dem letzten
#'   Handelstag. \code{\link[=sensitivity_leverage]{sensitivity_leverage()}} uebergibt diese Handelstage als
#'   \code{filled} an \code{\link[=simulation]{simulation()}}; ein Knock-out aendert den Kalender nicht.
#'   Seit 1.6.4 geprueft: Zahlenspalte in data (kein Faktor). Seit 1.6.5 nach dem Auffuellen endlich und > 0 (sonst Fehler mit Zeile).
#' @param leverage Hebel L als Zahl (Standard 2; negativ fuer Short).
#' @param rate Finanzierungszins in Prozent p. a. (Standard 0): Skalar,
#'   Spaltenname, Vektor der Laenge \code{nrow(data)},
#'   \code{data.frame(date, value)} oder benannter Vektor mit Datumsnamen.
#'   Seit 1.6.5 ohne fehlende Werte (Luecke ist ein Fehler).
#'   Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rueckwaertsfuellen, Hinweis): davor ist
#'   die Reihe NA, der Startwert steht in der ersten Zeile mit Zins; bis 1.6.6 galt davor der erste Wert.
#' @param expense TER in Prozent p. a. (Standard 0).
#' @param spread Spread auf den finanzierten bzw. leerverkauften Anteil
#'   \eqn{m(L)} in Prozent p. a. (Standard 0).
#' @param start Startwert der Reihe in der ersten Zeile (Standard 100).
#'   Seit 1.6.4 eine Zahl > 0.
#' @return Numerischer Vektor (Niveau, Laenge \code{nrow(data)}); faellt eine
#'   Tagesrendite auf -100 Prozent oder darunter, bleibt die Reihe ab dort bei 0.
#' @examples
#' set.seed(1)
#' x <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = 1500))
#' x$idx <- 100 * cumprod(1 + rnorm(1500, 3e-4, 0.01))
#' x$zins <- 2                                    # Prozent p. a.
#' x$l2 <- series_leverage(x, "idx", leverage = 2, rate = "zins", expense = 0.6, spread = 0.3)
#' x$short <- series_leverage(x, "idx", leverage = -1, rate = "zins", expense = 0.6)
#' tail(x, 2)
#' @seealso [sensitivity_leverage()], [backcast_fit()], [bootstrap_config()]
#' @export
series_leverage <- function(data, index, leverage = 2, rate = 0, expense = 0, spread = 0, start = 100) {
  fn <- "series_leverage"
  # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
  s <- .sl_sort_rows(data, fn)
  if (!is.null(s$o)) return(.sl_zurueck(series_leverage(s$data, index, leverage, rate, expense, spread, start), s$o))
  .lev_check("series_leverage", data, index, rate, expense, spread)   # seit 1.6.4
  if (!nrow(data)) chk_stop("zeilen_keine", "series_leverage", "data")   # seit 1.6.4 (bis 1.6.3 R 100)
  chk_num1(leverage, "series_leverage", "leverage")
  chk_num1(start, "series_leverage", "start", lo = 0, lo_open = TRUE)
  .lev_reihe(data, index, leverage, rate, expense, spread, start, .lev_handel("series_leverage", data, index))
}

# Handelstage des Index (seit 1.7.0): Attribut filled der Spalte bzw. Regel auto der Indikatoren (Hinweise wie dort)
.lev_handel <- function(fn, data, index)
  as.logical(.ind_spalte_maske(fn, index, as.numeric(data[[index]]), data, as.numeric(.to_date(data$date, "data$date")),
                               "auto")$mask)

# Hebelreihe im Kern (sl_idx_leverage, core/slc_kon_idx.cpp): Luecken des Index per LOCF, Tagesrendite, Knock-out; seit
# 1.7.0 nur an den Handelstagen hd des Index (dazwischen der Vorwert, Kosten ueber die Kalendertage seit dem letzten)
.lev_reihe <- function(data, index, leverage, rate, expense, spread, start, hd) {
  d <- as.numeric(.to_date(data$date, "data$date"))
  # seit 1.7.0 ohne Rueckwaertsfuellen: Reihe erst ab der ersten Zeile mit Zins (davor NA, Startwert dort)
  rt <- .resolve_series(rate, data, "rate", vorher = FALSE)
  x <- as.numeric(data[[index]])
  .idx_ab(length(rt), which(!is.na(rt))[1L], function(z)
    .Call(C_sl_idx_leverage, x[z], d[z], as.double(rt[z]), hd[z], as.double(leverage), as.double(expense),
          as.double(spread), as.double(start)))
}

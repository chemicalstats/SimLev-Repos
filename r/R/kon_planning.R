# =============================================================================
#  kon_planning.R  —  Renditeannahmen, Laender-Bootstrap und Zielplanung
# -----------------------------------------------------------------------------
#  series_shift_return()  verschiebt historische Renditen auf eine eigene
#                         Renditeannahme (Streuung, Abhaengigkeiten und
#                         Verlaufsmuster bleiben erhalten); vor bootstrap()
#
# .Call-Huellen: src/b_gka.cpp (C_sl_kal_ppy); src/b_gre.cpp (C_sl_ret_shift); src/b_kon.cpp (C_kon_order_stable),
#   registriert in src/init.cpp; Rechnung in slc_gka_kal.cpp, slc_gre_ret.cpp, slc_gre_ret.h, slk_kon_research.h (Kopien
#   von core/).
# =============================================================================

#' Historische Renditen auf eine Renditeannahme verschieben
#'
#' Historische Mittelwerte sind fuer die Zukunft oft zu optimistisch (z. B.
#' US-Aktien des 20. Jahrhunderts). Diese Funktion verschiebt die
#' logarithmierten Renditen jeder Spalte um eine Konstante, so dass die
#' geometrische Rendite der Historie der Annahme entspricht. Streuung der
#' Log-Renditen, Schiefe, Abhaengigkeiten und zeitliche Muster bleiben
#' unveraendert; ein anschliessender [bootstrap()] zieht dann Pfade, deren
#' geometrische Rendite im Mittel der Annahme entspricht (die arithmetische
#' Rendite liegt um einen von der Streuung abhaengigen Betrag hoeher). Eingabe ist ein data.frame mit
#' Brutto-Renditen je Zeile oder mit Kursniveaus; zurueck kommt derselbe
#' data.frame mit verschobenen Spalten.
#'
#' @param data data.frame mit den Spalten aus \code{columns}; die Spalte
#'   \code{date} (Klasse Date oder in Date umwandelbar) wird fuer den
#'   Standardwert von \code{ppy} und bei \code{type = "prices"} fuer die
#'   zeitliche Reihenfolge gebraucht (Zeilen muessen nicht sortiert sein, die
#'   Zeilenreihenfolge des Ergebnisses bleibt erhalten; ohne \code{date} gilt
#'   die Zeilenreihenfolge als Zeitfolge). Eine Matrix ist nicht zulaessig.
#' @param columns Zeichenvektor mit den Namen der zu verschiebenden Spalten.
#' @param target Geometrische Zielrendite in Prozent p. a. (4 = 4 % p. a.):
#'   Skalar (gilt fuer alle \code{columns}) oder benannter Vektor mit einem
#'   Eintrag je Spalte aus \code{columns} (z. B. \code{c(us = 5, eu = 5)});
#'   fehlt eine Spalte, bricht die Funktion ab.
#'   Werte endlich und > -100.
#' @param type Art der Spalten: \code{"returns"} (Standard; Brutto-Renditen je
#'   Zeile, z. B. 1.001 fuer +0,1 %, wie fuer [bootstrap()]) oder
#'   \code{"prices"} (Kursniveaus; die Verschiebung wird dann als
#'   Trend ueber die Zeilen aufmultipliziert).
#' @param ppy Renditen (Zeilen) je Jahr. \code{NULL} (Standard): bei einem
#'   data.frame mit \code{date} Anzahl der Zeilen minus 1 geteilt durch die
#'   Spanne von \code{date} in Jahren (Tage / 365.25; Zeilen mit fehlenden
#'   Werten zaehlen mit), sonst 252.
#'   Angegeben eine Zahl > 0.
#' @return \code{data} mit angepassten Spalten. Attribut \code{shift}:
#'   benannter Vektor der angewendeten Verschiebung je Spalte in Prozent p. a.
#'   (geometrisch; negativ = Rendite abgesenkt). Fehlende Werte werden bei der
#'   Mittelwertbildung ignoriert.
#' @seealso [bootstrap()], [bootstrap_pooled()] (Argument \code{target})
#' @examples
#' set.seed(1)
#' d <- data.frame(date = seq.Date(as.Date("2000-01-01"), by = "day", length.out = 3650))
#' d$us <- exp(rnorm(3650, 3e-4, 0.01))
#' d2 <- series_shift_return(d, "us", 4)
#' prod(d2$us)^(365.25 / 3650) - 1      # etwa 0.04 = 4 % p. a.
#' attr(d2, "shift")
#' @export
series_shift_return <- function(data, columns, target, type = c("returns", "prices"), ppy = NULL) {
  fn <- "series_shift_return"
  .e3_choice(type, c("returns", "prices"), fn, "type")   # Pruefung (Meldung auswahl)
  type <- match.arg(type)
  # Eingaben vor der Rechnung pruefen (seit 1.6.4): Tabelle, Spaltennamen, Zahlenspalten, target endlich > -100,
  # ppy > 0
  chk_df(data, fn, "data")
  .e3_names(columns, fn, "columns")
  miss <- setdiff(columns, names(data))
  if (length(miss)) chk_stop("spalten", fn, paste0("'", miss, "'", collapse = ", "))
  for (k in columns) .e3_numcol(data, k, fn)
  if ("date" %in% names(data)) .e3_datecol(data, fn)
  if (!is.numeric(target) || anyNA(target)) chk_stop("ut2.target_zahlen", fn)
  if (any(!is.finite(target) | target <= -100)) chk_stop("e3.werte_bereich", fn, "target", chk_range_text(lo = -100, lo_open = TRUE))
  chk_num1(ppy, fn, "ppy", lo = 0, lo_open = TRUE, null_ok = TRUE)
  if (length(target) == 1 && is.null(names(target))) target <- stats::setNames(rep(target, length(columns)), columns)
  else if (is.null(names(target)) || length(setdiff(columns, names(target))))
    chk_stop("rs.target_spalten", fn, paste(if (is.null(names(target))) columns else setdiff(columns, names(target)), collapse = ", "))
  n <- nrow(data)
  # Reihenfolge der Zeilen: bei Kursniveaus zaehlt die zeitliche Abfolge (nach date, falls vorhanden)
  dd <- if ("date" %in% names(data)) .to_date(data$date, "series_shift_return: data$date") else NULL
  o <- if (!is.null(dd)) .Call(C_kon_order_stable, as.double(dd), n) else seq_len(n)   # seit 1.7.0 order() im Kern (kon_order_stable)
  if (type == "prices" && !is.null(dd) && anyDuplicated(dd))
    chk_stop("rs.preise_doppelt", fn)
  # seit 1.6.5: Werte > 0 (Brutto-Renditen bzw. Kurse), bei Renditen Median >= 0.5, mindestens 2 Zeilen
  # bzw. eine Datumsspanne > 0 (bis 1.6.4 Unsinn bzw. Inf/NaN ohne klare Meldung)
  for (k in columns) {
    v <- as.numeric(data[[k]]); v <- v[!is.na(v)]
    if (any(v <= 0)) chk_stop("b1.ssr_werte", fn, k, chk_msg(if (type == "returns") "b1.ssr_brutto" else "b1.ssr_kurse"))
    if (type == "returns" && length(v) && stats::median(v) < 0.5) chk_stop("b1.ssr_median", fn, k, chk_msg("b1.ssr_brutto"))
    if (type == "prices" && length(v) < 2L) chk_stop("b1.ssr_kurz", fn)
  }
  span <- if (!is.null(dd)) as.numeric(max(dd, na.rm = TRUE) - min(dd, na.rm = TRUE)) else NA
  if (is.null(ppy) && !is.null(dd) && !(span > 0)) chk_stop("b1.ssr_kurz", fn)
  # seit 1.6.5: n - 1 Abstaende auch bei Renditen (bis 1.6.4 n Renditen auf n - 1
  # Abstaende: Zielrendite bei Jahresdaten 3.59 statt 4 %)
  # seit 1.7.0: ppy im Kern (sl_kal_ppy, (n - 1) / Spanne der vorhandenen Daten in Jahren)
  if (is.null(ppy)) ppy <- if (!is.null(dd)) .Call(C_sl_kal_ppy, as.double(dd), NULL, 3L) else 252
  ucol <- unique(columns)   # doppelt genannte Spalte nur einmal verschieben
  shift <- stats::setNames(numeric(length(ucol)), ucol)
  for (k in ucol) {
    # seit 1.7.0 im Kern (core/slc_gre_ret.cpp, sl_ret_shift): mittlere Log-Rendite (Renditen: Mittel der Logarithmen;
    # Kurse seit 1.6.5 aus erstem und letztem vorhandenen Kurs in Zeitfolge ueber ihren Abstand), Verschiebung je
    # Zeile bzw. als Trend nach Zeitfolge, shift = 100 expm1(delta ppy)
    r <- .Call(C_sl_ret_shift, as.numeric(data[[k]]), if (type == "returns") 0L else 1L,
               if (type == "prices") as.integer(o), as.double(target[[k]]), as.double(ppy))
    data[[k]] <- r$out
    shift[k] <- r$shift
  }
  attr(data, "shift") <- shift
  data
}

# =============================================================================
#  ind_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .e5_numcols()
#   .e5_data_dates()
#   .e5_lookbacks()
#   .sl_rolle()  Rolle einer Spalte: "kurs", "stufe", "ereignis" oder NA (keine Angabe)
# =============================================================================


# Zahlenspalten (kein Faktor, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte
.e5_numcols <- function(data, cols, fn) {
  for (k in cols) {
    v <- data[[k]]
    if (is.factor(v)) chk_stop("spalte_faktor", fn, k)
    if (!(is.numeric(v) || (is.logical(v) && all(is.na(v))))) chk_stop("spalte_typ", fn, k, chk_msg("typ.numerisch"))
  }
  invisible(data)
}

# Tabelle mit Datumsspalte: data.frame, Spalte date vorhanden und kein Faktor, mindestens eine Zeile, Datum ohne NA
# und aufsteigend; Ergebnis: das Datum (Date). what: Bezeichnung fuer .to_date (bisherige Meldungen)
.e5_data_dates <- function(data, fn, what) {
  chk_df(data, fn, "data")
  chk_cols(data, "date", fn)
  chk_col_nofactor(data, "date", fn)
  if (nrow(data) < 1L) chk_stop("zeilen_keine", fn, "data")
  d <- .to_date(data$date, what)
  if (anyNA(d) || is.unsorted(d)) chk_stop("e3.datum", fn)
  d
}

# Rueckblicke in Monaten: ganze Zahlen >= 1 (kein Vorausblick), hoechstens
# 1200 Monate (100 Jahre)
.e5_lookbacks <- function(lookbacks, fn) {
  chk_nofactor(lookbacks, fn, "lookbacks")
  chk_intvec(lookbacks, fn, "lookbacks", lo = 1)
  chk_max(lookbacks, 1200, fn, "lookbacks")
  invisible(lookbacks)
}
# Rolle einer Spalte: "kurs", "stufe", "ereignis" oder NA (keine Angabe)
.sl_rolle <- function(data, col) {
  r <- .sl_rollen(data)
  if (col %in% names(r)) r[[col]] else NA_character_
}

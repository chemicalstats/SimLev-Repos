# =============================================================================
#  kon_withdrawal.R  —  Entnahme-Simulationen (Ruhestand / Decumulation)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .e3_datecol()  Datumsspalte kein Faktor (bisher still in Text umgewandelt)
#   .e3_numcol()
#   .e3_names()  Vektor nicht leerer Namen (Spalten), mindestens einer
# =============================================================================


# Datumsspalte kein Faktor (bisher still in Text umgewandelt)
.e3_datecol <- function(data, fn) {
  if (is.factor(data[["date"]])) chk_stop("spalte_faktor", fn, "date")
  invisible(data)
}

# Zahlenspalte (kein Faktor, kein Text, kein Datum); eine Spalte nur aus NA gilt als Zahlenspalte
.e3_numcol <- function(data, col, fn) {
  v <- data[[col]]
  if (is.factor(v)) chk_stop("spalte_faktor", fn, col)
  if (!((is.numeric(v) && !is.factor(v)) || all(is.na(v)))) chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
  invisible(data)
}

# Vektor nicht leerer Namen (Spalten), mindestens einer
.e3_names <- function(x, fn, arg) {
  chk_nofactor(x, fn, arg)
  if (!(is.character(x) && length(x) >= 1L && !anyNA(x) && all(nzchar(x)))) chk_stop("e3.namen", fn, arg)
  invisible(x)
}

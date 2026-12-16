# =============================================================================
#  kon_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .e4_numcol()
# =============================================================================


# Zahlenspalte (kein Faktor, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als Zahlenspalte
.e4_numcol <- function(data, col, fn) {
  chk_col_nofactor(data, col, fn)
  v <- data[[col]]
  # seit 1.6.5 wie Python/Julia: Spalte nur aus NA gleich welchen Typs (kein Faktor) erlaubt
  if (!(is.numeric(v) || all(is.na(v)))) chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
  invisible(data)
}

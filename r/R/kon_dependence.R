# =============================================================================
#  kon_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .e4_numcol()
#   .dep_rv()
#   .e4_count()
# =============================================================================


# Zahlenspalte (kein Faktor, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als Zahlenspalte
.e4_numcol <- function(data, col, fn) {
  chk_col_nofactor(data, col, fn)
  v <- data[[col]]
  # seit 1.6.5 wie Python/Julia: Spalte nur aus NA gleich welchen Typs (kein Faktor) erlaubt
  if (!(is.numeric(v) || all(is.na(v)))) chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
  invisible(data)
}

# Anzahl: ganze Zahl >= lo, hoechstens hi (Anzahlen <= 10^8)
.e4_count <- function(x, fn, arg, lo = 1, hi = SL_MAX_N, null_ok = FALSE) {
  if (is.null(x) && null_ok) return(invisible(x))
  chk_int1(x, fn, arg, lo = lo)
  chk_max(x, hi, fn, arg)
  invisible(x)
}

# Rechnungen von dependence, regimes und vine im Kern (seit 1.7.0; research_vec op 58, Arten in
# core/slk_iba_verteiler.h)
.dep_rv <- function(art, x, par, nout) .research_vec(58L, as.double(x), c(art, par), nout)

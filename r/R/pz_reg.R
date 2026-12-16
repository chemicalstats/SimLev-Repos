# Prüfzugang REG: interne Funktionen, die nur die Tests rufen.

#' Viterbi-Pfad aus Log-Emissionen (Perioden x Zustand), Log-Uebergangsmatrix und
#' Log-Startverteilung; je Schritt erstes Maximum je Spalte wie which.max
#' (max.col mit ties.method = "first" vergleicht exakt); NA/NaN: Meldung rs.viterbi_na
#' @keywords internal
#' @noRd
.hmm_viterbi <- function(lB, lA, lp0) {
  # seit 1.6.5 ueber den Kern (sl_hmm_viterbi, erstes Maximum wie max.col "first" und which.max); seit 1.7.0 mit
  # NA/NaN in allen Sprachen die Meldung rs.viterbi_na (bis 1.6.6 je Sprache ein anderer Weg)
  if (anyNA(lB) || anyNA(lA) || anyNA(lp0)) stop(chk_msg("rs.viterbi_na", "regime_hmm"))
  .sl_hmm_viterbi(lB, lA, lp0)
}

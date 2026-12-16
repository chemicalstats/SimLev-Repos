# =============================================================================
#  ueb_sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .sens_best_line()
# .Call-Huellen: src/b_ueb.cpp (C_sl_bst_richtung), registriert in src/init.cpp; Rechnung in slc_ueb_ana.cpp,
#   slc_ueb_ana.h, slc_ueb_bst.cpp (Kopien von core/).
# =============================================================================


# Linie beim besten Wert (seit 1.7.0): Richtung der Kennzahl aus dem Kern (Regel 1); c(Zeile, 0 Maximum / 1 Minimum),
# Zeile 0 ohne Linie (Kennzahl ohne Richtung oder ohne Wert)
.sens_best_line <- function(v, metric) {
  r <- .Call(C_sl_bst_richtung, metric, 1L)
  i <- .research_vec(55L, as.double(v), c(14, length(v), r), 1L)   # im Kern (op 55 Art 14)
  c(as.integer(i), if (i == 0) 0L else as.integer(r))
}

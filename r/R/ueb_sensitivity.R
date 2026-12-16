# =============================================================================
#  ueb_sensitivity.R  —  Parameterstudien um simulation()
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .sens_best_line()
# .Call-Huellen: src/b_ueb.cpp (C_sl_bst_richtung); src/b_ueb_research.cpp (C_ueb_best_line), registriert in
#   src/init.cpp; Rechnung in slc_ueb_ana.cpp,
#   slc_ueb_ana.h, slc_ueb_bst.cpp (Kopien von core/).
# =============================================================================


# Linie beim besten Wert (seit 1.7.0): Richtung der Kennzahl aus dem Kern (Regel 1); c(Zeile, 0 Maximum / 1 Minimum),
# Zeile 0 ohne Linie (Kennzahl ohne Richtung oder ohne Wert)
.sens_best_line <- function(v, metric) {
  r <- .Call(C_sl_bst_richtung, metric, 1L)
  i <- .Call(C_ueb_best_line, as.double(v), length(v), r, 1L)   # im Kern (ueb_best_line)
  c(as.integer(i), if (i == 0) 0L else as.integer(r))
}

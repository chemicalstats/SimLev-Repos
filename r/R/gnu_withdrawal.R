# =============================================================================
#  gnu_withdrawal.R  —  Entnahme-Simulationen (Ruhestand / Decumulation)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .e3_dates_sorted()
# =============================================================================


# Spalte date: aufsteigend, ohne NA (Perioden ueber Kalendergrenzen setzen sortierte Daten voraus)
.e3_dates_sorted <- function(d, fn, land = NULL) {
  if (anyNA(d) || is.unsorted(d)) {
    if (is.null(land)) chk_stop("e3.datum", fn) else chk_stop("e3.datum_land", fn, land)
  }
  invisible(d)
}

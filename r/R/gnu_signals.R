# =============================================================================
#  gnu_signals.R  —  Parametrisierbare Signal-Bausteine (Teil)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .tsp_rv()
# =============================================================================

# Uebrige Rechnungen von signals, tactical, planning und tax_tariff im Kern (seit 1.7.0, research_vec op 62; Arten in
# core/slk_iba_verteiler.h)
.tsp_rv <- function(art, x, par, nout) .research_vec(62L, as.double(x), c(art, par), nout)

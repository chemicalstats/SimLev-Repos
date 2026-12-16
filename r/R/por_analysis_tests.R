# =============================================================================
#  por_analysis_tests.R  —  Signal-Analyse, statistische Tests, Heatmaps
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .oa_rv()
# =============================================================================


# uebrige Rechnungen von analysis_tests und optimize im Kern (seit 1.7.0, research_vec op 60; Arten in
# core/slk_por_research.h)
.oa_rv <- function(art, x, par, nout) .research_vec(60L, as.double(x), c(art, par), nout)

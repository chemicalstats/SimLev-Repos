# =============================================================================
#  reg_indicators.R  --  Indikatorbibliothek (Teil)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .svx_rv()
# Ohne eigene Bindung (kein .Call, keine Funktion aus simlev._ext).
# =============================================================================

# Kernrechnungen von indicators, svg und regime_hmm (seit 1.7.0, research_vec op 65; Arten in
# core/slk_por_research.h bei research_vec)
.svx_rv <- function(art, x, par, nout) .research_vec(65L, as.double(x), c(art, par), nout)

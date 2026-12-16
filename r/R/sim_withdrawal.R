# =============================================================================
#  sim_withdrawal.R  —  Entnahme-Simulationen (Ruhestand / Decumulation)
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .wd_tariff_par()
#   .wd_rv()
# =============================================================================


#' Tarifparameter fuer den Kern (core/slk_sim_tariff.h)
#'
#' Eingabe: tt (Objekt aus tax_tariff()), church_k (church_tax / 100), use_gp (Guenstigerpruefung).
#' Ausgabe: Zahlenvektor use_gp, church_k, KapESt-Satz 0.25 / (1 + 0.25 k) (wie simulation()), Soli-Freigrenze,
#' -Satz, -Milderung, Zahl der Zonen, dann je Zone ab, bezug, teiler, a, b, c; seit 1.6.6 bei Tarifwaehrung bzw.
#' Tabellenstufen vier Werte mehr (.tariff_par_ext in sim_tax_tariff.R).
#' @keywords internal
#' @noRd
.wd_tariff_par <- function(tt, church_k, use_gp) {
  z <- tt$zones; s <- tt$soli
  c(as.numeric(isTRUE(use_gp)), church_k, .wd_rv(13, numeric(0), church_k, 1L), s$freigrenze, s$satz, s$milderung,
    nrow(z), z$ab, z$bezug, z$teiler, z$a, z$b, z$c, .tariff_par_ext(tt))
}

# Rechnungen der Entnahme im Kern (seit 1.7.0; research_vec op 57, Arten in core/slk_iba_verteiler.h)
.wd_rv <- function(art, x, par, nout) .research_vec(57L, as.double(x), c(art, par), nout)

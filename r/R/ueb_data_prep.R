# =============================================================================
#  ueb_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .e5_choice()
# =============================================================================


# --- Eingabepruefung Forschung, Taktik, Datenaufbereitung, Dashboard (seit 1.6.4; Hilfen in ipr_pruefen.R) ---
# Auswahl wie match.arg (Standardvektor oder NULL = erste Wahl, eindeutige Praefixe werden ergaenzt); alles andere
# (NA, Zahl, Vektor, Faktor, unbekannter Text) mit der Meldung auswahl (gleiche Regel wie .e3_choice in ent_withdrawal.R)
.e5_choice <- function(x, choices, fn, arg) {
  if (is.null(x) || identical(x, choices)) return(choices[1L])
  chk_nofactor(x, fn, arg)
  if (is.character(x) && length(x) == 1L && !is.na(x)) {
    i <- pmatch(x, choices, nomatch = 0L, duplicates.ok = TRUE)
    if (i > 0L) return(choices[i])
  }
  chk_stop("auswahl", fn, arg, paste0("\"", choices, "\"", collapse = ", "))
}

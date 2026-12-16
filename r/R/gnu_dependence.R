# =============================================================================
#  gnu_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .dep_check_prices()
#   .cop_crit_text()
#   .sl_abschnitt()
#   .sl_grenze()
# =============================================================================


#' Kursspalte pruefen: vorhandene Werte muessen positiv und endlich sein
#' @keywords internal
#' @noRd
.dep_check_prices <- function(v, a, d) {
  bad <- which(!is.na(v) & (!is.finite(v) | v <= 0))
  # seit 1.6.4 ohne den Wert, mit dem Datum als Ort in data
  if (length(bad)) stop(chk_msg("c.m_dep_check_prices", a, format(d[bad[1]]), if (length(bad) > 1) sprintf(" und %d weitere Werte", length(bad) - 1) else ""))
  v
}
.cop_crit_text <- function(crit) if (crit == "bic_aic") "AIC, Unabh\u00e4ngigkeit nach BIC" else toupper(crit)

# Episode je Zeile aus dem Attribut episodes von regime_subset() (seit 1.7.0; Funktionen mit Kurs-Eingabe lassen
# Renditen ueber die Nahtstellen weg): Nummer der Episode je Zeile, wenn das Attribut zur Tabelle passt (mindestens zwei
# Episoden, Laengen ganze Zahlen >= 1 mit Summe nrow(data)), sonst NULL
.sl_abschnitt <- function(data) {
  ep <- attr(data, "episodes")
  if (!is.data.frame(ep) || !"length" %in% names(ep) || nrow(ep) < 2L) return(NULL)
  l <- ep$length
  if (!is.numeric(l) || anyNA(l) || any(l < 1) || any(l != trunc(l)) || sum(l) != NROW(data)) return(NULL)
  rep.int(seq_along(l), l)
}
# Nahtstellen der Episoden (TRUE: hier beginnt eine andere Episode als in der Vorzeile) mit Hinweis; NULL ohne Episoden
.sl_grenze <- function(ab) {
  if (is.null(ab) || length(ab) < 2L) return(NULL)
  g <- c(FALSE, ab[-1L] != ab[-length(ab)])
  message(chk_msg("kal.episoden", length(unique(ab)), sum(g)))
  g
}

# =============================================================================
#  sze_dependence.R  —  Abhaengigkeiten, Tail-Risiko und Drittvariablen
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .dep_sort_dates()
# =============================================================================


# ─────────────────────────────────────────────────────────────────────────────
# Renditen und Pseudo-Beobachtungen
# ─────────────────────────────────────────────────────────────────────────────

#' Zeilen nach Datum ordnen: fehlende oder doppelte Daten sind ein Fehler,
#' unsortierte Zeilen werden mit Hinweis aufsteigend sortiert; 'date' wird per
#' .to_date() in Date gewandelt (POSIXct mit dem Kalendertag der eigenen Zeitzone)
#' @keywords internal
#' @noRd
.dep_sort_dates <- function(data, what = "data") {
  d <- data$date <- .to_date(data$date, sprintf("%s: Spalte 'date'", what))
  if (anyNA(d)) stop(chk_msg("c.m_dep_sort_dates", what, paste(utils::head(which(is.na(d)), 5), collapse = ", ")))
  if (anyDuplicated(d)) {
    dup <- unique(d[duplicated(d)])
    stop(chk_msg("c.m_dep_sort_dates_2", what, paste(format(utils::head(dup, 5)), collapse = ", "), if (length(dup) > 5) sprintf(" und %d weitere", length(dup) - 5) else ""))
  }
  if (is.unsorted(d)) {
    message(chk_msg("bs.sortiert", what))
    # seit 1.6.6 mit dem Attribut filled in derselben Ordnung (bis dahin blieb es in R in der alten Zeilenordnung
    # stehen und wurde falsch gelesen; Python und Julia liessen es weg)
    o <- order(d); f <- attr(data, "filled")
    data <- data[o, , drop = FALSE]
    if (is.matrix(f) && nrow(f) == length(o)) attr(data, "filled") <- f[o, , drop = FALSE]
  }
  data
}

# Huellen der C-Bibliothek slc (SimLev core) fuer lineare Algebra und Glaettung (Teil).
#
# Diese Datei enthaelt:
#   .sl_bw_silverman()  Bandbreite nach Silvermans Faustregel (wie bw.nrd0)
#   .sl_kde()  density(x): Gauss-Kern, n Gitterpunkte von min(x) - cut bw bis max(x) + cut bw
# .Call-Huellen: src/b_gmo.cpp (C_sl_kde, C_sl_kde_bw), registriert in src/init.cpp; Rechnung in slc_gla_linalg.h,
#   slc_gmo_kde.cpp (Kopien von core/).


# ── Kerndichte ───────────────────────────────────────────────────────────────

# Bandbreite nach Silvermans Faustregel (wie bw.nrd0)
.sl_bw_silverman <- function(x) .Call(C_sl_kde_bw, .sl_dvec(x))

# density(x): Gauss-Kern, n Gitterpunkte von min(x) - cut bw bis max(x) + cut bw
.sl_kde <- function(x, bw = NULL, n = 512L, from = NULL, to = NULL, cut = 3, weights = NULL) {
  x <- .sl_dvec(x)
  if (is.null(bw)) bw <- .sl_bw_silverman(x)
  # Bereich min(x) - cut bw bis max(x) + cut bw, ohne Werte oder mit nicht endlichem Wert 0 bis 1 (dann meldet der
  # Kern den Fehler); seit 1.7.0 im Kern (research_vec op 63 Art 13)
  if (is.null(from) || is.null(to)) ft <- .bcs_rv(13, x, c(cut, bw), 2L)
  if (is.null(from)) from <- ft[1L]
  if (is.null(to)) to <- ft[2L]
  if (!is.null(weights)) {
    weights <- .sl_dvec(weights)
    # seit 1.6.4 eine Meldung fuer alle drei Sprachen (bis dahin "density: x und weights ungleich lang" aus C)
    if (length(weights) != length(x)) chk_stop("ut4.kde_weights", "density")
  }
  res <- .Call(C_sl_kde, x, weights, as.double(bw), as.double(n), as.double(from), as.double(to))
  res$bw <- bw
  res$n <- length(x)
  res
}

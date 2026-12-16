# =============================================================================
#  tak_data_prep.R  —  Daten- und Portfolio-Aufbereitung
# -----------------------------------------------------------------------------
# Diese Datei enthaelt:
#   .sl_sort_date()
#   .e5_weights()
# =============================================================================

.sl_sort_date <- function(data, fn) .sl_sort_rows(data, fn)$data

# Gewichte: benannter numerischer Vektor (Namen nicht leer, nicht doppelt), Werte endlich >= 0
.e5_weights <- function(w, fn, arg) {
  chk_nofactor(w, fn, arg)
  nm <- names(w)
  if (!(is.numeric(w) && length(w) >= 1L && !is.null(nm) && !anyNA(nm) && all(nzchar(nm)) && all(is.finite(w)) &&
        all(w >= 0))) chk_stop("e5.gewichte", fn, arg)
  if (anyDuplicated(nm)) chk_stop("e2.doppelt", fn, arg)
  invisible(w)
}

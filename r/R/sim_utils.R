# sim_utils.R  —  interne Hilfen (Operator %||% fuer NULL-Ersatzwerte)

# Einbindungen des Pakets fuer NAMESPACE (roxygen)
#' @import stats graphics grDevices
#' @importFrom utils head modifyList tail
#' @useDynLib SimLev, .registration = TRUE, .fixes = "C_"
NULL

#' Operator fuer NULL-Ersatzwerte
#'
#' Gibt \code{a} zurueck, ausser es ist \code{NULL}; dann wird \code{b} zurueckgegeben.
#' Bereitgestellt fuer die Kompatibilitaet mit R < 4.4 (dort ist \code{%||%}
#' nicht in base).
#' @param a,b Werte; \code{a} wird zurueckgegeben, sofern es nicht \code{NULL} ist.
#' @return \code{a}, wenn nicht \code{NULL}, sonst \code{b}.
#' @keywords internal
#' @noRd
`%||%` <- function(a, b) if (is.null(a)) b else a

#' Jahr und Monat ganzzahlig aus der Tageszahl (seit 1.5.1; seit 1.7.0 im Kern sl_kal_ym, core/slc_gka_kal.cpp)
#'
#' Statt \code{format(x, "%Y")}
#' bzw. \code{"%Y-%m"}
#' je Tag (as.POSIXlt): Kalender aus der abgerundeten Tageszahl
#' wie as.POSIXlt.Date (H. Hinnant, civil_from_days). Gleiche Jahre und Monate wie format(); Jahr ganzzahlig, solange
#' alle Tage unter 2 Mrd. liegen, sonst double. \code{NULL} bei nicht endlichen Tagen (NA, NaN, Inf) und ohne Klasse
#' Date, dann bleibt der Aufrufer bei format().
#' @keywords internal
#' @noRd
.date_ym <- function(x) {
  if (!inherits(x, "Date") || !is.numeric(unclass(x))) return(NULL)
  z <- as.vector(as.double(unclass(x)))
  if (!all(is.finite(z))) return(NULL)
  .Call(C_sl_kal_ym, z)
}

#' match() fuer zwei Date-Vektoren ueber die abgerundete Tageszahl (seit 1.5.1; seit 1.7.0 im Kern sl_kal_match)
#'
#' match() auf Date vergleicht ueber mtfrm() die Texte as.character(as.POSIXlt()) je Tag; gleich ist der Vergleich
#' der abgerundeten Tageszahlen (wie bis 1.3.0 .sim_date_match). Sonst (nicht beide Date, nicht endliche Tage)
#' unveraendert match().
#' @keywords internal
#' @noRd
.date_match <- function(x, table) {
  if (inherits(x, "Date") && inherits(table, "Date") && is.numeric(unclass(x)) && is.numeric(unclass(table))) {
    zx <- floor(unclass(x)); zt <- floor(unclass(table))
    if (all(is.finite(zx)) && all(is.finite(zt))) return(.Call(C_sl_kal_match, as.vector(as.double(zx)), as.vector(as.double(zt))))
  }
  match(x, table)
}

.num_n <- function(a, b) if (length(a) && length(b)) max(length(a), length(b)) else 0L

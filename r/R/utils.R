# utils.R  —  interne Hilfen (Operator %||% fuer NULL-Ersatzwerte)

#' Operator fuer NULL-Ersatzwerte
#'
#' Gibt \code{a} zurueck, ausser es ist \code{NULL}; dann wird \code{b} zurueckgegeben.
#' Bereitgestellt fuer die Kompatibilitaet mit R < 4.4 (dort ist \code{%||%} nicht in base).
#' @param a,b Werte; \code{a} wird zurueckgegeben, sofern es nicht \code{NULL} ist.
#' @return \code{a}, wenn nicht \code{NULL}, sonst \code{b}.
#' @keywords internal
#' @noRd
`%||%` <- function(a, b) if (is.null(a)) b else a

# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck in Python _util und Julia util.jl, im Kern evaluate_core_impl.h
# und slc_tcop.cpp). Ausserhalb der Bereiche, in denen die genaue Fassung dasselbe bedeutet, die bisherige Formel.
#   .cagr_q(q, yrs)   q^(1/yrs) - 1 als expm1(log(q) / yrs) (q >= 0, yrs endlich und != 0)        (P3)
#   .pow1m(x, e)      (1 + x)^e - 1 als expm1(log1p(x) * e) (x >= -1, e endlich und != 0)         (P3)
#   .geo_ret(x)       prod(1 + x) - 1 als expm1(sum(log1p(x))) (kein NA, alle x >= -1)            (P2)
#   .geo_ann(x, yrs)  prod(1 + x)^(1/yrs) - 1 als expm1(sum(log1p(x)) / yrs) (wie beide oben)     (P3)
#   .log1mr2(r)       log(1 - r^2): log1p(-r^2) fuer r^2 < 1/2, sonst log((1 - r)(1 + r)); Fehler <= 1,4 ulp (P4)
# Seit 1.6.7 rechnet der Kern (core/slc_num.h, research_vec op 39) alle, auch fuer die Kerne selbst (die geometrische
# TER der Rueckrechnung elementweise in sl_backcast_prep);
# bei Laenge ungleich 1 wie bisher die alte Formel. Die Huelle uebernimmt die Attribute des ersten Arguments.
.num_kern <- function(w, a, b = numeric(0), extra = 0, nout) {
  o <- .research_vec(39L, c(a, b), c(w, length(a), length(b), extra), nout)
  if (w <= 3 && length(a) == nout && !is.null(at <- attributes(a))) attributes(o) <- at
  o
}
.num_n <- function(a, b) if (length(a) && length(b)) max(length(a), length(b)) else 0L
# Einzelwerte ohne Attribute direkt (dieselbe Rechnung, weniger Aufwand je Aufruf)
.NUM_P1 <- c(1, 1, 1, 0); .NUM_P2 <- c(2, 1, 1, 0)
#' @keywords internal
#' @noRd
.cagr_q <- function(q, yrs) {
  if (length(q) == 1L && length(yrs) == 1L && is.null(attributes(q))) .Call(C_research_vec, 39L, as.double(c(q, yrs)), .NUM_P2, 1)
  else .num_kern(2, q, yrs, nout = .num_n(q, yrs))
}
#' @keywords internal
#' @noRd
.pow1m <- function(x, e) {
  if (length(x) == 1L && length(e) == 1L && is.null(attributes(x))) .Call(C_research_vec, 39L, as.double(c(x, e)), .NUM_P1, 1)
  else .num_kern(1, x, e, nout = .num_n(x, e))
}
#' @keywords internal
#' @noRd
.geo_ret <- function(x) .num_kern(4, x, nout = 1L)
#' @keywords internal
#' @noRd
.geo_ann <- function(x, yrs) .num_kern(5, x, extra = yrs, nout = 1L)
#' @keywords internal
#' @noRd
.log1mr2 <- function(r) {
  n <- length(r); o <- .num_kern(3, r, nout = n + 1L)
  if (o[n + 1L] > 0) warning(simpleWarning("NaNs produced", quote(log((1 - r) * (1 + r)))))
  o <- o[seq_len(n)]
  if (!is.null(at <- attributes(r))) attributes(o) <- at
  o
}

# Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.6.7; research_vec op 59, Arten in
# core/research_core_impl.h)
.da_rv <- function(art, x, par, nout) .research_vec(59L, as.double(x), c(art, par), nout)

# Deutsche Monatsabkuerzungen fuer Grafikachsen (month.abb ist englisch)
.monate_kurz <- c("Jan", "Feb", "M\u00e4r", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez")

#' Jahr und Monat ganzzahlig aus der Tageszahl (seit 1.5.1; seit 1.6.7 im Kern sl_kal_ym, core/slc_kal.cpp)
#'
#' Statt \code{format(x, "\%Y")} bzw. \code{"\%Y-\%m"} je Tag (as.POSIXlt): Kalender aus der abgerundeten Tageszahl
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

#' match() fuer zwei Date-Vektoren ueber die abgerundete Tageszahl (seit 1.5.1; seit 1.6.7 im Kern sl_kal_match)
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

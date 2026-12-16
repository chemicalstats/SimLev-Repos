# Prüfzugang SIM: interne Funktionen, die nur die Tests rufen.

#--------> Hilfsfunktion zur Berechnung der Kurtosis:
calculate_kurtosis <- function(x, na.rm = TRUE, excess = TRUE){
  o <- .skew_kurt(x, na.rm, excess)
  if (o[4] != 0) return(NA)
  o[2]
}

#' x nach § 32a EStG in der Tarifwaehrung: zvE * Kurs auf volle Einheiten abgerundet (negativ: 0), mit Tabellenstufe
#' auf ein Vielfaches der Stufe abgerundet plus Zuschlag (seit 1.6.6)
#' @keywords internal
#' @noRd
.tariff_x <- function(tariff, zve) .tariff_kern(tariff, zve, 4L)

#' Tarifliche Einkommensteuer T(x) (§ 32a Abs. 1 EStG)
#'
#' Seit 1.6.6 mit Tarifwaehrung und Tabellenstufen: x nach .tariff_x(), Zwischenergebnisse der
#' Multiplikationen nach dem Horner-Schema auf r$stellen Stellen gekuerzt (trunc(round(v 10^d, 6)) / 10^d), Steuer
#' auf volle Einheiten abgerundet, bei DM durch den Kurs geteilt (in EUR ungerundet). Ohne die Zeilen wie bisher.
#' @param tariff Objekt aus tax_tariff()
#' @param zve Zahl. Zu versteuerndes Einkommen in EUR
#' @return ESt in EUR (volle EUR; bei Tarifwaehrung DM volle DM in EUR umgerechnet)
#' @keywords internal
#' @noRd
.tariff_income_tax <- function(tariff, zve) .tariff_kern(tariff, zve, 1L)

#' Solidaritaetszuschlag S(E) auf die Einkommensteuer (§§ 3 Abs. 3, 4 SolZG)
#' @param tariff Objekt aus tax_tariff()
#' @param est Zahl. Einkommensteuer in EUR
#' @return Soli in EUR (Bruchteile eines Cents bzw. bei DM eines Pfennigs bleiben ausser Ansatz; DM in EUR ungerundet)
#' @keywords internal
#' @noRd
.tariff_soli <- function(tariff, est) .tariff_kern(tariff, est, 2L)

#' Grenzsteuersatz in Prozent: Ableitung der Zonenformel (2 a u + b) / teiler am x nach .tariff_x()
#' @keywords internal
#' @noRd
.tariff_marginal <- function(tariff, zve) .tariff_kern(tariff, zve, 5L)

# Genauere Renditeformeln (seit 1.6.2; gleicher Ausdruck in Python _pz_por.py und Julia pz_por_simlev.jl, im Kern slk_sim_evaluate.h
# und slc_abh_tcop.cpp). Ausserhalb der Bereiche, in denen die genaue Fassung dasselbe bedeutet, die bisherige Formel.
#   .cagr_q(q, yrs)   q^(1/yrs) - 1 als expm1(log(q) / yrs) (q >= 0, yrs endlich und != 0)
#   .pow1m(x, e)      (1 + x)^e - 1 als expm1(log1p(x) * e) (x >= -1, e endlich und != 0)
#   .geo_ret(x)       prod(1 + x) - 1 als expm1(sum(log1p(x))) (kein NA, alle x >= -1)
#   .geo_ann(x, yrs)  prod(1 + x)^(1/yrs) - 1 als expm1(sum(log1p(x)) / yrs) (wie beide oben)
#   .log1mr2(r)       log(1 - r^2): log1p(-r^2) fuer r^2 < 1/2, sonst log((1 - r)(1 + r)); Fehler <= 1,4 ulp
# Seit 1.7.0 rechnet der Kern (core/slc_gnu_num.h, gnu_pow1m, gnu_cagr_q, gnu_log1mr2, gnu_geo_ret, gnu_geo_ann, gnu_near_eq) alle, auch fuer die Kerne selbst (die geometrische
# TER der Rueckrechnung elementweise in sl_backcast_prep);
# bei Laenge ungleich 1 wie bisher die alte Formel. Die Huelle uebernimmt die Attribute des ersten Arguments.
.num_kern <- function(w, a, b = numeric(0), extra = 0, nout) {
  x <- as.numeric(c(a, b)); na <- length(a); nb <- length(b)
  o <- switch(w, .Call(C_gnu_pow1m, x, na, nb, extra, nout), .Call(C_gnu_cagr_q, x, na, nb, extra, nout),
              .Call(C_gnu_log1mr2, x, na, nb, extra, nout), .Call(C_gnu_geo_ret, x, na, nb, extra, nout),
              .Call(C_gnu_geo_ann, x, na, nb, extra, nout))
  if (w <= 3 && length(a) == nout && !is.null(at <- attributes(a))) attributes(o) <- at
  o
}

# Einzelwerte ohne Attribute direkt (dieselbe Rechnung, weniger Aufwand je Aufruf)

#' @keywords internal
#' @noRd
.cagr_q <- function(q, yrs) {
  if (length(q) == 1L && length(yrs) == 1L && is.null(attributes(q))) .Call(C_gnu_cagr_q, as.double(c(q, yrs)), 1, 1, 0, 1)
  else .num_kern(2, q, yrs, nout = .num_n(q, yrs))
}

#' @keywords internal
#' @noRd
.pow1m <- function(x, e) {
  if (length(x) == 1L && length(e) == 1L && is.null(attributes(x))) .Call(C_gnu_pow1m, as.double(c(x, e)), 1, 1, 0, 1)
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

#--------> Schiefe und Kurtosis (seit 1.7.0 im Kern: gnu_moments, sl_num_moments in core/slc_gnu_num.h, dieselbe
# Rechnung wie die Auswertung von simulation() und result_analysis()): Summanden (d * d) * d bzw. (d * d) * (d * d),
# Mittel und Streuung wie mean() und sd(); zu wenige Werte, Streuung 0 oder nicht endlich (auch NA mit na.rm = FALSE,
# Inf) ergeben ein logisches NA wie bis 1.6.6
# seit 1.7.0 mit der Rauschschwelle der Auswertung (regel 1 wie simulation() und result_analysis(): eine Streuung im
# Rundungsrauschen gilt als 0, Ergebnis NA; bis 1.6.6 nur Streuung genau 0)
.skew_kurt <- function(x, na.rm, excess) {
  o <- .Call(C_gnu_moments, as.double(x), if (isTRUE(na.rm)) 1 else 0, if (isTRUE(excess)) 1 else 0, 1, 4)
  o
}

#--------> Hilfsfunktion zur Berechnung der Skewness:
calculate_skewness <- function(x, na.rm = TRUE){
  o <- .skew_kurt(x, na.rm, TRUE)
  if (o[3] != 0) return(NA)
  o[1]
}

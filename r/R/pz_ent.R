# Prüfzugang ENT: interne Funktionen, die nur die Tests rufen.


#' Perioden-Kennzahl aus einer Tagesreihe ueber Kalendergrenzen (letzte Zeile je Periode; seit 1.7.0 im Kern
#' sl_kal_period_last, leere Daten: integer(0), bis 1.6.6 1)
#' @keywords internal
#' @noRd
.period_ends <- function(dates, frequency)
  .Call(C_sl_kal_period_last, as.vector(as.double(unclass(dates))), match(frequency, c("month", "quarter", "year")) + 1L)

# =============================================================================
#  ind_indicators_ehlers.R  --  Indikatorbibliothek (seit 1.6.6): adaptive Mittel (indicator_adaptive_ma),
#                           Ehlers-Filter (indicator_filter), Hilbert-Trendmodus (indicator_trend_mode) und Center of
#                           Gravity (indicator_cog); Kern core/slk_ind_ehlers.h
# -----------------------------------------------------------------------------
#  Wie r/R/ind_indicators.R: die Huellen rechnen nichts, .ind_call prueft die Argumente gegen .IND_SPEC (erzeugt aus
#  core/indikatoren.tsv) und ruft den Kern. Hier stehen nur die Regeln zwischen Argumenten mit den Meldungen i3b.*
#  (.ind_regeln_i3b, von .ind_call nach den Regeln von I2 gerufen) und die vier Funktionen. Gegenstuecke:
#  python/simlev/_ind_indicators_ehlers.py, julia/src/ind_indicators_ehlers.jl.
# =============================================================================

# Regeln zwischen Argumenten (Sonderfallliste 6.3, 6.6; Bandpass stabil nur mit bandwidth < period / 8); Werte gesetzt
# oder Standard der Methode j
.ind_regeln_i3b <- function(fn, sp, j, wahl, par) {
  w <- function(a) .ind_wert(sp, par, a, j)
  if (fn == "indicator_adaptive_ma") {
    if (wahl == "kama" && w("fast") > w("slow")) chk_stop("i3b.fast_slow", fn)
    if (wahl == "frama" && w("n") %% 2 != 0) chk_stop("i3b.frama_gerade", fn)
    if (wahl == "mama" && w("slow_limit") > w("fast_limit")) chk_stop("i3b.limit", fn)
  }
  if (fn == "indicator_filter" && wahl == "bandpass" && !(8 * w("bandwidth") < w("period"))) chk_stop("i3b.bandwidth", fn)
  invisible(NULL)
}

#' Adaptive gleitende Mittel: KAMA, FRAMA, MAMA, Instantaneous Trendline
#'
#' Siehe die Hilfeseite \code{indicator_adaptive_ma}.
#' @export
indicator_adaptive_ma <- function(x = NULL, n = NULL, method = c("kama", "frama", "mama", "ehlers"), fast = NULL,
                                  slow = NULL, fast_limit = NULL, slow_limit = NULL, trading = NULL, data = NULL,
                                  columns = NULL, trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_adaptive_ma", x, method,
            list(n = n, fast = fast, slow = slow, fast_limit = fast_limit, slow_limit = slow_limit),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Ehlers-Filter und Kalman-Filter
#'
#' Siehe die Hilfeseite \code{indicator_filter}.
#' @export
indicator_filter <- function(x = NULL, period = NULL, type = NULL, period2 = NULL, poles = NULL, bandwidth = NULL,
                             gamma = NULL, q = NULL, trading = NULL, data = NULL, columns = NULL,
                             trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_filter", x, type,
            list(period = period, period2 = period2, poles = poles, bandwidth = bandwidth, gamma = gamma, q = q),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Hilbert-Trendmodus
#'
#' Siehe die Hilfeseite \code{indicator_trend_mode}.
#' @export
indicator_trend_mode <- function(x = NULL, trading = NULL, data = NULL, columns = NULL,
                                 trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_trend_mode", x, NULL, list(),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

#' Center of Gravity
#'
#' Siehe die Hilfeseite \code{indicator_cog}.
#' @export
indicator_cog <- function(x = NULL, n = NULL, trading = NULL, data = NULL, columns = NULL,
                          trading_days = c("auto", "filled", "all")) {
  .ind_call("indicator_cog", x, NULL, list(n = n),
            trading = trading, data = data, columns = columns, trading_days = trading_days)
}

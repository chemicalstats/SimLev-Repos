# tests/werkzeuge/gleichlauf/ind_fuzz_i3b.R – Argumente des dritten Teils der Zufallsfamilie ind (seit 1.6.6;
# eingebunden von ind_fuzz.R): indicator_adaptive_ma (kama, frama, mama, ehlers), indicator_filter (alle Typen),
# indicator_trend_mode, indicator_cog mit Standards, zufälligen Parametern an den Grenzen der Bereiche und gelegentlich
# ungültigen Werten (Meldungen). Nutzt pick() und coin() aus ind_fuzz.R.
argumente_i3b <- function(n_len, spalten = NULL) {
  fn <- pick(c("indicator_adaptive_ma", "indicator_adaptive_ma", "indicator_filter", "indicator_filter",
               "indicator_filter", "indicator_trend_mode", "indicator_cog"))
  a <- list()
  if (fn == "indicator_adaptive_ma") {
    me <- pick(c("kama", "frama", "mama", "ehlers"))
    if (me != "kama" || coin(0.5)) a$method <- me
    if (me == "kama") {
      if (coin(0.6)) a$n <- pick(list(1, 2, 5, 10, 30, 252, max(1, n_len), n_len + 1))
      if (coin(0.5)) { a$fast <- pick(list(1, 2, 3, 10)); a$slow <- pick(list(10, 30, 60)) }
    } else if (me == "frama") {
      if (coin(0.6)) a$n <- pick(list(2, 4, 16, 64, 2 * max(1, n_len %/% 2)))
    } else if (me == "mama" && coin(0.5)) {
      a$fast_limit <- pick(list(0.5, 0.25, 1, 0.1))
      a$slow_limit <- pick(list(0.05, 0.0625, 0.01, 0.1))
    }
  } else if (fn == "indicator_filter") {
    ty <- pick(c("supersmoother", "butterworth", "gauss", "highpass", "bandpass", "laguerre", "roofing", "decycler",
                 "ultimate", "kalman"))
    a$type <- ty
    if (!(ty %in% c("laguerre", "kalman")) && coin(0.6)) a$period <- pick(list(2, 3, 10, 20, 48, 250, 1000))
    if (ty == "roofing" && coin(0.5)) a$period2 <- pick(list(2, 5, 10, 40))
    if (ty == "gauss" && coin(0.7)) a$poles <- pick(list(1, 2, 3, 4))
    if (ty == "butterworth" && coin(0.7)) a$poles <- pick(list(2, 3))
    if (ty == "bandpass" && coin(0.6)) {
      a$bandwidth <- pick(list(0.1, 0.05, 0.3, 0.875))
      if (is.null(a$period)) a$period <- pick(list(10, 20, 48))
      if (8 * a$bandwidth >= a$period && coin(0.8)) a$bandwidth <- 0.1
    }
    if (ty == "laguerre" && coin(0.6)) a$gamma <- pick(list(0, 0.5, 0.8, 0.95, 0.999))
    if (ty == "kalman" && coin(0.95)) a$q <- pick(list(1e-8, 1e-3, 0.1, 1, 1e4))
  } else if (fn == "indicator_cog") {
    if (coin(0.7)) a$n <- pick(list(1, 2, 3, 10, 50, max(1, n_len), n_len + 1))
  }
  if (length(a) && coin(0.04)) a[[pick(names(a))]] <- pick(list(0, -1, 2.5, "x", TRUE, 1, 5))
  list(fn = fn, a = a)
}

# Indikatorregeln (IND): Indikatorregeln. (1) Verzögerung: signal(lag = 1)[t] = signal(lag = 0)[t - 1] exakt; (2) Zeilen ohne Wert
# ändern nichts: f(x)[Zeilen mit Wert] = f(x ohne diese Zeilen); (3) high/low-Fassung gegen TTR (Wilder, Lane,
# Lambert, Chande, Keltner/Chester) auf denselben Kursen.
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
d <- mkdaten(1500L, 1L, 77L); x <- d$A1
gleich <- function(a, b) length(a) == length(b) && all((is.na(a) & is.na(b)) | (!is.na(a) & !is.na(b) & a == b))
wert <- function(v) if (is.data.frame(v)) as.matrix(v[vapply(v, is.numeric, NA)]) else if (is.list(v)) as.matrix(as.data.frame(v)) else as.matrix(v)
# (1) Verzögerung
sig <- list(signal_cross = function(l) signal_cross(x, gleit_ma(x, 50), lag = l),
            signal_crossover = function(l) signal_crossover(x, fast = 20, slow = 100, lag = l),
            signal_drawdown = function(l) signal_drawdown(x, sell_dd = 0.1, buy_dd = 0.05, lag = l),
            signal_ema = function(l) signal_ema(x, n = 50, lag = l), signal_momentum = function(l) signal_momentum(x, n = 60, lag = l),
            signal_sma = function(l) signal_sma(x, n = 50, lag = l), signal_threshold = function(l) signal_threshold(x / x[1] * 100, buy = 105, sell = 95, lag = l),
            signal_volatility = function(l) signal_volatility(x, n = 20, threshold = 0.15, lag = l))
gleit_ma <- function(v, n) { o <- rep(NA_real_, length(v)); s <- 0; for (i in seq_along(v)) { s <- s + v[i]; if (i > n) s <- s - v[i - n]; if (i >= n) o[i] <- s / n }; o }
for (nm in names(sig)) {
  r <- tryCatch({ s0 <- wert(q(sig[[nm]](0L))); s1 <- wert(q(sig[[nm]](1L))); n <- nrow(s0)        # je Spalte (buy, sell) verschoben
                  a1 <- s1[-1, , drop = FALSE]; a0 <- s0[-n, , drop = FALSE]
                  sum(!((is.na(a1) & is.na(a0)) | (!is.na(a1) & !is.na(a0) & a1 == a0))) }, error = function(e) NA)
  melde("IND-REGELN-1", paste(nm, "Zeilen mit lag = 1 ungleich lag = 0 eine Zeile früher"), if (is.na(r)) "Fehler" else r, 0, isTRUE(r == 0))
}
# (2) Zeilen ohne Wert
set.seed(5); lo <- sort(sample(300:1400, 40)); xn <- x; xn[lo] <- NA; dn <- data.frame(date = d$date, A1 = xn); dk <- dn[-lo, ]
ind <- list(indicator_ma = function(D) indicator_ma(D, n = 20, columns = "A1"), indicator_rsi = function(D) indicator_rsi(D, n = 14, columns = "A1"),
            indicator_roc = function(D) indicator_roc(D, n = 20, columns = "A1"), indicator_volatility = function(D) indicator_volatility(D, n = 20, ppy = 252, columns = "A1"),
            indicator_rolling = function(D) indicator_rolling(D, n = 20, stat = "sd", columns = "A1"), indicator_macd = function(D) indicator_macd(D, columns = "A1"),
            indicator_drawdown = function(D) indicator_drawdown(D, columns = "A1"), indicator_trix = function(D) indicator_trix(D, n = 15, columns = "A1"),
            indicator_regression = function(D) indicator_regression(D, n = 30, output = "slope", columns = "A1"), indicator_efficiency = function(D) indicator_efficiency(D, n = 20, type = "kaufman", columns = "A1"))
for (nm in names(ind)) {
  r <- tryCatch({ a <- wert(q(ind[[nm]](dn))); b <- wert(q(ind[[nm]](dk))); a <- a[-lo, , drop = FALSE]
                  if (!identical(dim(a), dim(b))) NA else sum(!((is.na(a) & is.na(b)) | (!is.na(a) & !is.na(b) & a == b))) }, error = function(e) NA)
  melde("IND-REGELN-2", paste(nm, "Werte an Zeilen mit Kurs ungleich der Rechnung ohne die leeren Zeilen"), if (is.na(r)) "Fehler oder andere Form" else r, 0, isTRUE(r == 0))
}
# (3) high/low gegen TTR: Option vorhanden und Ergebnis ≤ 1e-12 relativ
suppressMessages(library(TTR))
k <- mkdaten(1500L, 3L, 78L); cl <- k$A1; hi <- pmax(cl, k$A2 / k$A2[1] * cl[1] * 1.01); lo <- pmin(cl, k$A3 / k$A3[1] * cl[1] * 0.99)
D <- data.frame(date = k$date, close = cl, high = hi, low = lo); HLC <- cbind(hi, lo, cl); HL <- cbind(hi, lo)
ttr <- list(atr = list(indicator_atr, function() TTR::ATR(HLC, n = 14, maType = "EMA", wilder = TRUE)[, "atr"], list(n = 14)),
            adx = list(indicator_adx, function() TTR::ADX(HLC, n = 14)[, "ADX"], list(n = 14)),
            cci = list(indicator_cci, function() TTR::CCI(HLC, n = 20), list(n = 20)),
            stochastic = list(indicator_stochastic, function() TTR::stoch(HLC, nFastK = 14, nFastD = 3, nSlowD = 3)[, "fastK"], list(n = 14)),
            aroon = list(indicator_aroon, function() TTR::aroon(HL, n = 25)[, "oscillator"], list(n = 25)),
            sar = list(indicator_sar, function() as.vector(TTR::SAR(HL)), list()),
            keltner = list(indicator_bands, function() TTR::keltnerChannels(HLC, n = 20)[, "mavg"], list(n = 20, type = "keltner")),
            stop = list(indicator_stop, NULL, list(n = 22)), ichimoku = list(indicator_ichimoku, NULL, list()))
for (nm in names(ttr)) { f <- ttr[[nm]][[1]]; hat <- all(c("high", "low") %in% names(formals(f)))
  if (!hat) { melde("IND-REGELN-3", paste(nm, "Option high/low"), "fehlt", "vorhanden, ≤ 1e-12 relativ zu TTR", FALSE); next }
  if (is.null(ttr[[nm]][[2]])) { melde("IND-REGELN-3", paste(nm, "Option high/low"), "vorhanden, ohne Vergleichsquelle", "Vergleich nach Formelblatt", FALSE); next }
  a <- as.vector(wert(q(do.call(f, c(list(x = D, columns = "close", high = "high", low = "low"), ttr[[nm]][[3]])))))[seq_len(nrow(D))]; b <- ttr[[nm]][[2]]()
  ok <- !is.na(a) & !is.na(b); e <- if (any(ok)) max(abs(a[ok] - b[ok]) / pmax(1, abs(b[ok]))) else Inf
  melde("IND-REGELN-3", paste(nm, "high/low gegen TTR"), zahl(e), "≤ 1e-12", e <= 1e-12) }

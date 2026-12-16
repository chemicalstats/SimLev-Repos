# test-regime-szenario-parameter.R
# Regime, Szenarien, Signalanalyse und Parametersuche (seit 1.7.0): Mindestzahl und Vergleich ohne Regime im
# Regimemodell, Pruefung je Annahme im Entropy Pooling, Hansen-Hodrick-Gewichte und tatsaechlicher Polynomgrad in
# signal_analysis, Gleichstand nach dem eigenen Wert, gleichmaessige ganzzahlige Ziehung, Richtung der Kennzahlen,
# gewichtetes Plateau und Nachbarn ohne volle Abstandsmatrix in der Parametersuche. Sollwerte aus Handrechnung,
# geschlossener Loesung oder Basis-R (Herleitung je Test), ohne Blick in den Code.
testthat::local_edition(3)

meldungen <- function(expr) {
  m <- character(0); w <- character(0)
  r <- withCallingHandlers(expr,
                           message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") },
                           warning = function(e) { w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning") })
  list(r = r, m = m, w = w)
}
tage <- function(n) seq.Date(as.Date("2012-01-02"), by = "day", length.out = n)
kurse_aus <- function(R) 100 * exp(apply(rbind(0, R), 2, cumsum))

# ---------------------------------------------------------------------------------------------------------------------
# Regimemodell
# ---------------------------------------------------------------------------------------------------------------------

test_that("regime_hmm: Mindestzahl k * max(50, 5 * Spalten) Perioden", {
  # 14 Spalten, k = 2: 2 * max(50, 70) = 140 Perioden; 139 brechen ab, 140 rechnen (mit Warnung: 241 Parameter bei
  # 140 * 14 = 1960 < 2410 Datenwerten). 1 Spalte, k = 3: 3 * 50 = 150.
  set.seed(3)
  R <- matrix(rnorm(141 * 14, 0, 0.01), 141, 14)
  d0 <- data.frame(date = tage(142), kurse_aus(R)); names(d0)[-1] <- paste0("x", 1:14)
  d <- d0[1:140, ]                                                           # 139 Perioden
  expect_error(regime_hmm(d, paste0("x", 1:14), k = 2, frequency = "day"), "140 Perioden|mindestens 140")
  r <- meldungen(regime_hmm(d0, paste0("x", 1:14), k = 2, frequency = "day", n_start = 1))
  expect_identical(nrow(r$r$filtered), 141L)
  expect_true(any(grepl("241 Parameter", r$w)))
  x <- data.frame(date = tage(150), a = 100 * exp(cumsum(rnorm(150, 0, 0.01))))
  expect_error(regime_hmm(x, "a", k = 3, frequency = "day"), "149 Perioden, mindestens 150")
  x <- data.frame(date = tage(151), a = 100 * exp(cumsum(rnorm(151, 0, 0.01))))
  expect_s3_class(suppressMessages(regime_hmm(x, "a", k = 3, frequency = "day", n_start = 1)), "SimLevHMM")
})

test_that("regime_hmm: Ausreisser am Rand ohne Abbruch und ohne Zustand auf einer Periode (seit 1.7.1)", {
  # Normalverteilte Renditen ohne Regime, ein Wert auf Mittel + m sd gesetzt. Bis 1.7.0 brach ein Ausreisser in der
  # letzten Periode die Schaetzung ab (Zeile der Uebergangsmatrix ohne Gewicht, 0/0), einer in der ersten Periode liess
  # einen Zustand auf diese eine Periode zusammenfallen (Varianz = Ridge-Zuschlag). Sollwert aus der Regel: jede
  # Varianz eines Zustands mindestens 1e-3 x Datenvarianz (crossprod(X - mu) / T), also Volatilitaet >= sqrt(1e-3)
  # x Datenvolatilitaet; Abbruchschranke erreicht.
  set.seed(7)
  for (fall in list(c(250, 8), c(1, 6))) {
    x <- rnorm(250, 0, 0.01); x[fall[1]] <- mean(x) + fall[2] * sd(x)
    d <- data.frame(date = tage(251), a = kurse_aus(matrix(x)))
    h <- suppressMessages(regime_hmm(d, "a", k = 2, frequency = "day"))
    X <- diff(log(d$a)); v <- mean((X - mean(X))^2)
    expect_true(h$converged)
    expect_true(all((h$volatility[, 1] / 100)^2 / h$ppy >= 1e-3 * v))
    expect_gt(min(h$volatility) / max(h$volatility), 0.01)
  }
})

test_that("regime_hmm: loglik_1 und bic_1 wie die Normalverteilung von Hand", {
  # Ein Zustand: mu = Spaltenmittel, S = crossprod(X - mu) / T + ridge mit ridge = diag(1e-10 + 1e-6 * mittlere
  # Spaltenvarianz); loglik_1 = Summe der Log-Dichten der bivariaten Normalverteilung, bic_1 = -2 loglik_1 +
  # (d + d (d + 1) / 2) log T. Daten ohne Regime: bic_1 < bic und ein Hinweis.
  set.seed(11)
  T <- 400; R <- cbind(rnorm(T, 3e-4, 0.01), rnorm(T, 1e-4, 0.02))
  d <- data.frame(date = tage(T + 1), kurse_aus(R)); names(d)[-1] <- c("a", "b")
  r <- meldungen(regime_hmm(d, c("a", "b"), k = 2, frequency = "day"))
  h <- r$r
  X <- diff(log(as.matrix(d[, c("a", "b")])))
  mu <- colMeans(X); Xc <- sweep(X, 2, mu)
  S <- crossprod(Xc) / T + diag(1e-10 + 1e-6 * mean(apply(X, 2, var)), 2)
  q <- rowSums((Xc %*% solve(S)) * Xc)
  ll <- sum(-0.5 * (2 * log(2 * pi) + log(det(S)) + q))
  expect_equal(h$loglik_1, ll, tolerance = 1e-9)
  expect_equal(h$bic_1, -2 * ll + 5 * log(T), tolerance = 1e-9)
  expect_true(h$bic_1 < h$bic)
  expect_true(any(grepl("ein Modell ohne Regime", r$m)))
  expect_true(any(grepl("Ohne Regime \\(ein Zustand\\)", capture.output(print(h)))))
  # mit Regimen (Volatilitaet 0,005 und 0,03 in Bloecken von 150 Tagen): k = 2 besser, kein Hinweis
  v <- rep(rep(c(0.005, 0.03), each = 150), length.out = 900)
  d2 <- data.frame(date = tage(901), a = 100 * exp(cumsum(c(0, rnorm(900, 0, v)))))
  r2 <- meldungen(regime_hmm(d2, "a", k = 2, frequency = "day"))
  expect_true(r2$r$bic < r2$r$bic_1)
  expect_false(any(grepl("ein Modell ohne Regime", r2$m)))
})

test_that("regime_hmm: converged auch, wenn die Schranke genau im letzten Schritt erfuellt ist", {
  # Das EM-Verfahren ist deterministisch: mit max_iter = Zahl der benoetigten Schritte laeuft derselbe Pfad und endet
  # an der Schranke im letzten erlaubten Schritt -> converged = TRUE ohne Warnung (bis 1.6.6 FALSE mit Warnung);
  # mit einem Schritt weniger nicht konvergiert.
  set.seed(5)
  v <- rep(rep(c(0.006, 0.02), each = 100), length.out = 600)
  d <- data.frame(date = tage(601), a = 100 * exp(cumsum(c(0, rnorm(600, 0, v)))))
  h <- suppressMessages(regime_hmm(d, "a", k = 2, frequency = "day", n_start = 1))
  expect_true(h$converged)
  it <- h$iterations
  r <- meldungen(regime_hmm(d, "a", k = 2, frequency = "day", n_start = 1, max_iter = it))
  expect_true(r$r$converged)
  expect_identical(r$r$iterations, it)
  expect_false(any(grepl("Iterationsgrenze", r$w)))
  r <- meldungen(regime_hmm(d, "a", k = 2, frequency = "day", n_start = 1, max_iter = it - 1L))
  expect_false(r$r$converged)
  expect_true(any(grepl("Iterationsgrenze", r$w)))
})

# ---------------------------------------------------------------------------------------------------------------------
# Entropy Pooling
# ---------------------------------------------------------------------------------------------------------------------

test_that("scenario_entropy_pooling: jede Annahme an ihrer eigenen Groesse geprueft", {
  # Dezimalrenditen A in [-0,05, 0,05], Annahme Mittel 0,08 (unerfuellbar: groesstes Szenario 0,05) neben einer
  # erfuellbaren Annahme in grossen Einheiten (Niveau im Mittel hoechstens 1e6, Szenarien um 1000, nicht bindend).
  # Die beste Loesung legt fast alles Gewicht auf das groesste Szenario: Abweichung 0,08 - 0,05 = 0,03. Bis 1.6.6
  # Schwelle 1e-4 * 1e6 = 100 -> keine Warnung; je Annahme 1e-4 * max(0,08, Streuung von A) < 1e-5 -> Warnung (genau
  # 1 Bedingung) und effective_n < 2.
  set.seed(2)
  n <- 400
  s <- data.frame(A = c(0.05, runif(n - 1, -0.05, 0.049)), N = rnorm(n, 1000, 50))
  r <- meldungen(scenario_entropy_pooling(s, "A", list(view_mean("A", 0.08), view_mean("N", 1e6, op = "<=")),
                                          states = "N"))
  expect_true(any(grepl("1 Bedingung\\(en\\)", r$w)))
  expect_true(any(grepl("effective_n", r$w)))
  expect_lt(r$r$effective_n, 2)
  # erfuellbar: keine Warnung, Annahmen getroffen
  r <- meldungen(scenario_entropy_pooling(s, "A", list(view_mean("A", 0.01), view_mean("N", 1e6, op = "<=")),
                                          states = "N"))
  expect_identical(r$w, character(0))
  expect_equal(sum(r$r$prob * s$A), 0.01, tolerance = 1e-6)
  # Wahrscheinlichkeit unter 1e-4 fuer ein Ereignis, das in keinem Szenario vorkommt: Abweichung 5e-5 (bis 1.6.6
  # unter der Schwelle 1e-4), Groesse der Annahme 5e-5 -> Warnung
  r <- meldungen(scenario_entropy_pooling(s, "A", list(view_prob(function(x) x$A > 1, 5e-5))))
  expect_true(any(grepl("Bedingung", r$w)))
})

# ---------------------------------------------------------------------------------------------------------------------
# Signalanalyse
# ---------------------------------------------------------------------------------------------------------------------

hh_var <- function(z, pos, L) sum(outer(z, z) * (abs(outer(pos, pos, "-")) <= L))
# Varianz der Differenz aus den Tagesrenditen (seit 1.7.1): Differenz = sum_j W_j r_j (einfache Renditen, bis auf den
# Zinseszins), W_j = Summe der Gewichte w der Stichtage t0 (Zeile des Kurses), deren Horizont den Tag j enthaelt
# (r_j = P_j / P_{j-1} - 1, j = t0 + 1, ..., t0 + h); Varianz sum_j W_j^2 (r_j - rq)^2 ueber die Tage in einem Horizont,
# rq deren mittlere Tagesrendite (Hodrick 1992, Form 1B, auf die Differenz uebertragen). Hier mit einer Schleife je Tag.
tage_var <- function(P, t0, w, h) {
  r <- c(NA, P[-1] / P[-length(P)] - 1); W <- numeric(length(P)); drin <- logical(length(P))
  for (i in seq_along(t0)) { j <- (t0[i] + 1):(t0[i] + h); W[j] <- W[j] + w[i]; drin[j] <- TRUE }
  rq <- mean(r[drin]); sum(W[drin]^2 * (r[drin] - rq)^2)
}

test_that("signal_analysis: Hansen-Hodrick-Gewichte und Spread aus Tagesrenditen bei step < horizon", {
  # Vorwaertsrenditen ueber horizon = 6 Zeilen an Stichtagen im Abstand step = 2 ueberlappen bis zum Abstand
  # L = ceiling(6 / 2) - 1 = 2 Stichtage. Varianz des Mittels eines Bereichs: Summe aller Kreuzprodukte der
  # Abweichungen e_i e_j der Stichtage dieses Bereichs mit |Stichtag i - Stichtag j| <= L (Gewicht 1) / n^2 (Rechnung
  # mit outer(), Hansen & Hodrick 1980). Spread seit 1.7.1: Varianz der Differenz aus den Tagesrenditen (tage_var) mit
  # den Gewichten 1 / n_hi im obersten und -1 / n_lo im untersten Bereich, p = 2 pnorm(-|t|).
  set.seed(7)
  n <- 160
  d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n))
  d$p <- 100 * cumprod(1 + rnorm(n, 5e-4, 0.01)); d$s <- rnorm(n)
  sa <- signal_analysis(d, "s", "p", horizon = 6, step = 2, bins = 3, degree = 0)
  expect_identical(sa$test, "hansen_hodrick")
  f <- sa$data$forward; b <- as.integer(sa$data$bin); pos <- seq_along(f); L <- 2
  for (j in seq_len(3)) {
    e <- f[b == j] - mean(f[b == j])
    v <- hh_var(e, pos[b == j], L) / sum(b == j)^2
    expect_equal(sa$bins$se[j], sqrt(v), tolerance = 1e-12)
    expect_equal(sa$bins$t[j], mean(f[b == j]) / sqrt(v), tolerance = 1e-12)
  }
  e0 <- f - mean(f)
  expect_equal(unname(sa$overall["t"]), mean(f) / sqrt(hh_var(e0, pos, L) / length(f)^2), tolerance = 1e-12)
  t0 <- 1 + 2 * (seq_along(f) - 1)                     # Stichtage 1, 3, 5, ... (Kalendertage ohne Luecken)
  w <- (b == 3) / sum(b == 3) - (b == 1) / sum(b == 1)
  tt <- (mean(f[b == 3]) - mean(f[b == 1])) / sqrt(tage_var(d$p, t0, w, 6))
  expect_equal(unname(sa$spread["t"]), tt, tolerance = 1e-12)
  expect_equal(unname(sa$spread["p"]), 2 * pnorm(-abs(tt)), tolerance = 1e-12)
  expect_true(any(grepl("t nach Hansen-Hodrick", capture.output(print(sa)))))
  # step >= horizon: Welch-t wie stats::t.test, se = sd / sqrt(n)
  sw <- signal_analysis(d, "s", "p", horizon = 6, bins = 3, degree = 0)
  f <- sw$data$forward; b <- as.integer(sw$data$bin)
  tw <- stats::t.test(f[b == 3], f[b == 1])
  expect_identical(sw$test, "welch")
  expect_equal(unname(sw$spread["t"]), unname(tw$statistic), tolerance = 1e-12)
  expect_equal(unname(sw$spread["p"]), tw$p.value, tolerance = 1e-10)
  expect_equal(sw$bins$se, sw$bins$sd / sqrt(sw$bins$n), tolerance = 1e-15)
  expect_true(any(grepl("Welch-t", capture.output(print(sw)))))
})

test_that("signal_analysis: se und t NA bei Varianz 0, Quantilsgrenzen aus i / bins", {
  # horizon = 60, step = 1: L = 59. Steigt das Signal mit der Zeit, liegen die 33 bzw. 34 Stichtage jedes der drei
  # Bereiche innerhalb von 59 Abstaenden; die Hansen-Hodrick-Summe ist dann (Summe der Abweichungen)^2 = 0 (nur
  # Rundungsrauschen), se und t sind NA mit einer Warnung (3 Zeilen); alle 100 Stichtage zusammen nicht.
  set.seed(3); n <- 160
  d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n),
                  p = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)), s = seq_len(n))
  r <- meldungen(signal_analysis(d, "s", "p", horizon = 60, step = 1, bins = 3, degree = 0))
  expect_identical(r$w, "signal_analysis: Standardfehler (se) und t sind in 3 Zeile(n) NA (Bereiche bzw. alle Stichtage): Alle Stichtage dort liegen innerhalb eines Horizonts, die Varianz des Mittels ist daher 0.")
  expect_true(all(is.na(r$r$bins$se)) && all(is.na(r$r$bins$t)) && is.finite(r$r$overall[["t"]]))
  expect_identical(r$r$test, "hansen_hodrick")
  # 26 Stichtage (horizon = step = 5, 135 Tage), Signal 1..26: Quantile zu 0, 0.2, ..., 1 liegen bei Index
  # 1 + 25 p = 1, 6, 11, 16, 21, 26 genau auf Werten; links geschlossen -> 5, 5, 5, 5, 6 Werte. Mit
  # seq(0, 1, length.out = 6) waere p = 0.6000000000000001 und die Grenze knapp ueber 16 (6 und 4 Werte).
  n <- 135; t0 <- seq(1, n - 5, by = 5); x <- rep(NA_real_, n); x[t0] <- sample(26)
  d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n), p = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)),
                  x = x, y = 3 * x + 7)
  a <- signal_analysis(d, "x", "p", horizon = 5, degree = 0); b <- signal_analysis(d, "y", "p", horizon = 5, degree = 0)
  expect_identical(a$bins$n, c(5, 5, 5, 5, 6))
  expect_identical(as.integer(a$data$bin), as.integer(b$data$bin))
})

test_that("signal_analysis: Rueckfall auf Bartlett, wenn die Hansen-Hodrick-Varianz nicht positiv ist", {
  # horizon = 2, step = 1: Vorwaertsrenditen f_t = P_{t+2} / P_t - 1. Mit P_{t+2} = P_t (1 + a) bzw. (1 + c) im
  # Wechsel sind sie a, c, a, c, ...; Abweichungen vom Mittel +-(a - c) / 2 im Wechsel, L = 1: Hansen-Hodrick-Summe
  # n u^2 - 2 (n - 1) u^2 < 0 -> Bartlett: n u^2 + 2 (1 - 1/2) (-(n - 1) u^2) = u^2 (Bartlett-Gewicht 1/2).
  n <- 64; a <- 0.02; cc <- -0.01
  P <- numeric(n + 2); P[1:2] <- c(100, 101)
  for (t in 1:n) P[t + 2] <- P[t] * (1 + if (t %% 2) a else cc)
  d <- data.frame(date = seq.Date(as.Date("2019-01-01"), by = "day", length.out = n + 2), p = P, s = rnorm(n + 2))
  sa <- signal_analysis(d, "s", "p", horizon = 2, step = 1, bins = 2, degree = 0)
  f <- sa$data$forward; m <- mean(f); u <- (a - cc) / 2; nn <- length(f)
  expect_equal(f, rep(c(a, cc), length.out = nn), tolerance = 1e-12)
  v_bartlett <- (nn * u^2 + 2 * 0.5 * (-(nn - 1) * u^2)) / nn^2
  expect_equal(unname(sa$overall["t"]), m / sqrt(v_bartlett), tolerance = 1e-9)
})

test_that("signal_analysis: tatsaechlicher Polynomgrad mit Warnung", {
  # Signalwerte 1, 2, 3, 4, 4 + 1e-10, 4 + 2e-10: sechs verschiedene Werte (degree = 4 ist erlaubt), aber praktisch
  # nur vier Stellen -> z^4 ist von 1, z, z^2, z^3 linear abhaengig und faellt aus; Grad 3 mit Warnung, r^2 wie
  # lm(forward ~ signal + signal^2 + signal^3).
  set.seed(9)
  n <- 240
  d <- data.frame(date = seq.Date(as.Date("2016-01-01"), by = "day", length.out = n))
  d$p <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
  d$s <- rep(c(1, 2, 3, 4, 4 + 1e-10, 4 + 2e-10), length.out = n)
  r <- meldungen(signal_analysis(d, "s", "p", horizon = 5, bins = 3, degree = 4))
  sa <- r$r
  expect_true(any(grepl("Grad 4 ist nicht vollst", r$w)))
  expect_identical(sa$fit$model$degree, 3L)
  x <- sa$data$signal; y <- sa$data$forward
  expect_equal(sa$fit$r_squared, summary(lm(y ~ x + I(x^2) + I(x^3)))$r.squared, tolerance = 1e-8)
})

# ---------------------------------------------------------------------------------------------------------------------
# Parametersuche
# ---------------------------------------------------------------------------------------------------------------------

ps_daten <- function(n = 400, seed = 1) {
  set.seed(seed)
  d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
  d$A <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.011))
  d
}
ps_st <- function() create_strategy(A = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell"))
ps_b <- function(st) function(p) list(strategy = st, signal = function(df) signal_sma(df$A, p$n, p$band))

test_that("param_search: Gleichstand des Plateaus nach dem eigenen Wert (auch unendlich)", {
  # 2 x 2 Raster, radius 1: jeder Punkt hat alle vier Punkte als Nachbarn, alle Plateauwerte sind gleich (Mittel der
  # vier Werte). Bestes Plateau = Punkt mit dem besten eigenen Wert (bis 1.6.6 der Punkt mit der kleinsten Nummer).
  d <- ps_daten(300)
  ps <- suppressMessages(suppressWarnings(param_search(d, ps_b(ps_st()), param_space(n = c(10, 30), band = c(0, 1)),
                                                       burn_in = 40)))
  obj <- ps$objective
  for (v in list(c(0.1, 0.9, 0.3, 0.2), c(0.5, 0.5, Inf, 0.5), c(0.2, 0.2, 0.4, 0.4))) {
    q <- ps; q$results[[obj]] <- v
    pl <- param_plateau(q)
    expect_identical(length(unique(pl$plateau_mean)), 1L)
    expect_identical(summary(q)$best_plateau$id, q$results$id[which.max(v)])
  }
  q <- ps; q$results[[obj]] <- c(0.1, -0.9, 0.3, 0.2); q$maximize <- FALSE
  expect_identical(summary(q)$best_plateau$id, q$results$id[2])
})

test_that("param_search: Beispiel der Hilfe nennt das Plateau mit dem besseren eigenen Wert", {
  # 3 x 2 Raster n = 50, 100, 200, band = 0, 2; radius 1: Punkte mit n = 100 haben alle sechs Punkte als Nachbarn,
  # die mit n = 50 bzw. 200 die vier Punkte mit n in {50, 100} bzw. {100, 200}. Plateau von Hand, bestes Plateau =
  # hoechstes Plateau, bei Gleichstand der hoechste eigene Wert.
  set.seed(1)
  d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = 3000))
  d$A <- 100 * cumprod(1 + rnorm(3000, 3e-4, 0.011))
  ps <- suppressMessages(param_search(d, ps_b(ps_st()), param_space(n = c(50, 100, 200), band = c(0, 2)),
                                      burn_in = 250))
  r <- ps$results; v <- r[[ps$objective]]; lv <- match(r$n, c(50, 100, 200))
  pm <- vapply(seq_len(nrow(r)), function(i) mean(v[abs(lv - lv[i]) <= 1]), 0)
  kand <- which(pm == max(pm))
  expect_identical(summary(ps)$best_plateau$id, r$id[kand[which.max(v[kand])]])
  expect_equal(param_plateau(ps)$plateau_mean, pm, tolerance = 1e-14)
})

test_that("overfit_walk_forward: select = 'plateau' bei lauter gleichen Plateaus wie select = 'best'", {
  # 2 x 2 Raster, radius 1: in jedem Trainingsfenster haben alle Punkte dasselbe Plateau; die Auswahl nach dem
  # eigenen Wert ist dann die Auswahl von select = "best" (bis 1.6.6 immer der erste Punkt).
  d <- ps_daten(1600, 4)
  ps <- suppressMessages(suppressWarnings(param_search(d, ps_b(ps_st()), param_space(n = c(10, 40), band = c(0, 1)),
                                                       burn_in = 50)))
  a <- suppressWarnings(overfit_walk_forward(ps, train = 1, test = 0.5, select = "plateau"))
  b <- suppressWarnings(overfit_walk_forward(ps, train = 1, test = 0.5, select = "best"))
  expect_identical(a$windows$id, b$windows$id)
  expect_true(length(unique(b$windows$id)) > 1)
})

test_that("param_plateau: Richtung von sd, lpm und taxes; gewichtetes Plateau von Hand", {
  # sd, lpm, taxes: kleiner = besser, ungunstigster Wert der Nachbarschaft = Maximum (bis 1.6.6 Minimum).
  # Gewichtet: m + sqrt(valid / M) (Mittel der Nachbarn - m), m = Mittel aller Werte, M = groesste Zahl gueltiger
  # Nachbarn (3 x 3 Raster, radius 1: Ecke 4, Kante 6, Mitte 9 Nachbarn).
  d <- ps_daten(500, 2)
  ps <- suppressMessages(suppressWarnings(param_search(d, ps_b(ps_st()),
                                                       param_space(n = c(10, 20, 40), band = c(0, 0.5, 1)), burn_in = 50)))
  r <- ps$results
  li <- cbind(match(r$n, c(10, 20, 40)), match(r$band, c(0, 0.5, 1)))
  nb <- lapply(seq_len(nrow(r)), function(i) which(abs(li[, 1] - li[i, 1]) <= 1 & abs(li[, 2] - li[i, 2]) <= 1))
  for (k in c("sd", "lpm", "taxes")) {
    pl <- param_plateau(ps, metric = k)
    v <- r[[k]]
    expect_equal(pl$plateau_min, vapply(nb, function(j) max(v[j]), 0))
  }
  v <- r[[ps$objective]]
  pw <- param_plateau(ps, weighted = TRUE)
  m <- mean(v); M <- max(lengths(nb)); pm <- vapply(nb, function(j) mean(v[j]), 0)
  expect_equal(pw$plateau_mean, m + sqrt(lengths(nb) / M) * (pm - m), tolerance = 1e-14)
  expect_equal(param_plateau(ps)$plateau_mean, pm, tolerance = 1e-14)
})

test_that("param_range(integer = TRUE): jeder Wert gleich oft, LHS trifft jeden Wert", {
  # Linear: u gleichabstaendig in (0, 1), 10000 Werte -> jede ganze Zahl 1 ... 5 genau 2000-mal (floor(5 u) teilt
  # (0, 1) in fuenf gleiche Teile; bis 1.6.6 die Randwerte 1250-mal). Log: Anteil der Zelle [v - 0.5, v + 0.5] am
  # Logarithmus von [0.5, 10.5]: log((v + 0.5) / (v - 0.5)) / log(21). LHS mit 10 Punkten ueber 1 ... 10: jede Schicht
  # ((s - 1) / 10, s / 10) gibt genau den Wert s.
  u <- (seq_len(10000) - 0.5) / 10000
  z <- SimLev:::.ps_map(param_range(1, 5, integer = TRUE), u)
  expect_identical(as.vector(table(z)), rep(2000L, 5))
  N <- 1e5; u <- (seq_len(N) - 0.5) / N
  z <- SimLev:::.ps_map(param_range(1, 10, integer = TRUE, log = TRUE), u)
  soll <- N * log((1:10 + 0.5) / (1:10 - 0.5)) / log(21)
  expect_true(all(abs(as.vector(table(factor(z, 1:10))) - soll) <= 1))
  d <- ps_daten(200, 3)
  b <- function(p) list(strategy = ps_st(), signal = function(df) signal_sma(df$A, 5, p$band))
  for (s in 1:3) {
    ps <- suppressMessages(suppressWarnings(param_search(d, b, param_space(n = param_range(1, 10, integer = TRUE),
                                                                            band = param_range(0, 1)),
                                                         method = "lhs", n = 10, seed = s, burn_in = 20)))
    expect_identical(sort(ps$results$n), as.double(1:10))
  }
})

test_that("param_plateau: Nachbarn der Zufallssuche wie dist() und order() (ohne volle Matrix im Kern)", {
  # Raenge je Dimension auf [0, 1], euklidischer Abstand (stats::dist), je Punkt die ersten k von order(Abstand)
  # (bei Gleichstand die kleinere Zeile); Plateau = Mittel der Werte dieser Punkte.
  set.seed(8)
  n <- 300
  P <- data.frame(a = runif(n), b = sample(1:20, n, TRUE), c = rnorm(n))
  x <- structure(list(results = cbind(id = seq_len(n), P, sharpe = rnorm(n)), params = c("a", "b", "c"),
                      method = "random", objective = "sharpe", maximize = TRUE), class = "SimLevParamSearch")
  Z <- apply(as.matrix(P), 2, function(v) { r <- rank(v); (r - min(r)) / (max(r) - min(r)) })
  D <- as.matrix(stats::dist(Z))
  nb <- lapply(seq_len(n), function(i) utils::head(order(D[i, ]), 5))
  pl <- param_plateau(x, k = 5)
  expect_equal(pl$plateau_mean, vapply(nb, function(j) mean(x$results$sharpe[j]), 0), tolerance = 1e-14)
})

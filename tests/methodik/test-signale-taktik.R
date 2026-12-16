# test-signale-taktik.R
# Sharpe-Tests in entarteten Fällen, max_sharpe ohne Überrendite, Verzögerung der Signale, Zielvolatilität für das Depot,
# Canary-Anlagen ohne Score und Rebalancing-Auslöser (seit 1.7.0). Sollwerte aus Handrechnung, geschlossener Lösung und
# Tabellenwerten (Herleitung je Test), ohne Blick in den Code.
testthat::local_edition(3)

meldungen <- function(expr) {
  m <- character(0); w <- character(0)
  r <- withCallingHandlers(expr,
                           message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") },
                           warning = function(e) { w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning") })
  list(r = r, m = m, w = w)
}

set.seed(5309)
x <- rnorm(260, 4e-4, 0.01)

test_that("sharpe_test: proportionale Reihen geben p = 1 mit Hinweis, negatives Vielfaches nicht", {
  # y = c x mit c > 0: Mittel und Standardabweichung skalieren mit c, die Sharpe Ratio mu / sigma bleibt gleich; die
  # Differenz ist 0 und der Test entartet (Standardfehler 0) -> p = 1 wie bei identischen Reihen.
  for (cc in c(2, 0.5, 0.37, 7.3)) {
    a <- meldungen(sharpe_test(x, cc * x, frequency = "day"))
    expect_equal(unname(a$r[c("difference", "se", "z", "p_value")]), c(0, 0, 0, 1))
    expect_equal(unname(a$r["sharpe_x"]), unname(a$r["sharpe_y"]), tolerance = 1e-14)
    expect_length(grep("proportional", a$m), 1L)
  }
  # identische Reihen: p = 1 ohne Hinweis (wie bisher)
  b <- meldungen(sharpe_test(x, x, frequency = "day"))
  expect_equal(unname(b$r["p_value"]), 1); expect_length(b$m, 0L)
  # c < 0: Sharpe Ratio y = -Sharpe Ratio x, Differenz 2 SR_x, ein gewöhnlicher Test
  d <- meldungen(sharpe_test(x, -2 * x, frequency = "day"))
  expect_equal(unname(d$r["difference"]), 2 * unname(d$r["sharpe_x"]), tolerance = 1e-12)
  expect_true(d$r["p_value"] < 1 && d$r["se"] > 0); expect_length(d$m, 0L)
})

test_that("sharpe_test: Ergebnis unabhaengig von der Masseinheit der Renditen, auch mit kernel = qs und prewhiten", {
  # Sharpe Ratios, ihre Differenz, Standardfehler, z, p und Intervall haengen nicht von der Einheit ab (Anteil, Prozent, ...).
  # Seit 1.7.1 gilt das auch fuer die automatische QS-Bandbreite und das Prewhitening (Bootstrap-Standard). Zweierpotenzen
  # skalieren ohne Rundung; Soll relativ 1e-9. Streuung 1 je Periode, damit auch 2^-30 ueber der Schwelle 1e-10 liegt.
  set.seed(77); e <- matrix(rnorm(500), 250)
  a <- 0.1 + e[, 1]; b <- 0.1 + 0.5 * e[, 1] + sqrt(0.75) * e[, 2]
  ver <- list(list(), list(prewhiten = TRUE), list(kernel = "qs"), list(kernel = "qs", prewhiten = TRUE),
              list(method = "bootstrap", B = 99L, seed = 1))
  f <- c("sharpe_x", "sharpe_y", "difference", "se", "z", "p_value", "ci_low", "ci_high")
  for (v in ver) {
    st <- function(x, y) unname(do.call(sharpe_test, c(list(x, y, ppy = 52), v))[f])
    r1 <- st(a, b)
    for (cc in 2^c(-30, -6, 6, 20)) expect_equal(st(cc * a, cc * b), r1, tolerance = 1e-9)
    expect_equal(st(2^-6 * a, b), r1, tolerance = 1e-9)
    expect_equal(st(a, 0.01 * b), r1, tolerance = 1e-9)
  }
})

test_that("sharpe_deflated mit einer Spalte: Ersatzvarianz 1/(T - 1) mit Warnung, var_sr ohne Warnung", {
  # Bailey & López de Prado (2014): SR_0 = sqrt(V[SR]) E[max von N Standardnormalen]. Tabellenwerte des Erwartungswerts
  # des Maximums (Harter 1961): N = 100 -> 2,50759, N = 10 -> 1,53875. Ohne Datum ist ppy = 252 (frequency "day").
  # Ersatz: V = 1 / (T - 1) je Periode, T = 260 -> var_sr p. a. = 252 / 259, sr0 p. a. = sqrt(252 / 259) 2,50759.
  R <- matrix(x, ncol = 1)
  a <- meldungen(sharpe_deflated(R, frequency = "day", n_trials = 100))
  expect_equal(a$r$var_sr, 252 / 259, tolerance = 1e-12)
  expect_equal(a$r$sr0, sqrt(252 / 259) * 2.50759, tolerance = 2e-6)
  expect_length(grep("Ersatzwert 1/\\(T - 1\\).*T = 260", a$w), 1L)
  # DSR = PSR zum Vergleichswert sr0 (Definition der Hilfe), PSR bleibt die Wahrscheinlichkeit SR > 0
  expect_equal(a$r$dsr, sharpe_probabilistic(x, benchmark = a$r$sr0, ppy = 252), tolerance = 1e-12)
  expect_equal(a$r$psr, sharpe_probabilistic(x, benchmark = 0, ppy = 252), tolerance = 1e-12)
  expect_true(a$r$dsr < a$r$psr)
  # eigener Wert: var_sr = 0,04 p. a., N = 10 -> sr0 = 0,2 * 1,53875 = 0,30775
  b <- meldungen(sharpe_deflated(R, frequency = "day", n_trials = 10, var_sr = 0.04))
  expect_equal(b$r$sr0, 0.2 * 1.53875, tolerance = 2e-6); expect_equal(b$r$var_sr, 0.04)
  expect_length(b$w, 0L)
  # ein Versuch: erwartetes Maximum 0, DSR = PSR, keine Warnung (wie bisher)
  d <- meldungen(sharpe_deflated(R, frequency = "day"))
  expect_equal(d$r$sr0, 0); expect_equal(d$r$dsr, d$r$psr); expect_length(d$w, 0L)
  expect_error(sharpe_deflated(R, frequency = "day", var_sr = -1), "var_sr")
})

test_that("sharpe_deflated: Standard zählt die Spalten, N_eff nur auf Wunsch mit Hinweis experimentell", {
  # 6 Spalten mit gemeinsamer Komponente (mittlere Korrelation etwa 0,5): Standard n_trials = Spaltenzahl N; mit
  # effective = TRUE n_trials = n_eff = rho + (1 - rho) N < N und der Hinweis einmal je Sitzung; mit n_trials kein Hinweis.
  set.seed(77); f <- rnorm(300, 0, 0.01); R <- sapply(1:6, function(k) f + rnorm(300, 1e-4 * k, 0.01))
  SimLev:::.sl_experimentell_neu()
  alt <- Sys.getenv("SIMLEV_EXPERIMENTAL", unset = NA)
  on.exit({ if (is.na(alt)) Sys.unsetenv("SIMLEV_EXPERIMENTAL") else Sys.setenv(SIMLEV_EXPERIMENTAL = alt)
            SimLev:::.sl_experimentell_neu() }, add = TRUE)
  Sys.unsetenv("SIMLEV_EXPERIMENTAL")
  a <- meldungen(sharpe_deflated(R, frequency = "day"))
  expect_identical(a$r$n_trials, 6L); expect_length(a$m, 0L)
  expect_identical(a$r, sharpe_deflated(R, frequency = "day", effective = FALSE))
  b <- meldungen(sharpe_deflated(R, frequency = "day", effective = TRUE))
  expect_equal(b$r$n_trials, b$r$rho + (1 - b$r$rho) * 6, tolerance = 1e-14)
  expect_lt(b$r$n_trials, 6); expect_lt(b$r$sr0, a$r$sr0)
  expect_length(grep("sharpe_deflated\\(effective\\) ist experimentell", b$m), 1L)
  expect_length(meldungen(sharpe_deflated(R, frequency = "day", effective = TRUE))$m, 0L)
  SimLev:::.sl_experimentell_neu()
  expect_length(meldungen(sharpe_deflated(R, frequency = "day", effective = TRUE, n_trials = 4))$m, 0L)
  Sys.setenv(SIMLEV_EXPERIMENTAL = "0")
  expect_length(meldungen(sharpe_deflated(R, frequency = "day", effective = TRUE))$m, 0L)
})

test_that("max_sharpe ohne Überrendite: Minimum-Varianz-Portfolio mit Warnung; sonst das Optimum wie bisher", {
  # Zwei unkorrelierte Anlagen: Muster u = (1, -1, 1, -1) und v = (1, 1, -1, -1) haben Mittel 0 und Kreuzprodukt 0.
  # x = 2e-4 + 0,01 u, y = 1e-4 + 0,02 v: Varianzen 1e-4 und 4e-4 (Verhältnis 1 : 4), Kovarianz 0.
  # Minimum-Varianz: w_1 = s2^2 / (s1^2 + s2^2) = 4 / 5 = 0,8, w_2 = 0,2.
  # Maximale Sharpe Ratio mit risk_free = 0: w proportional zu Sigma^-1 mu, also mu_i / s_i^2 = 2 und 0,25 ->
  # w_1 = 2 / 2,25 = 8 / 9.
  u <- rep(c(1, -1, 1, -1), 26); v <- rep(c(1, 1, -1, -1), 26)
  R <- cbind(a = 2e-4 + 0.01 * u, b = 1e-4 + 0.02 * v)
  o <- meldungen(portfolio_optimize(R, method = "max_sharpe", risk_free = 50))
  expect_equal(unname(o$r$weights), c(0.8, 0.2), tolerance = 1e-8)
  expect_length(grep("kein zulässiges Portfolio.*Minimum-Varianz", o$w), 1L)
  p <- meldungen(portfolio_optimize(R, method = "max_sharpe", risk_free = 0))
  expect_equal(unname(p$r$weights), c(8 / 9, 1 / 9), tolerance = 1e-8)
  expect_length(grep("Minimum-Varianz", p$w), 0L)
})

test_that("Signale: lag = 0 gibt einen Hinweis, die Zahlen bleiben; lag = 1 ohne Hinweis", {
  k <- 100 * cumprod(1 + rnorm(400, 3e-4, 0.01))
  a <- meldungen(signal_sma(k, 50)); b <- meldungen(signal_sma(k, 50, lag = 0)); c1 <- meldungen(signal_sma(k, 50, lag = 1))
  expect_length(grep("lag = 0", a$m), 1L); expect_length(grep("lag = 0", b$m), 1L); expect_length(c1$m, 0L)
  expect_identical(a$r, b$r)
  expect_identical(c1$r$buy, c(FALSE, a$r$buy[-400]))
  for (f in list(function(l) signal_ema(k, 30, lag = l), function(l) signal_momentum(k, 60, lag = l),
                 function(l) signal_drawdown(k, lag = l), function(l) signal_threshold(k, buy = 110, sell = 90, lag = l)))
    expect_length(grep("lag = 0", meldungen(f(0))$m), 1L)
})

test_that("Zielvolatilität: scope = \"portfolio\" trifft das Ziel im Depot, der Standard bleibt", {
  # 60 % Risikoanlage, 40 % Geld: Standard skaliert den Risikoteil 0,6 mit dem Anteil e = min(1, Ziel / vol), das Depot
  # hält 0,6 e; mit scope = "portfolio" hält es e (Risikoteil auf Summe 1), die Depotvolatilität e vol = Ziel.
  n <- 4 * 365
  d <- data.frame(date = seq(as.Date("2015-01-01"), by = "day", length.out = n))
  d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.012)); d$geld <- 100 * cumprod(rep(1 + 0.01 / 365, n))
  a <- meldungen(tactical_target_volatility(d, c(aktien = 0.6, geld = 0.4), safe = "geld", target = 8))
  b <- meldungen(tactical_target_volatility(d, c(aktien = 0.6, geld = 0.4), safe = "geld", target = 8, scope = "portfolio"))
  e <- attr(a$r, "exposure")
  expect_length(grep("sichere Anlage 'geld'", a$m), 1L); expect_length(grep("sichere Anlage", b$m), 0L)
  expect_equal(a$r$aktien, 0.6 * e, tolerance = 1e-14)
  expect_equal(b$r$aktien, e, tolerance = 1e-14); expect_equal(b$r$geld, 1 - e, tolerance = 1e-14)
  vol <- attr(b$r, "volatility"); i <- which(e > 0 & e < 1 & diff(c(0, e)) != 0)
  expect_true(length(i) > 10)
  expect_equal(b$r$aktien[i] * vol[i], rep(0.08, length(i)), tolerance = 1e-12)
  # ohne sichere Anlage in weights: beide Wege gleich, kein Hinweis
  s <- meldungen(tactical_target_volatility(d, c(aktien = 1), safe = "geld", target = 8))
  t <- meldungen(tactical_target_volatility(d, c(aktien = 1), safe = "geld", target = 8, scope = "portfolio"))
  expect_identical(s$r, t$r); expect_length(s$m, 0L)
})

test_that("tactical_rotation: Canary ohne Score warnt mit Zahl der Termine, Canary ohne Kurs ist ein Fehler", {
  # Tagesdaten ab 2015-01-01, Rückblick 1 Monat: der erste Termin mit Score der Anlagen ist 2015-02-28 (Rückblick
  # 2015-01-28). Die Canary hat Kurse erst ab 2015-07-01; ihr Score fehlt an den Monatsenden Februar bis Juli
  # (Rückblick Juli -> 2015-06-30 ohne Kurs): 6 Termine, der erste 2015-02-28.
  n <- 3 * 365
  d <- data.frame(date = seq(as.Date("2015-01-01"), by = "day", length.out = n))
  d$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)); d$geld <- 100 * cumprod(rep(1 + 0.01 / 365, n))
  d$can <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)); d$can[d$date < as.Date("2015-07-01")] <- NA
  a <- meldungen(tactical_rotation(d, "aktien", safe = "geld", canary = "can", lookbacks = 1))
  expect_length(grep("an 6 von [0-9]+ Terminen.*erster solcher Termin 2015-02-28", a$w), 1L)
  d$leer <- NA_real_
  expect_error(tactical_rotation(d, "aktien", safe = "geld", canary = "leer"), "Canary-Spalte\\(n\\) 'leer' ohne Kurs")
})

test_that("rebalance_trigger: Wiedereinstieg löst aus, gemeinsame Referenz bei or, äußere Spalten gelten", {
  tr <- function(...) rebalance_trigger(...)$rebal_trigger
  # rel_leverage, Schwelle 10 %: 1, 1, 0 (|0/1 - 1| = 1 > 0,1: Tag 3), 0, 0, 1,5 (erster Wert != 0 nach 0: Tag 6)
  expect_identical(tr(data.frame(target_leverage = c(1, 1, 0, 0, 0, 1.5)), "rel_leverage", threshold = 10),
                   c(FALSE, FALSE, TRUE, FALSE, FALSE, TRUE))
  # Reihe beginnt mit 0: der erste Wert != 0 (Tag 3) löst aus; danach |1,05/1 - 1| = 0,05 nicht
  expect_identical(tr(data.frame(target_leverage = c(0, 0, 1, 1.05)), "rel_leverage", threshold = 10),
                   c(FALSE, FALSE, TRUE, FALSE))
  # vol_band, Schwelle 20 %: 0,1, 0,1, 0 (Tag 3), 0, 0,12 (Tag 5), 0,13 (|0,13/0,12 - 1| = 0,083 nicht)
  expect_identical(tr(data.frame(sigma_ewma = c(0.1, 0.1, 0, 0, 0.12, 0.13)), "vol_band", threshold = 20),
                   c(FALSE, FALSE, TRUE, FALSE, TRUE, FALSE))
  # combined "or" aus abs_leverage 6,25 und 25 auf h = 1, 1,07, 1,14, 1,2, 1,3, 1,31 mit äußerem lev_col = "h":
  # Referenz 1; 1,07 (+0,07 > 0,0625: Tag 2, beide Referenzen 1,07); 1,14 (Tag 3); 1,2 (+0,06 nicht); 1,3 (+0,16: Tag
  # 5); 1,31 nicht. Der Teil 25 löst mit gemeinsamer Referenz nie zusätzlich aus.
  h <- data.frame(h = c(1, 1.07, 1.14, 1.2, 1.3, 1.31))
  expect_identical(tr(h, "combined", lev_col = "h", triggers = list(list(type = "abs_leverage", threshold = 6.25),
                                                                     list(type = "abs_leverage", threshold = 25))),
                   c(FALSE, TRUE, TRUE, FALSE, TRUE, FALSE))
  # eigene Spalte im Teil gilt vor der äußeren
  h$g <- c(1, 1, 1, 1, 1, 2)
  expect_identical(tr(h, "combined", lev_col = "h", triggers = list(list(type = "abs_leverage", threshold = 50, lev_col = "g"))),
                   c(FALSE, FALSE, FALSE, FALSE, FALSE, TRUE))
})

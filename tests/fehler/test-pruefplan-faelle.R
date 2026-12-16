# test-pruefplan-faelle.R
# Fälle für Einheiten, die am Stand ohne eigenen Test blieben (Prüfplan, Klasse ungeprüft); je Fall ein Sollwert, der
# unabhängig von SimLev belegt ist (geschlossene Form, Kalenderrechnung oder Gegenrechnung), in R, Python
# (test_pruefplan_faelle.py) und Julia (pruefplan_faelle.jl) gleich.
testthat::local_edition(3)

local({
test_that("Betafunktion mit kleinem Formparameter: geschlossene Form", {
  # I_x(a, 1) = x^a und I_x(1, b) = 1 - (1 - x)^b; Kern: Reihe für kleinen Parameter (ibeta_small, lgamma_shift), nur
  # über den Prüfzugang erreichbar (die t-Verteilung bräuchte df <= 0,002). Sollwerte mit decimal auf 60 Stellen am
  # exakten Gleitkommawert der Eingabe.
  oben <- rbind(c(0.1, 1e-4, 0.00023023200184341366), c(0.3, 1e-8, 1.2039727970781835e-08),
                c(0.5, 5e-4, 0.0003465135405906454), c(0.25, 1e-3, 0.001385333898971076))
  for (i in seq_len(nrow(oben)))
    expect_lt(abs(.sl_pbeta(oben[i, 1], oben[i, 2], 1, lower.tail = FALSE) / oben[i, 3] - 1), 1e-12)
  unten <- rbind(c(0.5, 1e-4, 6.931231584642809e-05), c(0.7, 1e-8, 1.2039727970781833e-08),
                 c(0.9, 5e-4, 0.0011506300634948506))
  for (i in seq_len(nrow(unten)))
    expect_lt(abs(.sl_pbeta(unten[i, 1], 1, unten[i, 2]) / unten[i, 3] - 1), 1e-12)
})

test_that("Parameterbereich mit ganzzahligen Grenzen: Raster und Typ wie seq()", {
  # .ps_levels über den Kern (sl_ps_levels, seq_rint, rmod): param_range legt n als integer ab; seq(lower, upper,
  # length.out = n) ist dann für ganzzahlig getypte Grenzen integer, wenn lower %% (n - 1) == upper %% (n - 1)
  # (R 4.3, base::seq.default); Sollwert base::seq mit length.out = 4L
  expect_identical(.ps_levels(param_range(10L, 40L, n = 4)), seq(10L, 40L, length.out = 4L))
  expect_identical(.ps_levels(param_range(10L, 41L, n = 4)), seq(10L, 41L, length.out = 4L))
  expect_true(is.integer(seq(10L, 40L, length.out = 4L)) && is.double(seq(10L, 41L, length.out = 4L)))
  n <- 300
  d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n),
                  A = 100 * cumprod(1 + 3e-4 + 0.01 * sin(1.3 * seq_len(n))))
  st <- create_strategy(A = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell"))
  ps <- suppressMessages(suppressWarnings(param_search(d, function(p) list(strategy = st, signal = function(df) signal_sma(df$A, p$n)),
                                                       param_space(n = param_range(10L, 40L, n = 4)), cores = 1)))
  expect_identical(ps$results$n, c(10L, 20L, 30L, 40L))
})

test_that("Regime-Bootstrap mit Fenster in Kalendertagen: lückenlose Tage wie Zeilen", {
  # vol_unit = "days" liest die Tage aus data$date (.boot_days, .span_days); ohne Lücken ist ein Fenster von 20
  # Kalendertagen ein Fenster von 20 Zeilen: Pfade gleich vol_unit = "rows" (Gegenrechnung)
  n <- 400
  d <- data.frame(date = seq.Date(as.Date("2019-01-01"), by = "day", length.out = n),
                  A = 100 * cumprod(1 + 2e-4 + 0.01 * sin(0.7 * seq_len(n)) * (1 + (seq_len(n) > 200))))
  cfg <- bootstrap_config(c(a = "A"), input = "prices")
  lauf <- function(u) suppressMessages(bootstrap(d, cfg, "regime", n = 3, path_length = 100,
                                                 params = list(vol_window = 20, vol_unit = u), seed = 3, cores = 1,
                                                 progress = FALSE))
  expect_identical(lauf("days")$paths, lauf("rows")$paths)
})

test_that("Bedingungen mit Datum: Formate %a %A %b %j %y %OS und Datumsdifferenz", {
  # regime_subset mit R-Ausdrücken (Zeichenketten aus format() von R selbst); Sollwert: Zeilenzahl aus der
  # Kalenderrechnung (2020 ist ein Schaltjahr: der 29.02. ist Tag 60, ab ihm 366 - 59 Zeilen des Jahres)
  n <- 366
  dt <- seq.Date(as.Date("2020-01-01"), by = "day", length.out = n)
  d <- data.frame(date = dt, x = seq_len(n), s1 = format(dt, "%a %d %b %y"), s2 = format(dt, "%A %j %Y"),
                  s3 = paste0(format(dt, "%Y-%m-%d"), " 12:30:07.25"), stringsAsFactors = FALSE)
  old <- Sys.getlocale("LC_TIME"); on.exit(Sys.setlocale("LC_TIME", old), add = TRUE); Sys.setlocale("LC_TIME", "C")
  d$s1 <- format(dt, "%a %d %b %y"); d$s2 <- format(dt, "%A %j %Y")
  expect_equal(nrow(regime_subset(d, 'as.Date(s1, format = "%a %d %b %y") == date')), n)
  expect_equal(nrow(regime_subset(d, 'as.Date(s2, format = "%A %j %Y") == date')), n)
  expect_equal(nrow(regime_subset(d, 'as.Date(s3, format = "%Y-%m-%d %H:%M:%OS") == date')), n)
  expect_equal(nrow(regime_subset(d, 'date - as.Date("2020-01-01") >= 59')), n - 59)
})
test_that("Druck von Parameterbereich, Verwahrkosten und Konfiguration: Text nach der Bauregel", {
  # Sollwerte von Hand aus den Bausteinen (print.SimLevParamRange: Bereich [lower, upper], Raster n Punkte;
  # Verwahrkosten: Betrag EUR je Jahr mit Stichtag); summary einer Konfiguration druckt wie print
  expect_identical(capture.output(print(param_range(10, 40, n = 4))),
                   "SimLev-Parameterbereich: Bereich [10, 40], Raster 4 Punkte")
  expect_identical(.blk_custody_text(30), "30 EUR je Jahr (am 31.12., im ersten und im letzten Jahr anteilig)")
  a <- asset_config("etf", "bnh")
  expect_identical(capture.output(summary(a)), capture.output(print(a)))
})
})

# test-ausgabe-dashboard.R
# Dashboard und Druckausgaben (seit 1.7.0): Fenster der rollierenden Renditen waehlbar (Standard ein Jahr), Linien je
# Vorzeichen mit Uebergang an der Nulllinie, fehlender bzw. unendlicher Endwert, Ausschnitt der Zielplanung,
# Hebeltabellen (eigene Kennzahlen, Linie nach Richtung, Pruefung von metric), Schwelle der Gewichtssumme, Druck der
# Strategie, des Steuerteils, der Bootstrap-Studie, der Detailanalyse und des Tarifs.
# Sollwerte aus geschlossener Loesung, Handrechnung, Gesetz oder der Eingabe selbst (Herleitung je Test), ohne Blick in
# den Code.
testthat::local_edition(3)

rollierend <- function(x, n, w, nout) .Call(SimLev:::C_dsh_rolling, as.numeric(x), n, w, nout)

test_that("rollierende Renditen: Fenster in Jahren, Standard ein Jahr", {
  # Geschlossene Loesung: Wert 100 * 1.1^(t / 365.25) an t = 0, ..., n - 1 Kalendertagen. Das Fenster umfasst
  # round(365.25 * w) Kalendertage (w = 1: 365, w = 0.5: round(182.625) = 183, w = 2: round(730.5) = 730); die
  # Rendite ueber D Tage ist 1.1^(D / 365.25), annualisiert mit 365.25 / D also genau 10 %. Erste Rendite in der
  # Zeile D + 1 (D Tage nach dem Start), Zahl der Werte n - D.
  n <- 1200; t <- 0:(n - 1); v <- 100 * 1.1^(t / 365.25)
  r <- v[-1] / v[-n] - 1
  for (w in c(1, 0.5, 2)) {
    D <- c("1" = 365, "0.5" = 183, "2" = 730)[[as.character(w)]]
    o <- rollierend(c(r, t), n, w, n + 5)
    expect_identical(o[1:3], c(D, D + 1, n - D))
    expect_equal(o[5 + seq_len(n - D)], rep(10, n - D), tolerance = 1e-10)
  }
  # Titel: 1 Jahr, 6 Monate (0.5 Jahre), 110 Tage (0.3 Jahre = 3.6 Monate, round(109.575) = 110)
  expect_identical(rollierend(c(r, t), n, 1, n + 5)[4:5], c(1, 2))
  expect_identical(rollierend(c(r, t), n, 0.5, n + 5)[4:5], c(6, 1))
  expect_identical(rollierend(c(r, t), n, 0.3, n + 5)[4:5], c(110, 0))
  expect_identical(SimLev:::.dash_roll_titel(6, 1), "Rollierende 6-Monats-Renditen (annualisiert)")
  # zu kurzer Zeitraum: keine Werte (Feld "Zu wenige Daten")
  expect_identical(rollierend(c(r[1:99], t[1:100]), 100, 1, 105)[3], 0)
})

test_that("Linien je Vorzeichen mit Punkt auf der Nulllinie", {
  # Handrechnung: x = 0, 1, 2 mit Werten 2, -2, 1. Nulldurchgaenge linear: 0 + 1 * 2 / (2 + 2) = 0.5 und
  # 1 + 1 * (-2) / (-2 - 1) = 5/3. Linie >= 0: 2, 0, NaN, 0, 1; Linie < 0: NaN, 0, -2, 0, NaN.
  o <- .Call(SimLev:::C_dsh_sign_lines, as.numeric(c(0, 1, 2, 2, -2, 1)), 3, 1 + 3 * 5)
  expect_identical(o[1], 5)
  expect_equal(o[2:6], c(0, 0.5, 1, 5 / 3, 2), tolerance = 1e-15)
  expect_identical(is.na(o[7:16]), c(FALSE, FALSE, TRUE, FALSE, FALSE, TRUE, FALSE, FALSE, FALSE, TRUE))
  expect_identical(o[c(7, 8, 10, 11, 13, 14, 15)], c(2, 0, 0, 1, 0, -2, 0))
})

test_that("Dashboard: Endwert fehlend oder unendlich wird gezeichnet", {
  # Antwort (einheitlich zeichnen): fehlend "NA", unendlich "Inf Mio." bzw. "-Inf Mio." statt Abbruch
  o <- .Call(SimLev:::C_dsh_amount, as.numeric(c(NA, Inf, -Inf)), 1, 12)
  expect_identical(o[10:12], c(1, 2, 2))
  set.seed(3); n <- 400
  d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n), A = 100 * cumprod(1 + rnorm(n, 0, 0.01)))
  res <- suppressMessages(simulation(d, create_strategy(A = asset_config(share = 1))))
  grDevices::pdf(NULL); on.exit(grDevices::dev.off())
  for (z in c(NA, Inf)) { r2 <- res; r2$worth[n] <- z; expect_no_error(plot(r2)) }
  expect_no_error(plot(res, rolling_window = 0.5))
  expect_error(plot(res, rolling_window = 0), "rolling_window")
})

test_that("Zielplanung: Ausschnitt mit Startwert, auch bei Ziel 0", {
  # Hilfe: von min(goal / 20, start_value / 2) bis max(3 goal, 2 start_value); bei goal = 0 von start_value / 20 bis
  # 3 start_value. Gitter 1, 2, 5, 10, ..., 1e6: Ziel 1000, Start 10000 -> 50 ... 20000; Ziel 0, Start 100 -> 5 ... 300
  g <- c(1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000, 1e5, 1e6)
  expect_identical(g[SimLev:::.goal_keep(g, 1000, 10000)], c(50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000))
  expect_identical(g[SimLev:::.goal_keep(g, 0, 100)], c(5, 10, 20, 50, 100, 200))
})

test_that("Hebeltabelle: eigene Kennzahlen, Linie nach Richtung, metric geprueft", {
  # Richtung laut Hilfe: groesser ist besser (cagr) -> Maximum, Risikokennzahl (max_drawdown) -> Minimum, ohne Richtung
  # (skewness) keine Linie; Werte 0.1, 0.3, 0.2 bzw. 0.1, 0.05, 0.2: beste Zeile jeweils 2
  expect_identical(SimLev:::.sens_best_line(c(0.1, 0.3, 0.2), "cagr"), c(2L, 0L))
  expect_identical(SimLev:::.sens_best_line(c(0.1, 0.05, 0.2), "max_drawdown"), c(2L, 1L))
  expect_identical(SimLev:::.sens_best_line(c(0.1, 0.05, 0.2), "skewness"), c(0L, 0L))
  set.seed(5); n <- 500
  d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n), A = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)))
  s <- suppressMessages(sensitivity_leverage(d, index = "A", leverages = c(1, 2), cores = 1,
                                             metrics = function(r) c(cagr = r$cagr, eigen = 1 / 3)))
  p <- capture.output(print(s))
  expect_true(any(grepl("eigen", p)) && any(grepl("0.3333", p, fixed = TRUE)))   # 1/3 mit vier gueltigen Stellen
  expect_error(plot(s, metric = "zz"), "keine Spalte des Ergebnisses; möglich: cagr, eigen")
  # optimaler Hebel aus den vorhandenen Zeilen: nach Auswahl einer Zeile ist es deren Hebel
  s1 <- s[2, ]
  expect_true(any(grepl(sprintf("Optimaler Hebel: CAGR %.2f", 2), capture.output(print(s1)), fixed = TRUE)))
})

test_that("Gewichtssumme: eine Schwelle mit simulation() und Summe im Hinweis", {
  # Gesetz: summary weist genau dann auf eine Summe ungleich 100 % hin, wenn simulation() abbricht (|Summe - 1| > 1e-6)
  set.seed(1); n <- 60
  d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n), A = 100 + 0:59, B = 100)
  st1 <- create_strategy(A = asset_config(share = 0.500002), B = asset_config(share = 0.5))
  st2 <- create_strategy(A = asset_config(share = 0.5000005), B = asset_config(share = 0.5))
  expect_true(any(grepl("Anteile summieren sich auf 1.000002", capture.output(summary(st1)), fixed = TRUE)))
  expect_error(suppressMessages(simulation(d, st1)), "1.000002")
  expect_false(any(grepl("Hinweis", capture.output(summary(st2)))))
  expect_no_error(suppressMessages(simulation(d, st2)))
  # Anteile mit einer Nachkommastelle (12.5 % statt 12 %); Teilfreistellung nur beim Regime Investmentfonds
  expect_true(any(grepl("Anteil: 12.5%", capture.output(print(create_strategy(A = asset_config(share = 0.125),
                                                                               B = asset_config(share = 0.875)))), fixed = TRUE)))
  expect_false(any(grepl("Teilfrei", capture.output(print(asset_config("etf", tax_regime = "capital_gains"))))))
  expect_true(any(grepl("Teilfrei", capture.output(print(asset_config("etc", tax_regime = "investment_fund"))))))
})

test_that("Steuerteil im Druck, sobald mit tax_profile() gerechnet wurde", {
  # Eingabe: Kurs steigt nicht (keine Gewinne), also 0 EUR Steuern; mit tax_profile() erscheint der Steuerteil
  n <- 400
  d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n), A = 100)
  st <- create_strategy(A = asset_config(share = 1))
  r1 <- suppressMessages(simulation(d, st, tax = tax_profile(base_rate = 0)))
  r0 <- suppressMessages(simulation(d, st))
  expect_true(any(grepl("Gezahlte Steuern: 0.00 EUR", capture.output(print(r1)), fixed = TRUE)))
  expect_false(any(grepl("Steuern", capture.output(print(r0)))))
  expect_true(any(grepl("Gezahlte Steuern 0.00 EUR", capture.output(print(summary(r1))), fixed = TRUE)))
  expect_identical(summary(r1)$tax_profile, TRUE)
})

test_that("Detailanalyse: Zeitraum je Reihe, Beschriftungen", {
  # Eingabe: Reihe x ueber 400 Tage, y ab Tag 101 -> zwei Zeitraeume (je Reihe eine Zeile)
  set.seed(2); n <- 400
  d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n), A = 100 * cumprod(1 + rnorm(n, 0, 0.01)))
  p <- capture.output(print(result_analysis(list(x = d, y = d[101:n, ]))))
  expect_true(any(grepl("x: 2020-01-01 bis 2021-02-03", p, fixed = TRUE)))
  expect_true(any(grepl("y: 2020-04-10 bis 2021-02-03", p, fixed = TRUE)))
  # Hoch bis Hoch gegen Tage unter dem Hoch: Kurse 100, 101, 99, 98, 102 (Tage 1-5): unter dem Hoch die Tage 3 und 4
  # (2 Tage), vom Hoch (Tag 2) bis zum neuen Hoch (Tag 5) 3 Tage
  dd <- data.frame(date = as.Date("2024-01-01") + 0:4, A = c(100, 101, 99, 98, 102))
  r <- suppressMessages(simulation(dd, create_strategy(A = asset_config(share = 1))))
  expect_identical(r$statistics$longest_drawdown, 2L)
  expect_identical(result_analysis(r)$metrics["longest_drawdown_days", 1], 3)
})

test_that("Bootstrap-Studie: Pfadlaenge in Zeilen mit Vorlauf, Momente mit vier Stellen", {
  set.seed(1); n <- 400
  d <- data.frame(date = seq.Date(as.Date("2018-01-01"), by = "day", length.out = n), A = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)))
  b <- suppressMessages(bootstrap_study(d, bootstrap_config(c(A = "A"), input = "prices"), n = 2,
                                        strategies = list(s = create_strategy(A = asset_config(share = 1))),
                                        path_length = 120, burn_in = 20, seed = 1, cores = 1, progress = FALSE))
  p <- capture.output(print(summary(b, metrics = c("mean", "sd"))))
  expect_true(any(grepl("Pfadlänge: 120 Zeilen (davon 20 Vorlauf)", p, fixed = TRUE)))
  m <- summary(b, metrics = "mean")$distribution$mean
  expect_true(any(grepl(trimws(sprintf("%9.4g", m)), p, fixed = TRUE)))
})

test_that("Tarif: Koeffizienten mit allen Stellen, Geltung nur mit ASCII-Leerraum", {
  # Eingabe: a = 883.745 (drei Nachkommastellen), c = 989.0625 (vier), a = 228.74 (zwei) bleibt "228,74";
  # Kommentarzeile "#<U+00A0>Geltung: X" ist keine Geltung (nur Leerzeichen und Tabulator)
  tf <- tempfile(fileext = ".csv"); on.exit(unlink(tf))
  writeLines(c("# Geltung: X", "art,ab,bezug,teiler,a,b,c", "zone,0,0,1,0,0,0", "zone,7665,7664,10000,883.745,1500,0",
               "zone,12740,12739,10000,228.74,2397,989.0625", "zone,52152,0,1,0,0.42,-7914", "soli,972,,,5.5,20,"), tf)
  tt <- tax_tariff(tf)
  p <- capture.output(print(tt))
  expect_true(is.na(tt$geltung))
  expect_true(any(grepl("(883,745 · y + 1 500) · y", p, fixed = TRUE)))
  expect_true(any(grepl("(228,74 · z + 2 397) · z + 989,0625", p, fixed = TRUE)))
})

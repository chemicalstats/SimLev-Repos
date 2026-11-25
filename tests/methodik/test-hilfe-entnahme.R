# test-hilfe-entnahme.R
# Hilfe-Punkte mit Wirkung auf Meldungen und Druck (seit 1.6.7): ratchet_threshold = 0 abgelehnt, Hinweise der PWR
# bei negativem Wert und bei Ueberlauf, Zusatz der SWR-Zeile bei timing = "end" bzw. unterjaehrigen Perioden.
# Sollwerte aus Handrechnung (Formel der Hilfe von withdrawal_perfect_rate), ohne Blick in den Code.
testthat::local_edition(3)

test_that("withdrawal_rule: ratchet_threshold muss groesser 0 sein", {
  # Hilfe: "Faktor > 0"; 0 ist damit keine zulaessige Eingabe, 1e-9 schon.
  expect_error(withdrawal_rule("ratchet", ratchet_threshold = 0), "ratchet_threshold")
  expect_error(withdrawal_rule("ratchet", ratchet_threshold = -1), "ratchet_threshold")
  expect_silent(withdrawal_rule("ratchet", ratchet_threshold = 1e-9))
  expect_silent(withdrawal_rule("ratchet", ratchet_threshold = 1.5))
})

test_that("withdrawal_perfect_rate: negative PWR mit Hinweis", {
  # Handrechnung nach der Formel der Hilfe: PWR = (prod(r) - legacy) / sum_i prod_{j >= i} r_j * 100.
  # r = (1.05, 0, 1.05, 1.05, 1.05), legacy 0.5: prod = 0; Summanden 0, 0, 1.05^3, 1.05^2, 1.05 = 3.310125;
  # PWR = -0.5 / 3.310125 * 100 = -15.10517...
  R <- matrix(c(1.05, 0, 1.05, 1.05, 1.05), 5)
  soll <- -0.5 / (1.05^3 + 1.05^2 + 1.05) * 100
  expect_message(p <- withdrawal_perfect_rate(R, legacy = 0.5), "1 Pfad\\(e\\) mit negativer PWR")
  expect_equal(unname(p), soll, tolerance = 1e-12)
  # legacy = 0: PWR nie negativ, kein Hinweis; das letzte Jahr hat keinen Einfluss (Depot zu dessen Beginn leer):
  # r_5 = 1.05 bzw. 7 ergibt dieselbe PWR = prod(r_1..4) / (1 + sum_{i<5} prod_{i<=j<5} r_j) * 100
  R2 <- matrix(c(1.05, 1.02, 0.97, 1.04, 1.05, 1.05, 1.02, 0.97, 1.04, 7), 5)
  expect_silent(p2 <- withdrawal_perfect_rate(R2))
  expect_equal(p2[1], p2[2], tolerance = 1e-12)
  r <- c(1.05, 1.02, 0.97, 1.04)
  soll2 <- prod(r) / (1 + sum(vapply(1:4, function(i) prod(r[i:4]), 0))) * 100
  expect_equal(p2[1], soll2, tolerance = 1e-12)
})

test_that("withdrawal_perfect_rate: Ueberlauf ergibt NA mit Hinweis", {
  # Produkt 1e200^3 ist nicht als double darstellbar (> 1.8e308), Zaehler und Nenner unendlich: NA
  R <- cbind(rep(1e200, 3), c(1.05, 1.05, 1.05))
  expect_message(p <- withdrawal_perfect_rate(R), "1 Pfad\\(e\\) ohne PWR \\(NA\\)")
  expect_true(is.na(p[1]))
  expect_equal(p[2], 1.05^3 / (1.05^3 + 1.05^2 + 1.05) * 100, tolerance = 1e-12)
})

test_that("Druck der Entnahme: SWR-Zeile mit Zusatz bei timing = end", {
  set.seed(1)
  R <- matrix(exp(rnorm(20 * 30, 0.04, 0.1)), 20)
  zeile <- function(ws) grep("SWR", utils::capture.output(print(ws)), value = TRUE)
  a <- withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1e6, inflation = 2)
  b <- suppressWarnings(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1e6, inflation = 2,
                                              timing = "end"))
  expect_false(any(grepl("jährlich, Jahresbeginn", zeile(a))))
  expect_true(any(grepl("(jährlich, Jahresbeginn)", zeile(b), fixed = TRUE)))
  expect_identical(summary(b)$timing, "end")
  expect_identical(summary(a)$frequency, "year")
})

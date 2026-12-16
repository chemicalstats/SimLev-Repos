# test-meldungen-sprachen.R
# Meldungen, Sprachgleichheit und R-Nachbildung (seit 1.7.0): unsortierte Tabellen werden ueberall mit Hinweis sortiert
# (Ergebnis je Zeile in der Folge der Eingabe), series_check meldet 0 Zeilen, eine Regel fuer Datumstexte und
# Datum-Uhrzeit, Abbruch und Warnung bei unmoeglichen bzw. wirkungslosen Angaben, res$trades, var(use) in Regeltexten.
# Sollwerte aus Handrechnung, R-Hilfe oder der Eingabe selbst (Herleitung je Test), ohne Blick in den Code.
testthat::local_edition(3)

meldungen <- function(expr) {
  m <- character(0); w <- character(0)
  r <- withCallingHandlers(expr,
                           message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") },
                           warning = function(e) { w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning") })
  list(r = r, m = m, w = w)
}
set.seed(11)
n <- 300
d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = n),
                A = 100 * cumprod(1 + rnorm(n, 0, 0.01)), B = 100 * cumprod(1 + rnorm(n, 0, 0.005)))
o <- c(2L, 1L, n, 3:(n - 1L))                       # dieselbe Tabelle, Zeilen vertauscht
u <- d[o, ]

test_that("unsortierte Tabelle: Hinweis, Rechnung wie sortiert, Ergebnis je Zeile in der Folge der Eingabe", {
  # Sollwert: das Ergebnis auf der sortierten Tabelle, in der Zeilenfolge von u (Zeile i von u ist Zeile o[i] von d)
  s1 <- suppressMessages(signal_sma(d, 20, column = "A", lag = 1)); s2 <- meldungen(signal_sma(u, 20, column = "A", lag = 1))
  expect_true(any(grepl("nicht nach 'date' sortiert", s2$m)))
  expect_identical(s2$r$buy, s1$buy[o]); expect_identical(s2$r$sell, s1$sell[o])
  i1 <- indicator_ma(d, 20, columns = "A"); i2 <- suppressMessages(indicator_ma(u, 20, columns = "A"))
  expect_identical(i2$A, i1$A[o]); expect_identical(i2$date, u$date)
  expect_identical(attr(i2, "filled"), attr(i1, "filled")[o, , drop = FALSE])
  expect_identical(suppressMessages(momentum_score(u, c("A", "B"), lookbacks = 1)), momentum_score(d, c("A", "B"), lookbacks = 1)[o, ])
  expect_identical(suppressMessages(series_leverage(u, "A", 2)), series_leverage(d, "A", 2)[o])
  expect_identical(suppressMessages(series_trading_days(u, "A")), series_trading_days(d, "A")[o])
  d$y <- 3; u$y <- 3
  b1 <- index_bond(d, "y"); b2 <- suppressMessages(index_bond(u, "y"))   # Index mit Attributen duration, convexity
  expect_identical(as.vector(b2), as.vector(b1)[o])
  expect_identical(attr(b2, "duration"), attr(b1, "duration")[o])
  # Gewichte der Taktik (Zeitreihe mit Datum) in Datumsfolge wie simulation()
  w1 <- tactical_glidepath(d, c(A = 1, B = 0), c(A = 0, B = 1)); w2 <- suppressMessages(tactical_glidepath(u, c(A = 1, B = 0), c(A = 0, B = 1)))
  expect_identical(w2, w1)
  # NA im Datum bleibt ein Fehler
  v <- u; v$date[5] <- NA
  expect_error(signal_sma(v, 20, column = "A", lag = 1), "darf kein NA")
})

test_that("series_check: 0 Zeilen als Fund keine Daten", {
  r <- series_check(d[0, ])
  expect_identical(r$issues$type, "keine Daten (0 Zeilen)")
  expect_true(is.na(r$issues$date))
})

test_that("Datumstexte nach einer Regel, Datum-Uhrzeit als Kalendertag der eigenen Zeitzone", {
  gp <- function(st) tactical_glidepath(d, c(A = 1, B = 0), c(A = 0, B = 1), start = st)
  expect_error(gp("2020-01-011"), "start muss ein einzelnes Datum")      # Anhang hinter dem Tag
  expect_error(gp("05-01-2020"), "start muss ein einzelnes Datum")       # Jahr nicht vorn
  expect_identical(gp("2020/01/05"), gp(as.Date("2020-01-05")))         # JJJJ/MM/TT gueltig
  expect_identical(gp(as.POSIXct("2020-01-05 00:30", tz = "Europe/Berlin")), gp(as.Date("2020-01-05")))
  expect_error(simulation(d, list(A = list(share = 0.5, asset_class = "etf", trading = "bnh"),
                                  B = list(share = 0.5, asset_class = "etf", trading = "bnh", start = "2020-02-011"))),
               "start muss ein einzelnes Datum")
  # Sparplan am 29. jedes Monats ab 01.03.2024 00:00 Berliner Zeit (= 29.02.2024 23:00 UTC): erste Zahlung am 29.03.
  # (Kalendertag der eigenen Zeitzone ist der 01.03.; bis 1.6.6 galt der UTC-Tag 29.02. mit Zahlung am 29.02.)
  dd <- data.frame(date = seq.Date(as.Date("2024-02-01"), as.Date("2024-06-30"), by = "day"))
  dd$A <- 100 + seq_len(nrow(dd)) / 10
  r <- suppressMessages(simulation(dd, create_strategy(A = asset_config()), 1000,
                                   dca = dca_plan(100, 1, days = 29, start = as.POSIXct("2024-03-01 00:00", tz = "Europe/Berlin"))))
  expect_identical(dd$date[which(diff(r$invested) > 0) + 1L], as.Date(c("2024-03-29", "2024-04-29", "2024-05-29", "2024-06-29")))
})

test_that("Datenreihen mit Tagen vor dem 01.01.0001 abgelehnt wie Einzeldaten", {
  # Der Kalender kennt kein Jahr 0 (Python datetime.date beginnt am 01.01.0001, Tag -719162 seit 1970); Einzeldaten davor
  # lehnen alle Sprachen ab. Sollwert: derselbe Text der Tabelle eingabe (datum) mit der ersten Zeile davor; der
  # 01.01.0001 selbst gilt.
  m <- function(w, z) sprintf("%s: Zeile %d muss ein einzelnes Datum sein (Date oder \"JJJJ-MM-TT\").", w, z)
  dv <- data.frame(date = as.Date(-719162) + c(1, -1, 2, 3), A = c(1, 2, 3, 4))
  st <- create_strategy(A = asset_config(share = 1))
  expect_error(suppressMessages(simulation(dv, st)), m("simulation: date", 2), fixed = TRUE)
  expect_error(series_check(dv), m("series_check: date", 2), fixed = TRUE)
  dt <- data.frame(date = c("0001-01-02", "0000-12-31"), A = c(1, 2))   # als Text
  expect_error(suppressMessages(simulation(dt, st)), m("simulation: date", 2), fixed = TRUE)
  expect_identical(unclass(.to_date(as.Date(-719162), "x")), -719162)
  expect_error(.to_date("0000-06-01", "x", strict = FALSE), m("x", 1), fixed = TRUE)
})

test_that("as.Date in Regeltexten: %s und %z in UTC", {
  # 86399 s nach 1970-01-01 00:00 UTC = 23:59:59 UTC am 01.01.1970; "2020-01-01 20:00 -0200" = 22:00 UTC am 01.01.2020
  alt <- Sys.getenv("TZ", unset = NA); Sys.setenv(TZ = "Asia/Tokyo")
  on.exit(if (is.na(alt)) Sys.unsetenv("TZ") else Sys.setenv(TZ = alt), add = TRUE)
  w <- function(e) tactical_rules(d, list(list(when = e, weights = c(A = 1))), c(B = 1))$A[1]
  expect_identical(w('A > 0 & as.Date("86399", format = "%s") == as.Date("1970-01-01")'), 1)
  expect_identical(w('A > 0 & as.Date("2020-01-01 20:00 -0200", tryFormats = "%Y-%m-%d %H:%M %z") == as.Date("2020-01-01")'), 1)
  expect_identical(Sys.getenv("TZ"), "Asia/Tokyo")
})

test_that("Abbruch und Warnung: spread, wirkungslose Angaben, wrap, Laufzeit, compare", {
  # Verkaufskurs = Kurs * (1 - spread / 200): ab spread = 200 null oder negativ
  expect_error(asset_config(spread = 200), "kleiner als 200")
  expect_error(simulation(d, list(A = list(share = 1, asset_class = "etf", trading = "bnh", spread = 250))), "kleiner als 200")
  expect_length(meldungen(asset_config(spread = 20))$w, 0L)
  expect_match(meldungen(asset_config(spread = 20.5))$w, "über 20")
  expect_match(meldungen(asset_config(signal_buy = "kauf"))$w, "keine Wirkung")
  expect_match(meldungen(asset_config("etf", deliverable = TRUE))$w, "keine Wirkung")
  expect_length(meldungen(asset_config("etc", deliverable = TRUE))$w, 0L)
  # 121 Monatsenden = 120 Monatsrenditen: Kohorte von 10 Jahren (120 Monate) passt, 11 Jahre (132) nicht
  dm <- data.frame(date = seq.Date(as.Date("2000-01-01"), by = "month", length.out = 121) + 27,
                   value = 100 * 1.005^(0:120))
  expect_identical(dim(withdrawal_cohorts(dm, years = 10, wrap = TRUE)$returns), c(10L, 120L))
  expect_error(withdrawal_cohorts(dm, years = 11, wrap = TRUE), "132 Monate.*120 Monatsrenditen")
  # 24 Monatsrenditen, years = 3 (36 Monate): Warnung, gerechnet mit 24 Perioden wie bisher
  x <- matrix(1.004, 24, 3)
  r <- meldungen(withdrawal_simulation(x, years = 3, frequency = "month", inflation = 2))
  expect_match(r$w, "36 Perioden.*24 Perioden")
  expect_identical(r$r$years, 2)
  res <- suppressMessages(simulation(d, create_strategy(A = asset_config())))
  r2 <- suppressMessages(simulation(transform(d, date = date + 1), create_strategy(A = asset_config())))
  expect_error(plot(res, compare = r2), "anderes Datum am Tag 1: 2020-01-02 statt 2020-01-01")
})

test_that("res$trades: Lots, Verkaeufe und Steuern aus dem Kern", {
  # Einmalanlage 10000 EUR ohne Kosten in A, Sparplan 100 EUR am Monatsersten (der erste Tag ist der 01.01.): ein Lot
  # mit count = (10000 + 100) / A[1] zum Kurs A[1], danach je Monatserster ein Lot mit 100 / Kurs
  res <- suppressMessages(simulation(d, create_strategy(A = asset_config()), 10000, dca = dca_plan(100, 1, days = 1)))
  tr <- res$trades
  expect_identical(names(tr), "A"); expect_false("trades" %in% names(res))
  b <- tr$A$buys
  expect_identical(b[[1]]$date, d$date[1]); expect_equal(b[[1]]$count, 10100 / d$A[1], tolerance = 1e-14)
  k <- which(format(d$date, "%d") == "01")[-1]
  expect_identical(vapply(b[-1], function(z) as.numeric(z$date), 0), as.numeric(d$date[k]))
  expect_equal(vapply(b[-1], `[[`, 0, "count"), 100 / d$A[k], tolerance = 1e-14)
  expect_length(tr$A$sells, 0L)
  expect_identical(res$worth, .subset2(res, "worth"))
})

test_that("var(x, use = ...) in Regeltexten wie R", {
  # x = c(1, NA, 3): everything NA (ein Wert fehlt); all.obs Fehler (fehlende Beobachtung); complete.obs,
  # na.or.complete und pairwise.complete.obs ohne NA: var(c(1, 3)) = ((1 - 2)^2 + (3 - 2)^2) / (2 - 1) = 2 (R-Hilfe ?var).
  # Nur NA: complete.obs Fehler, na.or.complete und pairwise NA. Teilnamen wie pmatch ("c" = complete.obs).
  x <- c(1, NA, 3); z <- c(NA_real_, NA_real_)
  w <- function(e) tactical_rules(d, list(list(when = paste("A > 0 &", e), weights = c(A = 1))), c(B = 1))$A[1]
  expect_identical(w('is.na(var(x, use = "everything"))'), 1)
  expect_error(w('var(x, use = "all.obs") == 2'), "missing observations in cov/cor")
  for (us in c("complete.obs", "na.or.complete", "pairwise.complete.obs", "c", "n", "p"))
    expect_identical(w(sprintf('var(x, use = "%s") == 2', us)), 1)
  expect_error(w('var(z, use = "complete.obs") > 0'), "no complete element pairs")
  expect_identical(w('is.na(var(z, use = "na.or.complete")) & is.na(var(z, use = "pairwise.complete.obs"))'), 1)
  expect_error(w('var(x, use = "zz") > 0'), "invalid 'use' argument")
  expect_identical(w('var(x, na.rm = TRUE) == 2'), 1)
})

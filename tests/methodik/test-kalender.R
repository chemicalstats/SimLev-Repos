# test-kalender.R
# Kalender und Datenmodell gegen Handrechnungen: Zeilen ohne Kurs in einer Tabelle (NA heißt kein Handel), Rollen je
# Spalte (series_roles, series_align(roles =)), Erkennung von Kalendertagsdaten und Jahr/Monat aus der Tageszahl; seit
# dem zweiten Teil Fenster und lag auf Stufenreihen in Kalendertagen, Verzug von Makroreihen, Kalendertabellen ohne
# filled in simulation() und Signal- bzw. Ereignisspalten.
# Prüfungen als Tabellen tabelle("<Thema>", wert(…), ident(…), bed(…), pruef(…)) (helper-tabelle.R).
testthat::local_edition(3)

sl <- asNamespace("SimLev")
tage6 <- as.Date(c("2024-01-02", "2024-01-03", "2024-01-04", "2024-01-05", "2024-01-08", "2024-01-09"))   # Di bis Di, ohne Sonntag

test_that("Zeile ohne Kurs in einer Tabelle ist kein Handelstag (Werte, Masken, Signale, Hinweis)", {
  d <- data.frame(date = tage6, A = c(1, 2, NA, 4, 5, 6), B = c(2, 1, 3, 5, NA, 4))
  # Handelstage von A: Zeilen 1, 2, 4, 5, 6 mit den Kursen 1, 2, 4, 5, 6; Zeile 3 erhält den Vorwert.
  # sma(2): (1+2)/2 = 1,5; (2+4)/2 = 3; (4+5)/2 = 4,5; (5+6)/2 = 5,5.
  # ema(2) mit a = 2/3, Start = Mittel der ersten zwei: 3/2; 2/3·4 + 1/3·3/2 = 19/6; 2/3·5 + 1/3·19/6 = 79/18;
  # 2/3·6 + 1/3·79/18 = 295/54.
  sma <- suppressMessages(indicator_ma(d, columns = "A", n = 2))
  ema <- suppressMessages(indicator_ma(d, columns = "A", n = 2, method = "ema"))
  tabelle("Tabelle mit NA: Indikatoren über die Handelstage der Spalte",
    ident(sma$A, c(NA, 1.5, 1.5, 3, 4.5, 5.5), quelle = "Handrechnung (Herleitung im Test)"),
    wert(ema$A, c(NA, 3/2, 3/2, 19/6, 79/18, 295/54), tol = 1e-14, quelle = "Handrechnung (Herleitung im Test)"),
    ident(unname(attr(sma, "filled")[, "A"]), c(FALSE, FALSE, TRUE, FALSE, FALSE, FALSE),
          quelle = "Hilfe indicator_ma (Attribut filled = keine Handelstage)"))
  # Korrelation: gemeinsame Handelstage von A und B sind die Zeilen 1, 2, 4, 6 (A fehlt in 3, B in 5).
  # n = 3: Zeile 4 aus A = (1, 2, 4), B = (2, 1, 5): Kreuzsumme 48/9, Quadratsummen 42/9 und 78/9, r = 48/sqrt(3276);
  # Zeile 6 aus A = (2, 4, 6), B = (1, 5, 4): Kreuzsumme 6, Quadratsummen 8 und 78/9, r = 18/sqrt(624).
  kor <- suppressMessages(indicator_correlation(d, columns = "A", y = "B", n = 3))
  tabelle("Tabelle mit NA: Korrelation über die gemeinsamen Handelstage",
    wert(kor$A, c(NA, NA, NA, 48 / sqrt(3276), 48 / sqrt(3276), 18 / sqrt(624)), tol = 1e-14,
         quelle = "Handrechnung (Herleitung im Test)"))
  # Maske: alle drei Modi nehmen Zeile 3 aus; signal_sma: Kurs über dem Mittel an allen Handelstagen ab Zeile 2
  # (2 > 1,5; 4 > 3; 5 > 4,5; 6 > 5,5), Zeile 3 übernimmt den Vortag
  tabelle("Tabelle mit NA: Handelstage und Signale",
    ident(suppressMessages(series_trading_days(d, "A")), c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE),
          quelle = "Antwort zu KAL-2 (NA heißt kein Handel)"),
    ident(suppressMessages(series_trading_days(d, "A", trading_days = "all")), c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE),
          quelle = "Antwort zu KAL-2 (NA heißt kein Handel)"),
    ident(suppressMessages(signal_sma(data = d, column = "A", n = 2))$buy, c(FALSE, TRUE, TRUE, TRUE, TRUE, TRUE),
          quelle = "Hilfe signals (Kauf, solange der Kurs über dem Mittel liegt; übrige Zeilen: Signal des Vortags)"),
    pruef(expect_message(indicator_ma(d, columns = "A", n = 2),
                         "indicator_ma: Spalte 'A': 1 Zeilen ohne Kurs (NA) zählen nicht als Handelstage", fixed = TRUE),
          quelle = "Antwort zu KAL-2 (Hinweis mit Spalte und Zahl)"),
    pruef(expect_message(signal_sma(data = d, column = "A", n = 2),
                         "signal_sma: Spalte 'A': 1 Zeilen ohne Kurs (NA)", fixed = TRUE),
          quelle = "Antwort zu KAL-2 (Hinweis mit Spalte und Zahl)"))
  # führende Zeile ohne Kurs: kein Handelstag, aber keine Lücke (nicht gezählt)
  d0 <- d; d0$A[1] <- NA
  tabelle("Tabelle mit NA: führende Zeilen",
    ident(suppressMessages(series_trading_days(d0, "A")), c(FALSE, TRUE, FALSE, TRUE, TRUE, TRUE),
          quelle = "Antwort zu KAL-2 (NA heißt kein Handel)"),
    pruef(expect_message(series_trading_days(d0, "A"), "Spalte 'A': 1 Zeilen ohne Kurs", fixed = TRUE),
          quelle = "Handrechnung (Herleitung im Test: Zeile 3 nach dem ersten Kurs, Zeile 1 davor)"))
  # unverändert: Vektor (NA beendet einen Abschnitt) und Inf in einer Tabelle (Handelstag mit nicht endlichem Wert)
  di <- d; di$A[3] <- Inf
  tabelle("Vektor und Inf wie bisher",
    ident(indicator_ma(c(1, 2, NA, 4, 5, 6), n = 2), c(NA, 1.5, NA, NA, 4.5, 5.5),
          quelle = "Hilfe indicator_ma (Fehlende Werte: Vektor)"),
    ident(suppressMessages(indicator_ma(di, columns = "A", n = 2))$A, c(NA, 1.5, NA, NA, 4.5, 5.5),
          quelle = "Hilfe indicator_ma (Fehlende Werte: Inf in einer Tabelle beendet einen Abschnitt)"))
})

test_that("Rollen je Spalte: series_roles und series_align(roles =)", {
  d <- data.frame(date = as.Date("2024-01-01") + 0:3, spx = 100 + 0:3, zins = c(3.5, 3.5, 3.75, 3.75))
  leer <- stats::setNames(character(0), character(0))
  r <- series_roles(d, c(zins = "stufe"))
  r2 <- series_roles(r, c(spx = "kurs"))
  tabelle("Rollen lesen und setzen",
    ident(series_roles(d), leer, quelle = "Hilfe series_roles (ohne Rolle leer)"),
    ident(series_roles(r), c(zins = "stufe"), quelle = "Hilfe series_roles"),
    ident(series_roles(r2), c(spx = "kurs", zins = "stufe"), quelle = "Hilfe series_roles (Reihenfolge der Spalten)"),
    ident(series_roles(series_roles(r2, c(zins = NA))), c(spx = "kurs"), quelle = "Hilfe series_roles (NA entfernt)"),
    ident(series_roles(r2[2:3, ]), c(spx = "kurs", zins = "stufe"), quelle = "Hilfe series_roles (Zeilenauswahl)"),
    ident(series_roles(r2[, c("date", "zins")]), c(zins = "stufe"),
          quelle = "Hilfe series_roles (Spaltenauswahl behält die Rollen wie pandas)"),
    ident(series_roles(subset(r2, spx > 100, select = c(date, spx))), c(spx = "kurs"),
          quelle = "Hilfe series_roles (subset() behält die Rollen)"),
    ident(series_roles(merge(r2, d[c("date", "spx")], by = "date")), leer,
          quelle = "Hilfe series_roles (merge() verliert die Rollen in allen Sprachen)"),
    ident(r2$zins, d$zins, quelle = "Hilfe series_roles (Werte unverändert)"),
    pruef(expect_error(series_roles(d, c(x = "stufe")),
                       "series_roles: roles nennt Spalte(n) 'x', die es nicht gibt (date hat keine Rolle).", fixed = TRUE),
          quelle = "Hilfe series_roles"),
    pruef(expect_error(series_roles(d, c(date = "kurs")), "roles nennt Spalte(n) 'date'", fixed = TRUE),
          quelle = "Hilfe series_roles"),
    pruef(expect_error(series_roles(d, c(zins = "zins")), "roles muss ein nach Spalten benannter Vektor", fixed = TRUE),
          quelle = "Hilfe series_roles (Rollen kurs, stufe, ereignis)"),
    pruef(expect_error(series_roles(d, "stufe"), "roles muss ein nach Spalten benannter Vektor", fixed = TRUE),
          quelle = "Hilfe series_roles (benannt)"),
    pruef(expect_error(series_roles(d, c(zins = "stufe", zins = "kurs")), "roles darf keine doppelten Namen",
                       fixed = TRUE), quelle = "Hilfe series_roles"))
  a <- data.frame(date = as.Date("2024-01-01") + 0:9, value = 100 + 0:9)
  z <- data.frame(date = as.Date("2024-01-01") + c(0, 5), value = c(3.5, 3.75))
  ohne <- series_align(spx = a, zins = z)
  mit <- series_align(spx = a, zins = z, roles = c(zins = "stufe"))
  tabelle("series_align mit roles",
    ident(attr(mit, "roles"), c(zins = "stufe"), quelle = "Hilfe series_align (roles)"),
    bed(is.null(attr(ohne, "roles")), quelle = "Hilfe series_align (ohne Angabe kein Attribut)"),
    ident(mit$spx, ohne$spx, quelle = "Hilfe series_align (roles ändert die Werte nicht)"),
    ident(mit$zins, ohne$zins, quelle = "Hilfe series_align (roles ändert die Werte nicht)"),
    ident(attr(mit, "filled"), attr(ohne, "filled"), quelle = "Hilfe series_align (roles ändert die Werte nicht)"),
    pruef(expect_error(series_align(spx = a, zins = z, roles = c(eu = "kurs")), "roles nennt Spalte(n) 'eu'",
                       fixed = TRUE), quelle = "Hilfe series_align (roles)"))
  # Hinweis auf eine ruhige Reihe: Kalendertagsdaten (Sonntag 07.01.2024 bis 06.03.2024) eines Zinses mit zwei
  # Änderungen: 42 von 43 Werktagen ohne Änderung (mehr als 5 %) -> Hinweis mit series_roles(); mit Rolle "kurs" der
  # allgemeine Hinweis zu unveränderten Werktagen, mit Rolle "stufe" kein Hinweis (alle Kalendertage zählen)
  zt <- data.frame(date = as.Date("2024-01-07") + 0:59, zins = rep(c(3.5, 3.75, 4), each = 20))
  tabelle("Hinweis auf series_roles nur ohne Rolle",
    pruef(expect_message(indicator_ma(zt, columns = "zins", n = 5), "mit series_roles() als Rolle \"stufe\" angeben",
                         fixed = TRUE), quelle = "Antwort zu KAL-1 (ohne Angabe wie heute plus Hinweis)"),
    pruef(expect_message(indicator_ma(series_roles(zt, c(zins = "kurs")), columns = "zins", n = 5),
                         "42 Werktage mit unverändertem Kurs (vermutlich Feiertage)", fixed = TRUE),
          quelle = "Hilfe indicator_ma (Hinweis auf eine ruhige Reihe nur ohne Rolle)"),
    pruef(expect_no_message(indicator_ma(series_roles(zt, c(zins = "stufe")), columns = "zins", n = 5)),
          quelle = "Antwort zu KAL-7 (Rolle stufe: Kalendertage, keine Hinweise zu Handelstagen)"),
    pruef(expect_message(signal_sma(data = zt, column = "zins", n = 5), "series_roles()", fixed = TRUE),
          quelle = "Antwort zu KAL-1 (ohne Angabe wie heute plus Hinweis)"),
    pruef(expect_no_message(signal_sma(data = series_roles(zt, c(zins = "stufe")), column = "zins", n = 5, lag = 1)),
          quelle = "Hilfe signals (Hinweis auf eine ruhige Reihe nur ohne Rolle)"))
})

test_that("Kalender: Jahr und Monat aus der Tageszahl, Sonntag in der ersten Zeile, ppy bei Spanne 0", {
  # 2024-02-29 (Schalttag), 1970-01-01 (Tag 0), 1969-12-31 (Tag -1)
  ym <- sl$.date_ym(as.Date(c("2024-02-29", "1970-01-01", "1969-12-31")))
  # Sonntag 07.01.2024 nur in der ersten Zeile, dann Mo bis Sa; Kurs am Mi (Zeile 4) und am Sa (Zeile 7) unverändert
  w <- data.frame(date = as.Date("2024-01-07") + 0:6, A = c(10, 11, 12, 12, 13, 14, 14))
  tabelle("Kalender",
    ident(ym, list(y = c(2024L, 1970L, 1969L), m = c(2L, 1L, 12L)), quelle = "Gregorianischer Kalender"),
    ident(suppressMessages(series_trading_days(w, "A")), c(TRUE, TRUE, TRUE, FALSE, TRUE, TRUE, FALSE),
          quelle = "Hilfe indicator_ma (Kalendertagsdaten: mindestens eine Zeile auf einem Sonntag)"),
    bed(is.na(sl$.ind_mask(c(1, 2, 3), day = c(5, 5, 5), mode = "all")$ppy),
        quelle = "Sonderfallliste 4.7 (ppy bei Spanne 0 nicht bestimmbar: NA, nicht Inf)"),
    wert(sl$.ind_mask(c(1, 2, 3), day = c(0, 365.25, 730.5), mode = "all")$ppy, 1,
         quelle = "ppy = (N - 1) / Spanne in Jahren = 2 / 2"))
})

# ---------------------------------------------------------------------------------------------------------------------
# Zweiter Teil: Stufenreihen in Kalendertagen, Verzug von Makroreihen, Kalendertabellen ohne filled, Signalspalten
# ---------------------------------------------------------------------------------------------------------------------

# Zins 2 % bis 31.01.2024, 3,5 % ab Do 01.02., 1 % ab Fr 01.03. (Kalendertage 01.01. bis 31.03.2024)
q1 <- seq.Date(as.Date("2024-01-01"), as.Date("2024-03-31"), by = "day")
zins_q1 <- ifelse(q1 < as.Date("2024-02-01"), 2, ifelse(q1 < as.Date("2024-03-01"), 3.5, 1))
werktag_q1 <- !format(q1, "%u") %in% c("6", "7")

test_that("Rolle stufe: Fenster und lag in Kalendertagen, gleich für jede Tabellenform", {
  dk <- series_roles(data.frame(date = q1, zins = zins_q1), c(zins = "stufe"))
  dh <- dk[werktag_q1, ]                                   # nur Mo bis Fr, die Rolle bleibt
  erst <- function(v, d) format(d$date[which(v)[1L]])
  # signal_threshold(buy = 3, sell = 1.5, lag = 3): Kaufbedingung ab 01.02., Verkaufsbedingung ab 01.03.; drei
  # Kalendertage später: Kauf ab So 04.02. (Handelstagstabelle: erste Zeile ab dem 04.02. ist Mo 05.02.), Verkauf ab
  # Mo 04.03.
  a <- signal_threshold(dk, column = "zins", buy = 3, sell = 1.5, lag = 3)
  b <- signal_threshold(dh, column = "zins", buy = 3, sell = 1.5, lag = 3)
  # SMA über 10 Kalendertage: am Do 01.02. 23.01. bis 01.02. = 9 x 2 + 1 x 3,5 -> 2,15; am Mo 05.02. 27.01. bis 05.02.
  # = 5 x 2 + 5 x 3,5 -> 2,75 (auch in der Handelstagstabelle, die Wochenenden zählen mit)
  m1 <- indicator_ma(dk, columns = "zins", n = 10)
  m2 <- indicator_ma(dh, columns = "zins", n = 10)
  # Lücke (NA) am Mo 05.02. in der Handelstagstabelle: der Vorwert gilt weiter (Stufe), SMA unverändert 2,75
  dl <- dh; dl$zins[dl$date == as.Date("2024-02-05")] <- NA
  m3 <- indicator_ma(dl, columns = "zins", n = 10)
  tabelle("Stufenreihe: lag und Fenster in Kalendertagen",
    ident(c(erst(a$buy, dk), erst(a$sell, dk)), c("2024-02-04", "2024-03-04"),
          quelle = "Antwort zu KAL-7 (lag auf Rolle stufe in Kalendertagen); Handrechnung im Test"),
    ident(c(erst(b$buy, dh), erst(b$sell, dh)), c("2024-02-05", "2024-03-04"),
          quelle = "Antwort zu KAL-7; Handrechnung im Test"),
    ident(list(a$buy[werktag_q1], a$sell[werktag_q1]), list(b$buy, b$sell),
          quelle = "Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)"),
    wert(m1$zins[q1 %in% as.Date(c("2024-02-01", "2024-02-05"))], c(2.15, 2.75), tol = 1e-14,
         quelle = "Antwort zu KAL-7 (Fenster auf Rolle stufe in Kalendertagen); Handrechnung im Test"),
    ident(m2$zins, m1$zins[werktag_q1], quelle = "Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)"),
    wert(m3$zins[m3$date == as.Date("2024-02-05")], 2.75, tol = 1e-14,
         quelle = "Hilfe series_roles (Stufe: Wert gilt bis zum nächsten); Handrechnung im Test"),
    ident(series_trading_days(dh, "zins"), rep(TRUE, nrow(dh)), quelle = "Hilfe series_trading_days (Rolle stufe)"))
  # lag in Handelstagen einer Anlage (lag_column): spx handelt Mo bis Fr (Wochenenden unverändert, Kalendertabelle
  # ohne filled). Kaufbedingung ab Do 01.02.; drei Handelstage von spx später (Fr 02.02., Mo 05.02., Di 06.02.): 06.02.
  d3 <- series_roles(data.frame(date = q1, zins = zins_q1, spx = 100 + cumsum(werktag_q1)), c(zins = "stufe"))
  cc <- signal_threshold(d3, column = "zins", buy = 3, sell = 1.5, lag = 3, lag_column = "spx")
  tabelle("lag in Handelstagen einer Anlage",
    ident(erst(cc$buy, d3), "2024-02-06", quelle = "Antwort zu KAL-7 (lag auf eine Anlage in deren Handelstagen)"),
    pruef(expect_error(signal_threshold(zins_q1, buy = 3, sell = 1.5, lag_column = "spx"),
                       "signal_threshold: lag_column braucht eine Tabelle", fixed = TRUE),
          quelle = "Hilfe signal_threshold (lag_column nur mit Tabelle)"))
})

test_that("Makroreihen: Standardverzug ein Monat, Veröffentlichungsdatum", {
  cpi <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "month", length.out = 6), value = 100 + 0:5)
  cpi$release <- seq.Date(as.Date("2020-02-14"), by = "month", length.out = 6)    # jeweils der 14. des Folgemonats
  dd <- seq.Date(as.Date("2020-01-01"), as.Date("2020-06-30"), by = "day")
  an <- function(v, tage) v[match(as.Date(tage), dd)]
  v0 <- suppressMessages(series_align_macro(dd, cpi))
  # ohne lag: Januarwert (100) ab 01.02., Februarwert (101) ab 01.03.; mit release: ab 14.02. bzw. 14.03.
  v1 <- series_align_macro(dd, cpi, release = "release")
  tabelle("series_align_macro: Verzug",
    ident(an(v0, c("2020-01-31", "2020-02-01", "2020-02-29", "2020-03-01")), c(NA, 100, 100, 101),
          quelle = "Antwort zu KAL-6 (ohne Angabe ein Monat Verzug); Handrechnung im Test"),
    ident(v0, series_align_macro(dd, cpi, lag = 1, lag_unit = "month"), quelle = "Antwort zu KAL-6"),
    ident(an(v1, c("2020-02-13", "2020-02-14", "2020-03-13", "2020-03-14")), c(NA, 100, 100, 101),
          quelle = "Antwort zu KAL-6 (Veröffentlichungsdatum as-of); Handrechnung im Test"),
    pruef(expect_message(series_align_macro(dd, cpi), "ohne lag gilt ein Wert erst einen Kalendermonat", fixed = TRUE),
          quelle = "Antwort zu KAL-6 (Standard mit Hinweis)"),
    pruef(expect_no_message(series_align_macro(dd, cpi, lag = 0)), quelle = "Hilfe series_align_macro (lag angegeben)"),
    pruef(expect_error(series_align_macro(dd, cpi, release = "release", lag = 1), "release und lag nicht zusammen",
                       fixed = TRUE), quelle = "Hilfe series_align_macro (release)"),
    pruef(expect_error(series_align_macro(dd, cpi, release = "value"), "release muss eine Spalte von macro",
                       fixed = TRUE), quelle = "Hilfe series_align_macro (release)"))
})

test_that("simulation(): Kalendertabelle ohne filled, Signal- und Ereignisspalten", {
  # 01.01. bis 15.01.2024 (Mo bis Mo). A ändert sich an jedem Werktag, B nicht am Mi 03.01.; Fr 12.01. ändern sich
  # beide nicht (Feiertag). Ohne filled zählen nach der Regel auto Sa/So (06., 07., 13., 14.) und Fr 12.01. nicht als
  # Handelstage (5 Tage), Mi 03.01. schon (A hat einen neuen Kurs).
  tg <- seq.Date(as.Date("2024-01-01"), by = "day", length.out = 15)
  A <- c(100, 101, 102, 103, 104, 104, 104, 105, 106, 107, 108, 108, 108, 108, 109)
  B <- c(50, 51, 51, 52, 53, 53, 53, 54, 55, 56, 57, 57, 57, 57, 58)
  d <- data.frame(date = tg, A = A, B = B)
  st <- create_strategy(A = asset_config("etf", "bnh", share = 0.5), B = asset_config("etf", "bnh", share = 0.5))
  frei <- format(tg, "%d") %in% c("06", "07", "12", "13", "14")
  r1 <- NULL
  m <- testthat::capture_messages(r1 <- simulation(d, st))
  r2 <- suppressMessages(simulation(d[!frei, ], st))
  tabelle("Kalendertabelle ohne filled",
    ident(as.logical(r1$filled), frei, quelle = "Antwort zu KAL-4 (Regel auto wie die Indikatoren); Handrechnung im Test"),
    bed(any(grepl("5 Tage, an denen keine Anlage einen neuen Kurs hat", m, fixed = TRUE)),
        quelle = "Antwort zu KAL-4 (Hinweis auf series_align())"),
    ident(r1$statistics, r2$statistics, quelle = "Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)"),
    ident(r1$worth, r2$worth, quelle = "Bündelplan B1, Abnahme (gleiches Ergebnis für jede Tabellenform)"))
  # Signalspalten: Handelstagsdaten (Mo bis Fr, Wochenenden füllt simulation()); Kauf als 0/1 mit NA am Anfang
  # (NA, NA, 1, 0, ...): kein Signal an den NA-Zeilen, also erster Kauf am Mi 03.01. (bis 1.6.6 wurde der erste Wert
  # rückwärts eingesetzt: Kauf am 01.01.)
  h <- d[!frei, ]
  h$kauf <- c(NA, NA, 1, rep(0, 7)); h$verk <- 0
  hl <- h; hl$kauf <- c(FALSE, FALSE, TRUE, rep(FALSE, 7)); hl$verk <- FALSE
  ss <- create_strategy(A = asset_config("etf", "signal", signal_buy = "kauf", signal_sell = "verk"))
  m <- testthat::capture_messages(o1 <- capture.output(s1 <- simulation(h[c("date", "A", "kauf", "verk")], ss,
                                                                            details = TRUE)))
  o2 <- capture.output(s2 <- simulation(hl[c("date", "A", "kauf", "verk")], ss, details = TRUE))
  # Kalendertabelle mit NA in einer logischen Signalspalte: bis 1.6.6 roher Abbruch, jetzt kein Signal mit Hinweis
  kl <- data.frame(date = tg, A = A, kauf = c(FALSE, FALSE, NA, TRUE, rep(FALSE, 11)), verk = FALSE)
  kf <- kl; kf$kauf[3] <- FALSE
  m2 <- testthat::capture_messages(s3 <- simulation(kl, ss))
  s4 <- suppressMessages(simulation(kf, ss))
  tabelle("Signalspalten: NA heißt kein Signal, 0/1 wie logisch",
    bed(any(grepl("Kauf .* am 2024-01-03", o1)) && !any(grepl("am 2024-01-01", o1[grepl("Kauf", o1)])),
        quelle = "Antwort zu KAL-5 (nie rückwärts füllen); Handrechnung im Test"),
    bed(any(grepl("Spalte 'kauf': 2 Zeilen ohne Wert (NA) gelten als kein Signal (erste am 2024-01-01)", m, fixed = TRUE)),
        quelle = "Antwort zu KAL-5 (Hinweis mit Spalte, Zahl und erstem Datum)"),
    ident(s1$worth, s2$worth, quelle = "Antwort zu KAL-5 (0/1 wie logisch)"),
    ident(s3$worth, s4$worth, quelle = "Antwort zu KAL-5 (NA = kein Signal)"),
    bed(any(grepl("1 Zeilen ohne Wert (NA) gelten als kein Signal (erste am 2024-01-03)", m2, fixed = TRUE)),
        quelle = "Antwort zu KAL-5 (Hinweis)"))
  # Ereignis an einem Tag ohne Handel: Sa 31.08.2024 (Monatsende) -> nächster Handelstag Mo 02.09. (bis 1.6.6 am
  # Monatsende der vorige, Fr 30.08.); Ereignis als 0/1 am Fr 23.08. auf Handelstagsdaten: nur am 23.08. (bis 1.6.6
  # über das Wochenende fortgeschrieben und zusätzlich am Mo 26.08.)
  ka <- seq.Date(as.Date("2024-08-19"), as.Date("2024-09-13"), by = "day")
  wk <- !format(ka, "%u") %in% c("6", "7")
  de <- data.frame(date = ka, A = 100 * cumprod(ifelse(wk, 1.01, 1)), B = 100 * cumprod(ifelse(wk, 0.99, 1)))
  de$e <- de$date == as.Date("2024-08-31")
  rb <- rebalance_plan(event_col = "e", event_mode = "replace")
  o3 <- capture.output(suppressMessages(simulation(de, st, rebalance = rb, details = TRUE)))
  dz <- de[wk, ]; dz$e <- as.numeric(dz$date == as.Date("2024-08-23"))
  o4 <- capture.output(suppressMessages(simulation(dz, st, rebalance = rb, details = TRUE)))
  reb <- function(o) sort(unique(sub(".* am ", "", grep("^Rebalancing:\t(Kauf|Verkauf)", o, value = TRUE))))
  tabelle("Ereignis an einem Tag ohne Handel",
    ident(reb(o3), c("2024-08-19", "2024-09-02"),
          quelle = "Antwort zu KAL-5 (Ereignis am nächsten Handelstag); Handrechnung im Test"),
    ident(reb(o4), c("2024-08-19", "2024-08-23"),
          quelle = "Antwort zu KAL-5 (0/1 wie logisch, nie fortschreiben); Handrechnung im Test"))
})

test_that("Pfade im Kalender der Daten, Hebelprodukte und Dividendenrendite je Handelstag", {
  # Daten mit Datum Mo 08.01., Di 09.01., Fr 12.01., Mo 15.01.2024 (Abstände 1, 3, 3), Renditen 1: der erste Pfadtag ist
  # der erste Montag ab Sa 01.01.2000, also Mo 03.01.2000; dann +1, +3, +3 und wieder +1 (Abstände der Reihe nach)
  dd <- data.frame(date = as.Date(c("2024-01-08", "2024-01-09", "2024-01-12", "2024-01-15")), r = 1)
  cfg <- bootstrap_config(c(idx = "r"))
  b <- suppressWarnings(bootstrap(dd, cfg, method = "raw", n = 1, seed = 1, progress = FALSE))
  m1 <- testthat::capture_messages(x1 <- bootstrap_data(b))
  # ohne Datum: Montag bis Freitag ab dem ersten Werktag ab start
  b0 <- suppressWarnings(bootstrap(dd["r"], cfg, method = "raw", n = 1, seed = 1, progress = FALSE))
  x0 <- suppressMessages(bootstrap_data(b0))
  tabelle("Pfadtage ohne dates",
    ident(format(x1$date), c("2000-01-03", "2000-01-04", "2000-01-07", "2000-01-10", "2000-01-11"),
          quelle = "Antwort zu KAL-10 (Kalender der Daten); Handrechnung im Test"),
    ident(format(x0$date), c("2000-01-03", "2000-01-04", "2000-01-05", "2000-01-06", "2000-01-07"),
          quelle = "Antwort zu KAL-10 (oder Mo-Fr); 01.01.2000 war ein Samstag"),
    bed(any(grepl("Kalender der Daten", m1)), quelle = "Antwort zu KAL-10 (mit Hinweis)"),
    bed(is.matrix(attr(x1, "filled")) && !any(attr(x1, "filled")),
        quelle = "Entscheidung 288 (Pfade tragen die Handelstage)"))
  # Hebelprodukt L = 2 ohne Zins, TER 0,365 %: r = 1 - 0,00365 d / 365 = 1 - 1e-5 d je Zeile. Wochendaten (d = 7):
  # nach k Zeilen 100 (1 - 7e-5)^k; ohne Datum 7/5 Tage je Zeile (Mo-Fr): 100 (1 - 1.4e-5)^k
  dw <- data.frame(date = seq(as.Date("2024-01-01"), by = "week", length.out = 11), r = 1)
  cl <- bootstrap_config(c(idx = "r"), letfs = list(list(base = "idx", leverage = 2, finance = 0, expense = 0.365)))
  bw <- suppressWarnings(bootstrap(dw, cl, method = "raw", n = 1, seed = 2, progress = FALSE))
  bo <- suppressWarnings(bootstrap(dw["r"], cl, method = "raw", n = 1, seed = 2, progress = FALSE))
  tabelle("Hebelprodukt: Tage je Zeile aus dem Kalender",
    wert(bw$paths[[1]][, "idx_l2"], 100 * (1 - 7e-5)^(0:11), tol = 1e-13,
         quelle = "Formel bootstrap_config (d = Kalendertage der gezogenen Zeile); Handrechnung"),
    wert(bo$paths[[1]][, "idx_l2"], 100 * (1 - 1.4e-5)^(0:11), tol = 1e-13,
         quelle = "Antwort zu KAL-10 (Mo-Fr: 7/5 Kalendertage je Zeile); Handrechnung"))
  # Dividendenrendite 2 % ohne dates: eine Zeile = ein Handelstag Mo-Fr = 7/5 Kalendertage
  tabelle("index_total_return ohne dates",
    wert(suppressMessages(index_total_return(rep(100, 3), yield = 2)), 100 * (1 + 0.02 * 1.4 / 365.25)^(0:2),
         tol = 1e-13, quelle = "Formel index_total_return mit Delta t = 7/5; Handrechnung"))
  # Zeilen gröber als frequency: 4 Quartalszeilen, frequency "month" -> Abbruch
  tabelle("Pfade gröber als frequency",
    pruef(testthat::expect_error(withdrawal_paths(bw, column = "idx", frequency = "month",
                                                  dates = seq(as.Date("2000-01-01"), by = "quarter", length.out = 12)),
                                 "weiter auseinander als frequency"),
          quelle = "Antwort zu KAL-10 (frequency-gröber: Abbruch)"))
})

test_that("Hebelreihen tragen die Handelstage des Index", {
  # Kalendertage, Index steigt an Werktagen um 0,1 %, am Wochenende unverändert; L = 2, Zins 2 %: Samstag = Freitag,
  # Montag = Freitag (1 + 2 * 0,001 - 0,02 * 3 / 360) (Kosten über die drei Kalendertage seit Freitag)
  ka <- seq.Date(as.Date("2024-01-01"), by = "day", length.out = 15)
  wk <- !format(ka, "%u") %in% c("6", "7")
  d <- data.frame(date = ka, idx = 100 * cumprod(ifelse(wk & seq_along(ka) > 1, 1.001, 1)))
  l2 <- suppressMessages(series_leverage(d, "idx", leverage = 2, rate = 2))
  fr <- which(format(ka) == "2024-01-05"); mo <- which(format(ka) == "2024-01-08")
  tabelle("series_leverage auf Kalendertagen",
    ident(l2[fr + 1L], l2[fr], quelle = "Entscheidung 288 (Tag ohne Handel: Vorwert)"),
    wert(l2[mo] / l2[fr], 1 + 2 * 0.001 - 0.02 * 3 / 360, tol = 1e-14,
         quelle = "Formel series_leverage mit T = 3; Handrechnung"))
  # Knock-out (Index -50 % an einem Tag, L = 3): sensitivity_leverage gleich simulation() mit filled aller Handelstage
  dk <- data.frame(date = seq(as.Date("2024-01-01"), by = "day", length.out = 60))
  dk <- dk[!format(dk$date, "%u") %in% c("6", "7"), , drop = FALSE]
  dk$idx <- 100 * cumprod(c(1, rep(1.002, 9), 0.5, rep(1.002, nrow(dk) - 11)))
  # seit 1.6.7 mit Warnung zum Knock-out (cagr -1; die uebrigen Kennzahlen wie simulation())
  wk <- character(0)
  lv <- suppressMessages(withCallingHandlers(sensitivity_leverage(dk, "idx", leverages = 3, cores = 1),
                                             warning = function(e) { wk <<- c(wk, conditionMessage(e)); invokeRestart("muffleWarning") }))
  expect_match(wk, "Knock-out")
  lev <- pmax(suppressMessages(series_leverage(dk, "idx", leverage = 3)), 1e-8)
  ds <- data.frame(date = dk$date, LEV = lev); attr(ds, "filled") <- matrix(FALSE, nrow(ds), 1, dimnames = list(NULL, "LEV"))
  rs <- bootstrap_study_metrics(suppressMessages(simulation(ds, create_strategy(LEV = asset_config("etf", "bnh", partial_exemption = 30)))))
  tabelle("Knock-out ändert den Kalender nicht",
    wert(lv$avg_drawdown, unname(rs[["avg_drawdown"]]), tol = 1e-14,
         quelle = "Entscheidung 288 (filled des Index an simulation())"))
})

test_that("ppy: Benchmark aus gemeinsamen Renditen, Vektorform 252", {
  # Reihe täglich, Benchmark wöchentlich (2020): gemeinsame Tage = Wochentage des Benchmarks, m = 52 Renditen über 364
  # Tage; tracking_error = sd(rs - rb) sqrt(52 / (364 / 365.25)) (bis 1.6.6 mit ppy der Reihe, rund 365)
  set.seed(7)
  ka <- seq.Date(as.Date("2020-01-01"), by = "day", length.out = 366)
  s <- data.frame(date = ka, value = 100 * cumprod(1 + rnorm(366, 0, 0.01)))
  wb <- seq(1, 365, by = 7)
  b <- data.frame(date = ka[wb], value = 100 * cumprod(1 + rnorm(length(wb), 0, 0.02)))
  ra <- suppressMessages(result_analysis(list(s = s, b = b), benchmark = "b"))
  rs <- diff(s$value[wb]) / s$value[wb][-length(wb)]; rb <- diff(b$value) / b$value[-nrow(b)]
  ppy <- (length(wb) - 1) / (as.numeric(ka[wb[length(wb)]] - ka[1]) / 365.25)
  tabelle("Benchmark-ppy",
    wert(ra$benchmark_metrics["tracking_error", "s"], sd(rs - rb) * sqrt(ppy), tol = 1e-12,
         quelle = "Antwort zu KAL-8 (gemeinsame Tage bei Benchmark); Gesetz TE = sd(Differenz) sqrt(ppy)"))
  x <- 100 * cumprod(1 + rnorm(300, 0, 0.01))
  tabelle("Vektorform",
    ident(suppressMessages(signal_volatility(x, n = 20, threshold = 15)), signal_volatility(x, n = 20, threshold = 15, ppy = 252),
          quelle = "Antwort zu KAL-8 (gemeinsamer Standard der Vektorform 252)"),
    ident(suppressMessages(indicator_volatility(x, n = 20)), indicator_volatility(x, n = 20, ppy = 252),
          quelle = "Antwort zu KAL-8 (gemeinsamer Standard der Vektorform 252)"))
})

test_that("Lückenregel: keine Rendite über Lücken, nie rückwärts füllen, per Datum", {
  # Monatsenden, B endet nach Februar: einzige gemeinsame Rendite Februar 0,5 * 1,1 + 0,5 * 1,2 = 1,15 (bis 1.6.6 dazu
  # März und April mit B = 1)
  d <- data.frame(date = as.Date(c("2020-01-31", "2020-02-29", "2020-03-31", "2020-04-30")),
                  A = c(100, 110, 121, 133.1), B = c(100, 120, NA, NA))
  pr <- suppressMessages(portfolio_returns(d, list(x = c(A = 0.5, B = 0.5)), frequency = "month"))
  # Wochenrenditen (6 Wochen, 5 Renditen): B fehlt die ganze dritte Woche -> die Renditen in die und aus der dritten
  # Woche entfallen (bis 1.6.6 eine Nullrendite und danach eine doppelte)
  kw <- seq.Date(as.Date("2024-01-01"), by = "day", length.out = 42)
  kw <- kw[!format(kw, "%u") %in% c("6", "7")]
  dw <- data.frame(date = kw, A = 100 * 1.001^seq_along(kw), B = 100 * 1.002^seq_along(kw))
  dw$B[11:15] <- NA
  rw <- suppressMessages(SimLev:::.dep_returns(dw, c("A", "B"), frequency = "week"))
  # series_align, Kalender "union": a an Tag 0 und 10 (1, 3), b an Tag 0, 2, 10 -> a an Tag 2 per Datum 1 + 2 * 2 / 10
  a <- data.frame(date = as.Date("2020-01-01") + c(0, 10), a = c(1, 3))
  bb <- data.frame(date = as.Date("2020-01-01") + c(0, 2, 10), b = c(5, 6, 7))
  al <- series_align(a = a, b = bb, fill = "linear", calendar = "union")
  # yoy per Datum: Tageswerte 101, 102, ... ab 01.01.2018; am 31.12.2019 (Wert 830) gegen 31.12.2018 (Wert 465)
  m <- data.frame(date = seq(as.Date("2018-01-01"), by = "day", length.out = 900), v = 100 + (1:900))
  am <- suppressMessages(series_align_macro(data.frame(date = as.Date("2019-12-31")), m, transform = "yoy", lag = 0))
  # Wechselkurs ab dem 4. Tag: davor NA (bis 1.6.6 der erste Kurs davor)
  df <- data.frame(date = as.Date("2024-01-01") + 0:5, A = 100)
  fx <- suppressMessages(series_convert_currency(df, "A", data.frame(date = df$date[4], v = 2), suffix = "_e"))
  mm <- suppressMessages(index_money_market(df, data.frame(date = df$date[3], v = 3.6)))
  tabelle("Lückenregel",
    wert(unname(pr[, "x"]), 1.15, tol = 1e-15, quelle = "Antwort zu KAL-9 (Laufzeit je Spalte); Handrechnung"),
    ident(nrow(rw), 3L, quelle = "Antwort zu KAL-9 (keine Rendite über eine Lücke); 5 Wochenrenditen, 2 entfallen"),
    wert(al$a[al$date == as.Date("2020-01-03")], 1.4, tol = 1e-15,
         quelle = "Antwort zu KAL-9 (Interpolation per Datum); Handrechnung"),
    wert(am[[2]], 100 * (830 / 465 - 1), tol = 1e-12, quelle = "Antwort zu KAL-9 (yoy per Datum); Handrechnung"),
    ident(fx$A_e, c(NA, NA, NA, 50, 50, 50), quelle = "Antwort zu KAL-9 (nie rückwärts füllen)"),
    wert(mm, c(NA, NA, 100, 100.01, 100 * 1.0001^2, 100 * 1.0001^3), tol = 1e-13,
         quelle = "Antwort zu KAL-9 (Index ab dem ersten Zins); Formel index_money_market mit 3,6 / 360 je Tag"))
})

test_that("Anleihe-Index geometrisch, Prüfbericht series_check", {
  # E-BOND: konstante Rendite 5 %, Par-Anleihe (Kurs 1): Index = 100 (1 + 0,05 / m)^(m t / 365,25), unabhängig von der
  # Zeilendichte (bis 1.6.6 linear je Zeile: bei Tageszeilen 100 exp(0,05 t / 365,25), rund 5,127 % p. a.)
  d <- data.frame(date = as.Date("2020-01-01") + 0:730)
  t <- as.numeric(d$date - d$date[1])
  b1 <- index_bond(d, 5, coupon_frequency = 1)
  b2 <- index_bond(d, 5, coupon_frequency = 2)
  wt <- !format(d$date, "%u") %in% c("6", "7")
  bh <- index_bond(d[wt, , drop = FALSE], 5, coupon_frequency = 1)
  # E-CHECK: Lücke 03.01. -> 20.01. (17 Tage > 5): Tage in info, value NA; Inf und -Inf als "Wert nicht endlich",
  # keine Scheinsprünge; Spalte ohne Werte zuerst: start/end als Datum (r4s-171)
  ck <- data.frame(date = as.Date(c("2024-01-01", "2024-01-02", "2024-01-03", "2024-01-20", "2024-01-21",
                                    "2024-01-22", "2024-01-23")),
                   B = NA_real_, A = c(100, 101, Inf, 102, 103, -Inf, 104))
  ch <- series_check(ck, columns = c("B", "A"))
  iss <- ch$issues
  tabelle("Anleihe und Prüfbericht",
    wert(as.numeric(b1), 100 * 1.05^(t / 365.25), tol = 1e-12,
         quelle = "Antwort zu E-BOND (geometrisch); geschlossene Lösung (1 + y)^(t / 365,25)"),
    wert(as.numeric(b2), 100 * 1.025^(2 * t / 365.25), tol = 1e-12,
         quelle = "Antwort zu E-BOND; geschlossene Lösung bei zwei Kupons je Jahr"),
    wert(as.numeric(bh), 100 * 1.05^(t[wt] / 365.25), tol = 1e-12,
         quelle = "Antwort zu E-BOND (unabhängig von der Zeilendichte); Handelstagszeilen"),
    ident(iss$type, c("Kalenderlücke (Tage)", "Wert nicht endlich", "Wert nicht endlich"),
          quelle = "Antwort zu E-CHECK (eigene Fundart, keine Sprünge um Inf)"),
    ident(iss$value, c(NA, Inf, -Inf), quelle = "Antwort zu E-CHECK (value = Kurs, Lücke NA)"),
    ident(iss$info, c(17, NA, NA), quelle = "Antwort zu E-CHECK (Tage der Lücke in info, wie die Hilfe)"),
    ident(class(ch$summary$start), "Date", quelle = "Sammelliste r4s-171 (start/end immer Datum)"),
    ident(ch$summary$start, as.Date(c(NA, "2024-01-01")), quelle = "Sammelliste r4s-171"),
    ident(ch$summary$nonpositive, c(0L, 0L), quelle = "Antwort zu E-CHECK (-Inf nicht als Wert <= 0)"))
})

test_that("Länder-Bootstrap: Zielrendite mit den Ziehungsgewichten", {
  # E-POOL: Land a vier Jahresrenditen 1,10, Land b zwei 0,90. Gleich gewichtet: Verschiebung
  # delta = log 1,05 - (log 1,1 + log 0,9) / 2, also a -> 1,05 sqrt(1,1 / 0,9), b -> 1,05 sqrt(0,9 / 1,1); erwartete
  # Log-Rendite der Ziehung log 1,05. Mit country_weights 1:3: delta = log 1,05 - (log 1,1 + 3 log 0,9) / 4
  # (bis 1.6.6 das Mittel aller sechs Zeilen: (4 log 1,1 + 2 log 0,9) / 6)
  ye <- function(n) seq.Date(as.Date("2000-12-31"), by = "year", length.out = n)
  ds <- list(a = data.frame(date = ye(5), x = 100 * 1.1^(0:4)), b = data.frame(date = ye(3), x = 100 * 0.9^(0:2)))
  p1 <- bootstrap_pooled(ds, "x", n = 50, years = 10, target = 5, seed = 3)
  p2 <- bootstrap_pooled(ds, "x", n = 50, years = 10, target = 5, seed = 3, country_weights = c(1, 3))
  s1 <- sort(unique(round(as.vector(p1$returns), 12)))
  d2 <- log(1.05) - (log(1.1) + 3 * log(0.9)) / 4
  s2 <- sort(unique(round(as.vector(p2$returns), 12)))
  tabelle("Länder-Bootstrap",
    wert(s1, sort(c(1.05 * sqrt(1.1 / 0.9), 1.05 * sqrt(0.9 / 1.1))), tol = 1e-12,
         quelle = "Antwort zu E-POOL (target mit den Ziehungsgewichten); Handrechnung"),
    wert(s2, sort(c(1.1 * exp(d2), 0.9 * exp(d2))), tol = 1e-12, quelle = "Antwort zu E-POOL; Handrechnung"))
})

test_that("Episoden aus regime_subset: keine Rendite über eine Nahtstelle", {
  # E-EPIS: Kurse 100, 101, ..., 109; Episoden Zeilen 1-3 und 7-9: Tagesrenditen log(101/100), log(102/101),
  # log(107/106), log(108/107); die Nahtrendite log(106/102) entfällt (bis 1.6.6 dabei)
  d <- data.frame(date = as.Date("2024-01-01") + 0:9, A = 100 + 0:9, k = c(1, 1, 1, 0, 0, 0, 1, 1, 1, 0))
  s <- regime_subset(d, "k == 1")
  rd <- suppressMessages(SimLev:::.dep_returns(s, "A", frequency = "day"))
  ex <- suppressMessages(SimLev:::.extract_returns(s, bootstrap_config(c(a = "A"), input = "prices")))
  # Monatsenden: Episoden Monate 1-2 und 5-6 -> Renditen nur Feb/Jan und Jun/Mai
  m <- data.frame(date = as.Date(c("2020-01-31", "2020-02-29", "2020-03-31", "2020-04-30", "2020-05-31", "2020-06-30")),
                  A = c(100, 110, 120, 130, 140, 154), k = c(1, 1, 0, 0, 1, 1))
  pr <- suppressMessages(portfolio_returns(regime_subset(m, "k == 1"), list(x = c(A = 1)), frequency = "month"))
  tabelle("Nahtstellen",
    wert(rd$A, log(c(101 / 100, 102 / 101, 107 / 106, 108 / 107)), tol = 1e-12,
         quelle = "Antwort zu E-EPIS (Nahtstellen weglassen); Handrechnung"),
    wert(as.vector(ex$ret), c(101 / 100, 102 / 101, 107 / 106, 108 / 107), tol = 1e-15,
         quelle = "Antwort zu E-EPIS (Kurs-Eingabe im Bootstrap); Handrechnung"),
    wert(unname(pr[, "x"]), c(1.1, 1.1), tol = 1e-15, quelle = "Antwort zu E-EPIS (Periodenrenditen); Handrechnung"))
})

test_that("Taktik über die Handelstage (KAL-11)", {
  # Kalendertabelle ohne filled (Wochenenden mit Vortagskurs) und Rohtabelle (NA am Wochenende): Wechsel vom Freitag
  # 05.01.2024 mit lag = 2 am zweiten Handelstag danach, Dienstag 09.01. (bis 1.6.6 Sonntag 07.01., in simulation()
  # Montag)
  kal <- seq.Date(as.Date("2024-01-01"), as.Date("2024-03-31"), by = "day")
  we <- format(kal, "%u") %in% c("6", "7")
  px <- 100 * 1.001^cumsum(!we)
  kt <- data.frame(date = kal, A = px, G = 100)
  roh <- kt; roh$A[we] <- NA; roh$G[we] <- NA
  ht <- kt[!we, ]
  regel <- function(d) tactical_rules(d, list(list(when = d$date >= as.Date("2024-01-05"), weights = c(A = 1))),
                                      default = c(G = 1))
  ts <- function(d) suppressWarnings(suppressMessages(tactical_simulation(d, regel(d), lag = 2)))
  r_k <- ts(kt); r_r <- ts(roh); r_h <- ts(ht)
  # Rotation: Termin März am letzten Handelstag (Fr 29.03.), nicht am So 31.03.
  rot <- suppressMessages(tactical_rotation(kt, "A", safe = "G", lookbacks = 1))
  # Regeltext: mean(A) mit genau einem Handelstag (Zeile 2) ist ein Wert für alle Zeilen
  e1 <- data.frame(date = as.Date("2024-01-02") + 0:2, A = c(NA, 5, NA), B = c(6, 4, 6))
  w1 <- suppressMessages(tactical_rules(e1, list(list(when = "B > mean(A)", weights = c(B = 1))), default = c(A = 1)))
  # signal_volatility: NA im 10. Kurs -> Renditen 10 und 11 fehlen; Fenster (n = 5) mit ihnen, Zeilen 10 bis 15, ohne
  # Signal, mit Warnung (bis 1.6.6 Rendite 0); Zeilen 1 bis 5 ohne volles Fenster wie bisher ohne Signal
  x <- 100 * exp(cumsum(rep(c(0.01, -0.01), 15))); x[10] <- NA
  sv <- NULL
  ws <- testthat::capture_warnings(sv <- suppressMessages(signal_volatility(x, n = 5, threshold = 1000)))
  # Rolle "ereignis": Kaufsignal am Samstag 06.01. gilt am Montag 08.01. (ohne Rolle wirkt es nicht)
  k2 <- suppressMessages(series_align(A = ht[, c("date", "A")], calendar = "day", fill = "locf"))
  k2$kauf <- k2$date == as.Date("2024-01-06"); k2$verk <- FALSE
  k3 <- k2; k3$kauf <- k3$date == as.Date("2024-01-08")
  st <- create_strategy(A = asset_config(trading = "signal", signal_buy = "kauf", signal_sell = "verk"))
  s_ohne <- suppressMessages(simulation(k2, st))
  s_ev <- suppressMessages(simulation(series_roles(k2, c(kauf = "ereignis")), st))
  s_mo <- suppressMessages(simulation(k3, st))
  # r4s-88: Daten vor dem ersten Datum der Gewichte -> Warnung
  wv <- regel(kt[kt$date >= as.Date("2024-01-10"), ])
  w88 <- testthat::capture_warnings(suppressMessages(tactical_simulation(kt, wv)))
  # r4s-137: Spalte mit Attribut (schneller Weg) gleich wie ohne
  ka <- ht; attr(ka$A, "quelle") <- "x"
  sa <- create_strategy(A = asset_config())
  tabelle("Taktik",
    ident(r_k$tactical$events[1], as.Date("2024-01-09"), quelle = "Antwort zu KAL-11 (lag in Handelstagen); Kalender"),
    ident(tail(r_r$worth, 1), tail(r_k$worth, 1), quelle = "Bündelplan B1, Abnahme (gleiches Ergebnis je Tabellenform)"),
    ident(tail(r_h$worth, 1), tail(r_k$worth, 1), quelle = "Bündelplan B1, Abnahme (gleiches Ergebnis je Tabellenform)"),
    ident(as.Date("2024-03-29") %in% rot$date[attr(rot, "decision_rows")], TRUE,
          quelle = "Antwort zu KAL-11 (Termine über die Kernmaske)"),
    ident(attr(w1, "regime"), c(1L, 0L, 1L), quelle = "Antwort zu KAL-11 (r4t-40: Sammelfunktion ein Wert)"),
    ident(which(!sv$buy & !sv$sell), c(1:5, 10:15),
          quelle = "Antwort zu KAL-11 (r4s-91: Fehlwerte ohne Signal; Zeilen 1 bis 5 ohne volles Fenster)"),
    ident(length(ws), 1L, quelle = "Antwort zu KAL-11 (r4s-91: mit Warnung)"),
    ident(s_ohne$buys[["A"]], 0,
          quelle = "Entscheidung des Leiters zur Rolle ereignis (ohne Rolle wirkt ein Signal am Samstag nicht)"),
    ident(s_ev$worth, s_mo$worth, quelle = "Entscheidung des Leiters zur Rolle ereignis (am nächsten Handelstag)"),
    ident(grepl("Zeilen von data liegen vor dem ersten Datum der Gewichte", w88), TRUE,
          quelle = "Antwort zu KAL-11 (r4s-88: Warnung)"),
    ident(suppressMessages(simulation(ka, sa))$worth, suppressMessages(simulation(ht, sa))$worth,
          quelle = "Antwort zu KAL-11 (r4s-137 ohne Ergebnisänderung)"))
})

test_that("Hebelreihe mit spätem Zins und lineare Füllung ganzer Zahlen", {
  # Index an vier Kalendertagen (jeder Tag ein Handelstag), L = 2, Zins 3,6 % ab dem zweiten Tag als benannter Wert der
  # Länge 1: vor dem ersten Zins NA, dort der Startwert 100, danach r = L x + (1 - L) i T/360 mit T = 1, also
  # 100 (1 + 2/101 - 0,036/360) und weiter mal (1 - 2/102 - 0,036/360)
  d <- data.frame(date = as.Date("2024-01-01") + 0:3, idx = c(100, 101, 102, 101))
  l <- suppressMessages(series_leverage(d, "idx", leverage = 2, rate = setNames(3.6, "2024-01-02")))
  l2 <- suppressMessages(series_leverage(d, "idx", leverage = 2, rate = setNames(c(3.6, 3.6), c("2024-01-02", "2024-01-03"))))
  soll <- c(NA, 100, 100 * (1 + 2 / 101 - 1e-4), 100 * (1 + 2 / 101 - 1e-4) * (1 - 2 / 102 - 1e-4))
  # series_align, fill = "linear", ganze Zahlen ohne eigenen Wert im gemeinsamen Zeitraum (27. und 28.07.2003):
  # zwischen 13 am 17.07. und 14 am 16.08. (30 Tage) linear 13 + 10/30 und 13 + 11/30, als Kommazahl
  qa <- data.frame(date = as.Date(c("2003-07-27", "2003-07-28")), value = c(109L, 108L))
  qc <- data.frame(date = as.Date(c("2003-07-17", "2003-08-16")), value = c(13L, 14L))
  al <- series_align(qa = qa, qc = qc, calendar = "day", range = "common", fill = "linear")
  tabelle("Lückenregel des Zinses, lineare Füllung",
    wert(l, soll, tol = 1e-14, quelle = "Formel series_leverage, Zins erst ab seinem Datum; Handrechnung"),
    wert(l2, soll, tol = 1e-14, quelle = "derselbe Zins als benannter Vektor der Länge 2"),
    wert(al$qc, 13 + c(10, 11) / 30, tol = 1e-14, quelle = "lineare Interpolation zwischen zwei Werten; Handrechnung"),
    ident(is.double(al$qc), TRUE, quelle = "Zwischenwerte sind keine ganzen Zahlen"),
    ident(unname(attr(al, "filled")[, "qc"]), c(TRUE, TRUE), quelle = "beide Tage gefüllt"))
})

# test-engine-ernte-zins.R
# Engine: Ernte des Sparer-Pauschbetrags nur, wenn die Steuerersparnis Spread und Gebühren (zum Kurs des Erntetags)
# übersteigt (abschaltbar), nicht allein gegen den Verlusttopf, anteilig für mehrere Anlagen am selben Tag und
# vorgezogen (auch in späteren Jahren der Daten), wenn eine Anlage bis zum 30.12. nicht mehr handelt; Steuer auf Zinsen aus cash_rate (Kapitalertrag zum 31.12. und am Laufende);
# Veranlagung ohne positiven Paragraph-23-Saldo zu gleichen Teilen. Sollwerte aus Handrechnung (Herleitung je Test),
# Zertifikate (Kapitalertrag, Paragraph 20 Abs. 2 EStG, ohne Teilfreistellung), Steuersatz 26,375 %.
# Prüfungen als Tabellen (helper-tabelle.R).
testthat::local_edition(3)

leise <- function(expr) suppressWarnings(suppressMessages(expr))
tage <- seq(as.Date("2024-01-01"), as.Date("2024-08-31"), by = "day")
kurs <- ifelse(tage < as.Date("2024-06-03"), 100, 110)           # Gewinn 10 je Stück ab dem Erntetag 03.06.
zert <- create_strategy(A = asset_config("certificate"))
ernte <- function(cc = TRUE, ...) tax_profile(harvest = harvest_rule(day = "06-03", cost_check = cc), ...)
details <- function(expr) {
  o <- utils::capture.output(r <- leise(expr), type = "output")
  list(r = r, o = o)
}

test_that("Ernte nur, wenn die Steuerersparnis die Ordergebühren von Verkauf und Rückkauf übersteigt", {
  # Ordergebühr f fest: Kauf von u = (10000 - f) / 100 Stück (Einstand 10000 mit Gebühr). Am 03.06. zu 110: Gewinn
  # nach Verkaufsgebühr G = 110 u - f - 10000 = 1000 - 2,1 f <= Pauschbetrag 1000, Ersparnis 0,26375 G, Kosten f
  # (Verkauf) + f (Rückkauf). f = 100: G = 790, 208,36 > 200, Ernte: Endwert 110 u - 2 f = 10690. f = 110: G = 769,
  # 202,83 < 220, keine Ernte: Endwert 110 u = 10879 wie ohne harvest_rule; mit cost_check = FALSE Ernte wie bis 1.6.6:
  # 10879 - 220 = 10659, genutzt 769.
  d <- data.frame(date = tage, A = kurs)
  lauf <- function(f, tax) leise(simulation(d, zert, start_value = 10000, costs = sim_costs(order_fee = f), tax = tax))
  a <- lauf(100, ernte()); b <- lauf(110, ernte()); b0 <- lauf(110, tax_profile()); c <- lauf(110, ernte(FALSE))
  tabelle("Ernte und Ordergebühr",
    wert(tail(a$worth, 1), 10690, quelle = "110 * 99 - 2 * 100", tol = 1e-12),
    wert(a$tax_report$sparer_pauschbetrag_used, 790, quelle = "1000 - 2,1 * 100", tol = 1e-12),
    wert(tail(b$worth, 1), 10879, quelle = "110 * 98,9 (keine Ernte)", tol = 1e-12),
    wert(b$tax_report$sparer_pauschbetrag_used, 0, quelle = "keine Ernte", tol = 0),
    bed(identical(b$worth, b0$worth) && identical(b$report, b0$report), quelle = "gleich wie ohne harvest_rule"),
    wert(tail(c$worth, 1), 10659, quelle = "cost_check = FALSE: 10879 - 220", tol = 1e-12),
    wert(c$tax_report$sparer_pauschbetrag_used, 769, quelle = "1000 - 2,1 * 110", tol = 1e-12))
})

test_that("Ernte nur, wenn die Steuerersparnis den Spread von Verkauf und Rückkauf übersteigt", {
  # Spread s (Kauf zu 100 (1 + s/2), Verkauf zu 110 (1 - s/2), Rückkauf zu 110 (1 + s/2)): u = 10000 / (100 (1 + s/2)),
  # Gewinn G = u (110 (1 - s/2) - 100 (1 + s/2)), Kosten 110 u (1 - (1 - s/2) / (1 + s/2)). s = 1 %: G = 890,55,
  # Ersparnis 234,88 > 108,91: Ernte, Endwert 110 u (1 - s/2) / (1 + s/2). s = 2 %: G = 673,27, 177,58 < 215,68:
  # keine Ernte, Endwert 110 u.
  d <- data.frame(date = tage, A = kurs)
  sp <- function(s) leise(simulation(d, create_strategy(A = asset_config("certificate", spread = s)), start_value = 10000,
                                     tax = ernte()))
  a <- sp(1); b <- sp(2)
  u1 <- 10000 / 100.5; u2 <- 10000 / 101
  tabelle("Ernte und Spread",
    wert(a$tax_report$sparer_pauschbetrag_used, u1 * (110 * 0.995 - 100.5), quelle = "G bei s = 1 %", tol = 1e-12),
    wert(tail(a$worth, 1), 110 * u1 * 0.995 / 1.005, quelle = "Rückkauf zum Briefkurs", tol = 1e-12),
    wert(b$tax_report$sparer_pauschbetrag_used, 0, quelle = "s = 2 %: keine Ernte", tol = 0),
    wert(tail(b$worth, 1), 110 * u2, quelle = "s = 2 %: Bestand unverändert", tol = 1e-12))
})

test_that("Kosten der Ernte zum Kurs des Erntetags", {
  # Wie s = 2 % oben (Ersparnis 177,58 < Kosten 215,68 zum Kurs 110: keine Ernte), aber ab 05.06. Kurs 60. Die Kosten
  # gelten zum Kurs des Erntetags 03.06.; zum späteren Kurs 60 wären sie 60 u (1 - 0,99 / 1,01) = 117,64 < 177,58.
  d <- data.frame(date = tage, A = ifelse(tage < as.Date("2024-06-05"), kurs, 60))
  r <- leise(simulation(d, create_strategy(A = asset_config("certificate", spread = 2)), start_value = 10000,
                        tax = ernte()))
  tabelle("Kosten zum Kurs des Erntetags",
    wert(r$tax_report$sparer_pauschbetrag_used, 0, quelle = "215,68 > 177,58: keine Ernte", tol = 0))
})

test_that("Ernte gegen den Verlusttopf nur mit Nutzung des Pauschbetrags", {
  # A (Signal) 50 Stück zu 100, am 01.03. zu 80 verkauft: Verlust 1000 in den Verlusttopf. B 50 Stück zu 100, am 03.06.
  # 150 (Gewinn 50 je Stück). Ohne Pauschbetrag nutzte die Ernte bis 1.6.6 nur den Topf (20 Stück, keine Ersparnis):
  # jetzt keine Ernte, Topf 1000 bleibt. Mit Pauschbetrag 1000: Raum Topf + Pauschbetrag = 2000, 40 Stück, Topf 0,
  # genutzt 1000.
  d <- data.frame(date = tage, A = ifelse(tage < as.Date("2024-03-01"), 100, 80),
                  B = ifelse(tage < as.Date("2024-06-03"), 100, 150),
                  k = tage == tage[1], v = tage == as.Date("2024-03-01"))
  st <- create_strategy(A = asset_config("certificate", "signal", share = 0.5, signal_buy = "k", signal_sell = "v"),
                        B = asset_config("certificate", share = 0.5))
  lauf <- function(spb) details(simulation(d, st, start_value = 10000, details = TRUE,
                                           tax = ernte(sparer_pauschbetrag = spb)))
  a <- lauf(0); b <- lauf(1000)
  tabelle("Ernte und Verlusttopf",
    bed(!any(grepl("Realisierung von Gewinnen", a$o)), quelle = "ohne Pauschbetrag keine Ernte"),
    wert(a$r$tax_report$loss_carryforward_capital, 1000, quelle = "Topf bleibt", tol = 1e-12),
    bed(any(grepl("Realisierung von Gewinnen 2000.00 EUR mit 40.0000x B", b$o, fixed = TRUE)), quelle = "40 Stück"),
    wert(b$r$tax_report$loss_carryforward_capital, 0, quelle = "Topf genutzt", tol = 1e-12),
    wert(b$r$tax_report$sparer_pauschbetrag_used, 1000, quelle = "Pauschbetrag genutzt (Halbierung bis 1e-10)", tol = 1e-9))
})

test_that("Ernte mehrerer Anlagen am selben Tag anteilig, unabhängig von der Reihenfolge", {
  # A und B je 100 Stück zu 100, am 03.06. beide 110: erntbarer Gewinn je 1000, Pauschbetrag 1000. Jede Anlage erhält
  # die Hälfte (Anteil ihres Gewinns): 50 Stück, 500 EUR (bis 1.6.6 die zuerst genannte 100 Stück, die andere nichts).
  d <- data.frame(date = tage, A = kurs, B = kurs)
  lauf <- function(st) details(simulation(d, st, start_value = 20000, details = TRUE, tax = ernte()))
  a <- lauf(create_strategy(A = asset_config("certificate", share = 0.5), B = asset_config("certificate", share = 0.5)))
  b <- lauf(create_strategy(B = asset_config("certificate", share = 0.5), A = asset_config("certificate", share = 0.5)))
  tabelle("Ernte im Tages-Batch",
    bed(any(grepl("Realisierung von Gewinnen 500.00 EUR mit 50.0000x A", a$o, fixed = TRUE)), quelle = "A 50 Stück"),
    bed(any(grepl("Realisierung von Gewinnen 500.00 EUR mit 50.0000x B", a$o, fixed = TRUE)), quelle = "B 50 Stück"),
    wert(a$r$tax_report$sparer_pauschbetrag_used, 1000, quelle = "500 + 500", tol = 1e-9),
    bed(identical(a$r$worth, b$r$worth) && identical(a$r$tax_report, b$r$tax_report), quelle = "Reihenfolge ohne Wirkung"))
})

test_that("Ernte am Tag der Liquidation entfällt (sie spart nichts)", {
  # Erntetag 30.08. = letzter Tag mit liquidate = TRUE: alle Gewinne werden am selben Tag realisiert, die Ernte änderte
  # die Steuer nicht und kostete nur; mit Spread 1 % daher gleich wie ohne harvest_rule.
  d <- data.frame(date = tage[tage <= as.Date("2024-08-30")], A = kurs[tage <= as.Date("2024-08-30")])
  d$A[nrow(d)] <- 111
  st <- create_strategy(A = asset_config("certificate", spread = 1))
  a <- leise(simulation(d, st, start_value = 10000, liquidate = TRUE, tax = tax_profile(harvest = harvest_rule(day = "08-30"))))
  b <- leise(simulation(d, st, start_value = 10000, liquidate = TRUE, tax = tax_profile()))
  tabelle("Ernte und Liquidation",
    ident(a$worth, b$worth, quelle = "gleich wie ohne harvest_rule"),
    ident(a$tax_report, b$tax_report, quelle = "gleich wie ohne harvest_rule"))
})

test_that("Ernte vorgezogen, wenn eine Anlage zwischen Termin und 30.12. nicht mehr handelt", {
  # Kurs 100 + 0,5 je Tag ab 01.11.2023, keine Zeilen vom 28. bis 31.12. Termin 12-28: kein Handelstag bis 30.12., die
  # Ernte zieht auf den 27.12. vor (Kurs 128): 100 Stück, Gewinn 28 je Stück, Pauschbetrag 1000: 1000 / 28 = 35,71 Stück
  # (bis 1.6.6 entfiel die Ernte 2023). Zwei Kalender: B ohne Kurs vom 28. bis 31.12. erntet am 27.12. vor, A am 28.12.
  dd <- seq(as.Date("2023-11-01"), as.Date("2024-01-10"), by = "day")
  d1 <- data.frame(date = dd, A = 100 + as.numeric(dd - dd[1]) * 0.5)
  aus <- dd >= as.Date("2023-12-28") & dd <= as.Date("2023-12-31")
  m <- testthat::capture_messages(o <- utils::capture.output(r <- suppressWarnings(
    simulation(d1[!aus, ], zert, start_value = 10000, details = TRUE, tax = tax_profile(harvest = harvest_rule(day = "12-28"))))))
  d2 <- d1; d2$B <- ifelse(aus, NA, d1$A)
  st2 <- create_strategy(A = asset_config("certificate", share = 0.5), B = asset_config("certificate", share = 0.5))
  r2 <- leise(simulation(d2, st2, start_value = 10000, tax = tax_profile(harvest = harvest_rule(day = "12-28"))))
  tabelle("Ernte vorgezogen",
    wert(r$tax_report$sparer_pauschbetrag_used, 1000, quelle = "35,71 * 28", tol = 1e-9),
    bed(any(grepl("Realisierung von Gewinnen 1000.00 EUR mit 35.7143x A", o, fixed = TRUE)), quelle = "1000 / 28 Stück"),
    bed(any(grepl("am 2023-12-27", grep("Verkauf", o, value = TRUE), fixed = TRUE)), quelle = "am 27.12."),
    bed(any(grepl("an 1 Tagen zog eine Anlage ihre Ernte", m)) && any(grepl("erstmals am 2023-12-27", m)),
        quelle = "Hinweis mit Zahl und erstem Tag"),
    bed(identical(as.character(r$harvest_days), "2023-12-27"), quelle = "harvest_days"),
    bed(identical(as.character(r2$harvest_days), c("2023-12-27", "2023-12-28")), quelle = "harvest_days zwei Kalender"),
    wert(r2$tax_report$sparer_pauschbetrag_used, 1000, quelle = "B nutzt den Pauschbetrag am 27.12.", tol = 1e-9))
})

test_that("Ernte vorgezogen auch im zweiten Jahr der Daten", {
  # Wie oben, dazu vorn eine Zeile am 31.12.2022 (Kauf 100 Stück zu 100): die Regel sucht ab dem ersten Tag des Jahres
  # 2023, nicht ab der ersten Zeile; Ernte am 27.12.2023 vor (1000 / 28 = 35,71 Stück, Pauschbetrag 1000 genutzt).
  dd <- seq(as.Date("2023-11-01"), as.Date("2024-01-10"), by = "day")
  d1 <- data.frame(date = dd, A = 100 + as.numeric(dd - dd[1]) * 0.5)
  d1 <- rbind(data.frame(date = as.Date("2022-12-31"), A = 100),
              d1[!(dd >= as.Date("2023-12-28") & dd <= as.Date("2023-12-31")), ])
  r <- leise(simulation(d1, zert, start_value = 10000, tax = tax_profile(harvest = harvest_rule(day = "12-28"))))
  tabelle("Ernte vorgezogen im zweiten Jahr",
    wert(r$tax_report$sparer_pauschbetrag_used, 1000, quelle = "27.12.2023: 35,71 Stück * 28", tol = 1e-9))
})

test_that("Zinsen aus cash_rate sind Kapitalertrag: zum 31.12. und am Laufende mit Pauschbetrag", {
  # Signal-Anlage ohne Kauf: 100000 Geld. g = 1,03^(1/365,25) je Kalendertag. 2024 (366 Tage, 365 Zinstage bis 31.12.):
  # Z1 = 100000 (g^365 - 1), Steuer 0,26375 (Z1 - 1000) am 31.12., Geld M1 = 100000 g^365 - Steuer. 2025 bis 31.03.
  # (90 Zinstage): Z2 = M1 (g^90 - 1) < 1000, steuerfrei; Endwert M1 g^90, genutzt 1000 + Z2. Ohne Steuer 100000 g^455;
  # negativer Zins mindert den Kapitalertrag nicht (Steuer 0).
  d <- data.frame(date = seq(as.Date("2024-01-01"), as.Date("2025-03-31"), by = "day"))
  d$A <- 100 + (seq_len(nrow(d)) - 1) * 1e-6; d$k <- FALSE; d$v <- FALSE
  st <- create_strategy(A = asset_config("certificate", "signal", signal_buy = "k", signal_sell = "v"))
  r <- leise(simulation(d, st, start_value = 100000, cash_rate = 3, tax = tax_profile()))
  r0 <- leise(simulation(d, st, start_value = 100000, cash_rate = 3))
  rn <- leise(simulation(d, st, start_value = 100000, cash_rate = -0.5, tax = tax_profile()))
  g <- 1.03^(1 / 365.25)
  z1 <- 100000 * (g^365 - 1); s1 <- 0.26375 * (z1 - 1000); m1 <- 100000 * g^365 - s1; z2 <- m1 * (g^90 - 1)
  tabelle("Steuer auf Zinsen",
    wert(r$tax_report$total_taxes_paid, s1, quelle = "0,26375 (Z1 - 1000)", tol = 1e-12),
    wert(r$worth[r$dates == as.Date("2024-12-31")], m1, quelle = "Geld nach Steuer am 31.12.", tol = 1e-12),
    wert(tail(r$worth, 1), m1 * g^90, quelle = "M1 g^90", tol = 1e-12),
    wert(r$tax_report$sparer_pauschbetrag_used, 1000 + z2, quelle = "1000 + Z2", tol = 1e-12),
    wert(tail(r0$worth, 1), 100000 * g^455, quelle = "ohne Steuer", tol = 1e-12),
    wert(rn$tax_report$total_taxes_paid, 0, quelle = "negativer Zins", tol = 0))
})

test_that("Veranlagung ohne positiven Paragraph-23-Saldo zu gleichen Teilen", {
  # 2023: Kapitalertrag 5000 (A), Tarifweg mit Günstigerprüfung und Kirchensteuer 9 %: der Tarif ist günstiger, die
  # Kirchensteuer auf die Abgeltungsteuer wird 2024 erstattet und dem Einkommen hinzugerechnet: Nachzahlung D > 0 in der
  # Veranlagung 2024. G (Paragraph 23) wird 2024 mit Verlust verkauft: kein Asset hat einen positiven Jahressaldo, also
  # wird D zu gleichen Teilen auf die Assets verteilt (nicht nach dem Saldo), je D / 2.
  d <- data.frame(date = seq(as.Date("2023-01-02"), as.Date("2025-01-10"), by = "day"))
  d$A <- ifelse(d$date < as.Date("2023-06-01"), 100, 150); d$G <- ifelse(d$date < as.Date("2024-03-01"), 100, 90)
  d$k <- d$date == d$date[1]; d$v <- d$date == as.Date("2023-06-01"); d$vg <- d$date == as.Date("2024-03-01")
  st <- create_strategy(A = asset_config("certificate", "signal", share = 0.5, signal_buy = "k", signal_sell = "v"),
                        G = asset_config("etc", "signal", share = 0.5, signal_buy = "k", signal_sell = "vg", deliverable = TRUE))
  x <- details(simulation(d, st, start_value = 20000, details = TRUE,
                          tax = tax_profile(church_tax = 9, guenstigerpruefung = TRUE, sparer_pauschbetrag = 0,
                                            income = income_tariff(15000))))
  v <- grep("Veranlagung 2024: Nachzahlung", x$o, value = TRUE)
  z <- grep("Zahlung Steuer aus der Veranlagung 2024", x$o, value = TRUE)
  betrag <- as.numeric(sub(".* ([0-9.]+) EUR für .*", "\\1", z))
  tabelle("Veranlagung zu gleichen Teilen",
    wert(length(v), 1L, quelle = "eine Veranlagung mit Nachzahlung"),
    pruef(testthat::expect_match(v, "zu gleichen Teilen auf die Assets", fixed = TRUE), quelle = "kein positiver Saldo"),
    wert(length(z), 2L, quelle = "zwei Assets"),
    wert(betrag[1], betrag[2], quelle = "je D / 2", tol = 0))
})

test_that("Vergleich Einmalanlage/Sparplan: Starttermine, liquidate exakt, Zins auf offene Raten", {
  # Kurs 100 + 0,02 je Kalendertag ab 01.01.2015 (Buy-and-Hold, ohne Kosten). Börsentagsdaten (ohne Wochenenden):
  # jeder Monatserste ist ein Start (2015-01 bis 2017-01 bei 3 Jahren Horizont: 25), am 01.02.2015 (So) beginnt der
  # Lauf am 02.02. Mit liquidate = TRUE kostet die Liquidation nichts: exakt, dca wie ohne liquidate.
  # cash_rate 3 %, 2000 in 2 Raten, Horizont 1 Jahr: Rate 1000 am 01.01. (Kurs 100), 1000 warten 31 Tage:
  # W = 1000 (g^31 - 1), zweite Rate 1000 + W am 01.02. (Kurs 100,62); Endwert (10 + (1000 + W) / 100,62) * 107,28.
  d <- data.frame(date = seq(as.Date("2015-01-01"), as.Date("2019-12-31"), by = "day"))
  d$A <- 100 + (seq_len(nrow(d)) - 1) * 0.02
  st <- create_strategy(A = asset_config("etf"))
  w <- d[!format(d$date, "%u") %in% c("6", "7"), ]
  c1 <- leise(planning_lumpsum_vs_dca(w, st, amount = 12000, months = 12, horizon = 3, step = 1))
  ls2 <- leise(simulation(w[w$date >= as.Date("2015-02-02") & w$date <= as.Date("2018-01-31"), ], st, start_value = 12000))
  a <- leise(planning_lumpsum_vs_dca(d, st, amount = 12000, months = 12, horizon = 3, step = 6))
  b <- leise(planning_lumpsum_vs_dca(d, st, amount = 12000, months = 12, horizon = 3, step = 6,
                                     sim_args = list(liquidate = TRUE)))
  z <- leise(planning_lumpsum_vs_dca(d, st, amount = 2000, months = 2, horizon = 1, step = 12, cash_rate = 3))
  g <- 1.03^(1 / 365.25); wz <- 1000 * (g^31 - 1)
  tabelle("Vergleich Einmalanlage/Sparplan",
    wert(nrow(c1), 25L, quelle = "jeder Monatserste"),
    ident(c1$start[1:3], as.Date(c("2015-01-01", "2015-02-01", "2015-03-01")), quelle = "Monatserste"),
    wert(c1$lump_sum[2], tail(ls2$worth, 1), quelle = "Beginn am 02.02.2015", tol = 1e-12),
    pruef(testthat::expect_true(all(b$exact)), quelle = "liquidate ohne Kosten exakt"),
    ident(b$dca, a$dca, quelle = "dca wie ohne liquidate"),
    wert(z$dca[1], (1000 / 100 + (1000 + wz) / (100 + 31 * 0.02)) * (100 + 364 * 0.02), quelle = "Handrechnung",
         tol = 1e-12))
})

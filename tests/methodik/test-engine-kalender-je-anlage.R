# test-engine-kalender-je-anlage.R
# Engine: Termine je Anlage an ihrem eigenen Handelstag (Sparplan, Rebalancing mit wartendem Käufer bzw. Verkäufer,
# Ernte), der Anteil wartet bis dahin als Geld; Geldzins auf Geld im Depot (cash_rate); Abrechnung der
# Vorabpauschale am ersten Handelstag des Jahres, auch wenn ein Tag ohne Handel davor ein Einzeltag ist.
# Sollwerte aus Handrechnung mit zwei Kalendern (B ohne Kurs am Mi 01.05.2024, A handelt) und geschlossenen Lösungen
# (Herleitung je Test). Prüfungen als Tabellen (helper-tabelle.R).
testthat::local_edition(3)

leise <- function(expr) suppressWarnings(suppressMessages(expr))
tage <- as.Date(c("2024-04-29", "2024-04-30", "2024-05-01", "2024-05-02", "2024-05-03"))
st2 <- create_strategy(A = asset_config(share = 0.5), B = asset_config(share = 0.5))
lauf <- function(a, b, ...) leise(simulation(data.frame(date = tage, A = a, B = b), st2, start_value = 10000, ...))
zeile <- function(r, datum) which(as.Date(r$dates) == as.Date(datum))
g_tag <- function(p) (1 + p / 100)^(1 / 365.25)   # Geldzins je Kalendertag

test_that("Sparplan: eine Anlage ohne Kurs kauft am nächsten eigenen Handelstag", {
  # Start 10000 je 50 % zu 100 (50 Stück je Anlage). Rate 1000 am 01.05., je 500. A kauft 5 Stück zu 100. B hat am
  # 01.05. keinen Kurs: 500 warten als Geld, B kauft am 02.05. zum ersten echten Kurs 80: 500 / 80 = 6,25 Stück.
  # Endwert 55 * 100 + (50 + 6,25) * 80 = 10000 (bisher Kauf zum fortgeschriebenen Kurs 100: 55 * 80 + 5500 = 9900).
  r <- lauf(rep(100, 5), c(100, 100, NA, 80, 80), dca = dca_plan(value = 1000, span = 1, unit = "month"))
  z1 <- zeile(r, "2024-05-01"); z2 <- zeile(r, "2024-05-02")
  m <- testthat::capture_messages(simulation(data.frame(date = tage, A = rep(100, 5), B = c(100, 100, NA, 80, 80)),
                                             st2, start_value = 10000, dca = dca_plan(value = 1000, span = 1, unit = "month")))
  tabelle("Sparplan mit zwei Kalendern",
    wert(tail(r$worth, 1), 10000, quelle = "55 * 100 + 56,25 * 80", tol = 1e-12),
    wert(r$report$B$money[z1], 500, quelle = "Rate von B wartet als Geld", tol = 1e-12),
    wert(r$report$B$money[z2], 0, quelle = "Kauf am 02.05.", tol = 1e-12),
    wert(r$report$B$worth[z2], 56.25 * 80, quelle = "50 + 500 / 80 Stück", tol = 1e-12),
    wert(r$report$A$worth[z1], 5500, quelle = "A kauft am 01.05.", tol = 1e-12),
    bed(any(grepl("an 1 Tagen fielen Termine", m)), quelle = "Hinweis mit Zahl und erstem Tag"),
    bed(any(grepl("erstmals am 2024-05-01", m)), quelle = "Hinweis mit erstem Tag"))
})

test_that("Rebalancing: Käufer bzw. Verkäufer ohne Kurs handelt am nächsten eigenen Handelstag", {
  # Käufer wartet: A steigt am 01.05. auf 120 (6000), B ohne Kurs (5000 zum letzten Kurs 100). Ziel je 5500: A verkauft
  # 500 (4,1667 Stück), die 500 warten als Geld bei B; B kauft am 02.05. zu 125: 4 Stück. Endwert
  # 45,8333 * 120 + 54 * 125 = 5500 + 6750 = 12250 (bisher Kauf zu 100: 55 * 125 + 5500 = 12375).
  r <- lauf(c(100, 100, 120, 120, 120), c(100, 100, NA, 125, 125), rebalance = rebalance_plan(unit = "month"))
  z1 <- zeile(r, "2024-05-01")
  # Verkäufer wartet: A am 30.04. bei 120 (6000), am 01.05. ohne Kurs. Ziel je 5500: A verkauft das Ziel 500 am 02.05.
  # zu 132 (500 / 132 Stück), B kauft dann 5 Stück zu 100. Endwert (50 - 500 / 132) * 132 + 55 * 100 = 6100 + 5500 = 11600
  # (bisher Verkauf am 01.05. zum fortgeschriebenen Kurs 120: (50 - 500 / 120) * 132 + 5500 = 11550).
  s <- lauf(c(100, 120, NA, 132, 132), rep(100, 5), rebalance = rebalance_plan(unit = "month"))
  y1 <- zeile(s, "2024-05-01"); y2 <- zeile(s, "2024-05-02")
  tabelle("Rebalancing mit zwei Kalendern",
    wert(tail(r$worth, 1), 12250, quelle = "5500 + 54 * 125", tol = 1e-12),
    wert(r$report$B$money[z1], 500, quelle = "Anteil von B wartet als Geld", tol = 1e-12),
    wert(r$report$A$total[z1], 5500, quelle = "A am Ziel", tol = 1e-12),
    wert(tail(s$worth, 1), 11600, quelle = "(50 - 500/132) * 132 + 5500", tol = 1e-12),
    wert(s$report$A$worth[y1], 6000, quelle = "A verkauft am 01.05. nicht", tol = 1e-12),
    wert(s$report$B$worth[y1], 5000, quelle = "B wartet auf den Erlös", tol = 1e-12),
    wert(s$report$A$worth[y2], 6100, quelle = "Verkauf des Ziels 500 zu 132", tol = 1e-12),
    wert(s$report$B$worth[y2], 5500, quelle = "B kauft 5 Stück zu 100", tol = 1e-12))
})

test_that("Ernte: eine Anlage ohne Kurs am Erntetag erntet am nächsten eigenen Handelstag", {
  # Zertifikate (Kapitalertrag, § 20 Abs. 2 EStG), Sparer-Pauschbetrag 1000. B: Kauf 50 Stück zu 100, am 30.04. 110,
  # am 01.05. ohne Kurs, am 02.05. 120. Ernte ab 01.05.: A ohne Gewinn; B erntet am 02.05. den Gewinn 50 * 20 = 1000
  # (genau der Pauschbetrag, Steuer 0; bisher am 01.05. zum fortgeschriebenen Kurs 110: genutzt 500).
  st <- create_strategy(A = asset_config(asset_class = "certificate", share = 0.5),
                        B = asset_config(asset_class = "certificate", share = 0.5))
  r <- leise(simulation(data.frame(date = tage, A = rep(100, 5), B = c(100, 110, NA, 120, 120)), st, start_value = 10000,
                        tax = tax_profile(harvest = harvest_rule(day = "05-01"))))
  tabelle("Ernte mit zwei Kalendern",
    wert(r$tax_report$sparer_pauschbetrag_used, 1000, quelle = "50 * (120 - 100)", tol = 1e-12),
    wert(r$tax_report$total_taxes_paid, 0, quelle = "Gewinn = Pauschbetrag", tol = 1e-12),
    wert(tail(r$worth, 1), 5000 + 50 * 120, quelle = "Rückkauf ohne Kosten", tol = 1e-12))
})

test_that("Geldzins: Geld im Depot wächst je Kalendertag mit (1 + c)^(1 / 365,25)", {
  # Signal-Anlage ohne Kaufsignal: das Startkapital bleibt Geld. Nach D Kalendertagen 10000 (1 + c / 100)^(D / 365,25);
  # D = 366 (01.01.2024 bis 01.01.2025). Mit cash_rate = 0 wie ohne Angabe.
  d <- data.frame(date = seq(as.Date("2024-01-01"), as.Date("2025-01-01"), by = "day"))
  d$A <- 100 * 1.0002^(seq_len(nrow(d)) - 1); d$kauf <- FALSE; d$verkauf <- FALSE
  st <- create_strategy(A = asset_config(share = 1, trading = "signal", signal_buy = "kauf", signal_sell = "verkauf"))
  r3 <- leise(simulation(d, st, cash_rate = 3)); rn <- leise(simulation(d, st, cash_rate = -0.5))
  r0 <- leise(simulation(d, st)); r00 <- leise(simulation(d, st, cash_rate = 0))
  # Wartendes Sparplangeld: B wartet einen Tag, die 500 wachsen um g - 1; Endwert 10000 + 500 (g - 1)
  s <- lauf(rep(100, 5), c(100, 100, NA, 80, 80), dca = dca_plan(value = 1000, span = 1, unit = "month"), cash_rate = 3)
  tabelle("Geldzins",
    wert(tail(r3$worth, 1), 10000 * 1.03^(366 / 365.25), quelle = "10000 (1,03)^(366/365,25)", tol = 1e-13),
    wert(tail(rn$worth, 1), 10000 * 0.995^(366 / 365.25), quelle = "negativer Zins", tol = 1e-13),
    wert(tail(r0$worth, 1), 10000, quelle = "ohne Zins", tol = 0),
    ident(r00$worth, r0$worth, quelle = "cash_rate = 0 wie ohne Angabe"),
    wert(tail(s$worth, 1), 10000 + 500 * (g_tag(3) - 1), quelle = "wartendes Geld einen Tag verzinst", tol = 1e-13),
    pruef(expect_error(simulation(d, st, cash_rate = -100), "cash_rate"), quelle = "Zins über -100 %"),
    pruef(expect_warning(simulation(d, st, cash_rate = 0.03), "cash_rate"), quelle = "Prozent-Konvention"))
})

test_that("Vorabpauschale: Abrechnung am ersten Handelstag, auch nach einem Einzeltag ohne Handel", {
  # Fonds F (Kurs + 0,1 % je Tag), Signal-Anlage S als Geld (5000). Vorabpauschale 2024 festgesetzt am 31.12., Zufluss
  # und Steuer am ersten Handelstag 2025 (§ 18 Abs. 3 InvStG); der 01.01. hat keinen Handel, ist aber wegen eines
  # Kaufsignals ein Einzeltag. Die Steuer zahlt S aus seinem Geld am 02.01. (nicht am 01.01.).
  d <- seq(as.Date("2024-12-27"), as.Date("2025-01-08"), by = "day"); n <- length(d)
  fl <- format(d, "%u") %in% c("6", "7") | format(d, "%m-%d") %in% c("12-31", "01-01")
  df <- data.frame(date = d, F = 100 * 1.001^(seq_len(n) - 1), S = 100, kauf = d == as.Date("2025-01-01"),
                   verkauf = FALSE)
  attr(df, "filled") <- matrix(rep(fl, 4), n, 4, dimnames = list(NULL, c("F", "S", "kauf", "verkauf")))
  st <- create_strategy(F = asset_config(share = 0.5),
                        S = asset_config(share = 0.5, trading = "signal", signal_buy = "kauf", signal_sell = "verkauf"))
  r <- leise(simulation(df, st, start_value = 10000, tax = tax_profile(base_rate = 2.29, sparer_pauschbetrag = 0)))
  z0 <- zeile(r, "2025-01-01"); z1 <- zeile(r, "2025-01-02")
  tabelle("Abrechnungstag der Vorabpauschale",
    bed(r$tax_report$total_taxes_paid > 0, quelle = "Steuer auf die Vorabpauschale"),
    wert(r$report$S$money[z0], 5000, quelle = "am 01.01. nicht abgerechnet", tol = 0),
    wert(r$report$S$money[z1], 5000 - r$tax_report$total_taxes_paid, quelle = "Zahlung am 02.01.", tol = 1e-12))
})

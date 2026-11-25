# test-engine-geld-steuer.R
# Engine: Verkaufsziel des Rebalancings mit Steuer als Fixpunkt (auch bei hohem Steuersatz), Verkäufe am selben Tag als
# Tages-Batch (Verlusttopf, Sparer-Pauschbetrag und Steuer für den Tag), Erstattung nur an gestartete Anlagen, Kauf- und
# Verkaufssignal am selben Tag, Grundlage der Drawdowns nach dca_plan(drawdown), Hinweis ohne Basiszins, eigener
# Steuersatz über einen Pfad; dazu Grenzfälle der Steuerrechnung (Spekulationsfrist im Schaltjahr, Zwangsverkauf mit Vorabpauschale auf den Lots,
# Rest des Rebalancings bei Signal-Anlage mit Bruchteil-Bestand, Erstattung bis genau 0), Vorabpauschale zweier
# Anlagen aus dem Geld einer Anlage, gemeinsame Zahlung nur, wenn mindestens zwei Anlagen verkaufen müssen.
# Sollwerte aus Handrechnung nach EStG/InvStG und geschlossenen Lösungen (Herleitung je Test).
# Prüfungen als Tabellen tabelle("<Thema>", wert(…), ident(…), bed(…), pruef(…)) (helper-tabelle.R).
testthat::local_edition(3)

leise <- function(expr) suppressWarnings(suppressMessages(expr))
r_satz <- 0.26375                      # 25 % Kapitalertragsteuer + 5,5 % Soli (§ 32d Abs. 1 EStG, § 4 SolZG)
werktage <- function(von, n) {
  d <- seq(as.Date(von), by = "day", length.out = 2L * n + 10L)
  d[!format(d, "%u") %in% c("6", "7")][seq_len(n)]
}
zeile <- function(r, datum) which(as.Date(r$dates) == as.Date(datum))

test_that("Rebalancing mit Steuer: Verkaufsziel als Fixpunkt", {
  # Zwei Fonds je 50 %, A verdoppelt sich (100 Stück, Kauf 100, Kurs 200), B bleibt bei 100; Rebalancing an einem Tag,
  # kein Pauschbetrag. Nach dem Rebalancing hat jede Anlage w V, V = Depot nach Steuer. A verkauft S = 10000 - V / 2,
  # Gewinn S (1 - 100 / 200), steuerpflichtig (1 - TFS) davon (§ 20 Abs. 1 InvStG): X = k (10000 - V / 2) mit
  # k = r (1 - TFS) / 2. Aus V = 15000 - X folgt V = (15000 - 10000 k) / (1 - k / 2).
  n <- 40L
  d <- data.frame(date = werktage("2021-01-04", n))
  d$A <- c(rep(100, 20), rep(200, 20)); d$B <- 100; d$ev <- seq_len(n) == 31L
  for (tfs in c(0, 30)) {
    st <- create_strategy(A = asset_config(share = 0.5, partial_exemption = tfs), B = asset_config(share = 0.5))
    r <- leise(simulation(d, st, rebalance = rebalance_plan(event_col = "ev", event_mode = "replace", skip = TRUE),
                          tax = tax_profile(sparer_pauschbetrag = 0, base_rate = 0)))
    k <- r_satz * (1 - tfs / 100) / 2
    V <- (15000 - 10000 * k) / (1 - k / 2)
    z <- zeile(r, d$date[31])
    tabelle(sprintf("Fixpunkt, Teilfreistellung %g %%", tfs),
      wert(r$report$A$total[z], V / 2, quelle = "V = (15000 - 10000 k) / (1 - k/2)", tol = 1e-12),
      wert(r$report$B$total[z], V / 2, quelle = "w V", tol = 1e-12),
      wert(r$report$A$share[z], 0.5, quelle = "Zielgewicht getroffen", tol = 1e-14),
      wert(r$tax_report$total_taxes_paid, 15000 - V, quelle = "X = TS - V", tol = 1e-12))
  }
})

test_that("Rebalancing mit Steuer: Verkaufsziel bei hohem Steuersatz (Steigung nahe 1)", {
  # Zwei Anlagen ohne Teilfreistellung, A mit Ziel w, B mit 1 - w, Start 10000. A steigt auf das p-Fache, B bleibt;
  # Rebalancing an einem Tag, kein Pauschbetrag, keine Vorabpauschale. Vorher H_A = 10000 w p, H_B = 10000 (1 - w),
  # TS = H_A + H_B. A verkauft S = H_A - w V mit Gewinnanteil (p - 1) / p, Steuer X = k (H_A - w V), k = Satz (p - 1) / p.
  # Aus V = TS - X folgt V* = (TS - k H_A) / (1 - k w). Mit Satz 100 %, p = 100, w = 0,95: k = 0,99, k w = 0,9405,
  # V* = 10000 / 0,0595 = 168067,23 (die Iteration V = TS - X(V) verliert je Runde nur den Faktor 0,9405).
  n <- 40L
  d <- data.frame(date = werktage("2021-01-04", n))
  d$B <- 100; d$ev <- seq_len(n) == 31L
  for (f in list(c(rate = 26.375, p = 2, w = 0.5), c(rate = 100, p = 100, w = 0.95))) {
    d$A <- c(rep(100, 20), rep(100 * f[["p"]], 20))
    w <- f[["w"]]
    st <- create_strategy(A = asset_config(share = w), B = asset_config(share = 1 - w))
    r <- leise(simulation(d, st, rebalance = rebalance_plan(event_col = "ev", event_mode = "replace", skip = TRUE),
                          tax = tax_profile(rate = f[["rate"]], sparer_pauschbetrag = 0, base_rate = 0)))
    HA <- 10000 * w * f[["p"]]; TS <- HA + 10000 * (1 - w)
    k <- f[["rate"]] / 100 * (f[["p"]] - 1) / f[["p"]]
    V <- (TS - k * HA) / (1 - k * w)
    z <- zeile(r, d$date[31])
    tabelle(sprintf("Fixpunkt, Satz %g %%, p = %g, w = %g", f[["rate"]], f[["p"]], w),
      wert(r$report$A$total[z] + r$report$B$total[z], V, quelle = "V* = (TS - k H_A) / (1 - k w)", tol = 1e-12),
      wert(r$report$A$total[z], w * V, quelle = "w V", tol = 1e-12),
      wert(r$tax_report$total_taxes_paid, TS - V, quelle = "X = TS - V", tol = 1e-12))
  }
})

test_that("Verkäufe am selben Tag: Tages-Batch", {
  # Zwei Fonds (TFS 0) je 10000 EUR (100 Stück zu 100), am letzten Tag liquidiert. Gewinne und Verluste der Verkäufe
  # eines Tages werden zuerst saldiert, dann Verlusttopf, Sparer-Pauschbetrag (§ 20 Abs. 9 EStG), Steuer einmal
  # (§ 43a Abs. 3 EStG: Verlustverrechnung durch die Bank); die Steuer tragen die Verkäufe mit Gewinn anteilig.
  # Fall 1: A +2500, B -2000: Saldo 500 <= 1000 -> Steuer 0, Pauschbetrag genutzt 500; A behält 12500, B 8000.
  # Fall 2: A +2500, B +1500: Saldo 4000, steuerpflichtig 3000, Steuer 791,25; A trägt 2500/4000, B 1500/4000.
  # Beides unabhängig von der Reihenfolge in strategy.
  n <- 6L
  d <- data.frame(date = werktage("2021-03-01", n))
  for (fall in 1:2) {
    d$A <- c(rep(100, n - 1), 125); d$B <- c(rep(100, n - 1), if (fall == 1) 80 else 115)
    for (ord in list(c("A", "B"), c("B", "A"))) {
      st <- do.call(create_strategy, stats::setNames(list(asset_config(share = 0.5), asset_config(share = 0.5)), ord))
      r <- leise(simulation(d[, c("date", ord)], st, start_value = 20000, liquidate = TRUE,
                            tax = tax_profile(base_rate = 0)))
      X <- if (fall == 1) 0 else r_satz * 3000
      tabelle(sprintf("Tages-Batch, Fall %d, Reihenfolge %s", fall, paste(ord, collapse = "")),
        wert(r$tax_report$total_taxes_paid, X, quelle = "Steuer des Tages auf den Saldo", tol = 1e-12),
        wert(r$tax_report$sparer_pauschbetrag_used, if (fall == 1) 500 else 1000, quelle = "Pauschbetrag auf den Saldo",
             tol = 1e-12),
        wert(utils::tail(r$report$A$total, 1), 12500 - X * 2500 / 4000, quelle = "Anteil A an der Steuer", tol = 1e-12),
        wert(utils::tail(r$report$B$total, 1), if (fall == 1) 8000 else 11500 - X * 1500 / 4000, quelle = "Anteil B an der Steuer",
             tol = 1e-12))
    }
  }
})

test_that("Erstattung nur an gestartete Anlagen", {
  # A (Signal) kauft 100 Stück zu 100, verkauft zu 130 (Gewinn 3000, nach 1000 Pauschbetrag 2000 steuerpflichtig:
  # 527,50 Steuer), kauft zu 130 wieder (12472,50 / 130 Stück) und verkauft zu 100 (Verlust 2878,27 in den Topf).
  # Am Jahreswechsel: Erstattung r * min(Verlust, besteuerter Gewinn) = r * 2000 = 527,50 (§ 43a Abs. 3 EStG), ganz an A;
  # B startet erst im März 2022 und erhält nichts. Danach sind die Steuern des Jahres genau 0.
  d <- data.frame(date = as.Date(c("2021-01-04", "2021-03-01", "2021-05-03", "2021-07-01", "2021-09-01", "2021-11-01",
                                   "2022-01-03", "2022-02-01", "2022-03-01", "2022-04-01")))
  d$A <- c(100, 100, 130, 130, 100, 100, 100, 100, 100, 100); d$B <- 100
  d$k <- seq_len(10) %in% c(1, 4); d$v <- seq_len(10) %in% c(3, 5)
  st <- create_strategy(A = asset_config(share = 0.5, trading = "signal", signal_buy = "k", signal_sell = "v"),
                        B = asset_config(share = 0.5, start = "2022-03-01"))
  r <- leise(simulation(d, st, tax = tax_profile(base_rate = 0)))
  nach_verkauf <- (13000 - r_satz * 2000) / 130 * 100
  tabelle("Erstattung nur an gestartete Anlagen",
    wert(r$report$A$money[zeile(r, "2021-09-01")], nach_verkauf, quelle = "Erlös des zweiten Verkaufs", tol = 1e-12),
    wert(r$report$A$money[zeile(r, "2022-01-03")], nach_verkauf + r_satz * 2000, quelle = "Erstattung ganz an A",
         tol = 1e-12),
    ident(r$report$B$money[zeile(r, "2022-02-01")], 0, quelle = "B vor dem Start ohne Geld"),
    ident(r$tax_report$total_taxes_paid, 0, quelle = "Steuer und Erstattung heben sich genau auf"))
})

test_that("Kauf- und Verkaufssignal am selben Tag", {
  # Kurs fest 100, Spread 1 %: Kauf am Tag 2, Verkauf am Tag 9, beide Signale an den Tagen 4-6 und 12-13. Wie
  # signal_state() ändern solche Tage den Zustand nicht: genau ein Kauf zu 100,5 und ein Verkauf zu 99,5, Endwert
  # 10000 * 99,5 / 100,5; Hinweis mit 5 Tagen ab Tag 4.
  n <- 16L
  d <- data.frame(date = werktage("2021-03-01", n)); d$A <- 100
  d$k <- seq_len(n) %in% c(2, 4:6, 12:13); d$v <- seq_len(n) %in% c(9, 4:6, 12:13)
  st <- create_strategy(A = asset_config(trading = "signal", signal_buy = "k", signal_sell = "v", spread = 1))
  m <- character(0)
  r <- withCallingHandlers(simulation(d, st), message = function(e) {
    m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage")
  })
  tabelle("Doppelsignal",
    wert(utils::tail(r$worth, 1), 10000 * 99.5 / 100.5, quelle = "ein Kauf, ein Verkauf (signal_state)", tol = 1e-12),
    bed(any(grepl("an 5 Tagen waren Kauf- und Verkaufssignal", m)), quelle = "Hinweis mit Zahl der Tage"),
    bed(any(grepl(format(d$date[4]), m, fixed = TRUE)), quelle = "erster Doppeltag im Hinweis"),
    wert(signal_state(list(buy = d$k, sell = d$v)), seq_len(n) >= 2 & seq_len(n) < 9, quelle = "Regel von signal_state"))
})

test_that("Grundlage der Drawdowns", {
  # Startwert 10000 zu 100 (100 Stück), Tag 2 Kurs 50 und Sparrate 1000 (20 Stück), Tag 3 Kurs 100:
  # Depotwert 10000, 6000, 12000. twr_index 1, (6000 - 1000) / 10000 = 0,5, 12000 / 6000 * 0,5 = 1 -> Drawdown 0,5.
  # Depotwert (Höchststand ab dem Startwert): 1 - 6000 / 10000 = 0,4. Ohne Sparplan: 1 - 5000 / 10000 = 0,5.
  d <- data.frame(date = as.Date(c("2021-01-29", "2021-02-01", "2021-02-02")), A = c(100, 50, 100))
  st <- create_strategy(A = asset_config(asset_class = "etf"))
  r_twr <- simulation(d, st, dca = dca_plan(1000, 1, skip = TRUE))
  r_dep <- simulation(d, st, dca = dca_plan(1000, 1, skip = TRUE, drawdown = "worth"))
  r_ein <- simulation(d, st)
  dd <- function(r) r$drawdowns[as.Date(r$dates) %in% d$date]   # Handelstage (das Wochenende ist aufgefüllt)
  tabelle("Drawdown-Grundlage",
    wert(dd(r_twr), c(0, 0.5, 0), quelle = "twr_index (Standard mit Sparplan)", tol = 1e-15),
    wert(dd(r_dep), c(0, 0.4, 0), quelle = "Depotwert mit Einzahlungen", tol = 1e-15),
    wert(dd(r_ein), c(0, 0.5, 0), quelle = "Einmalanlage: Depotwert", tol = 1e-15),
    wert(r_twr$statistics$calmar, r_twr$ttwror / 0.5, quelle = "Calmar mit ttwror", tol = 1e-14),
    wert(r_dep$statistics$calmar, r_dep$cagr / 0.4, quelle = "Calmar mit cagr", tol = 1e-14),
    pruef(expect_error(dca_plan(1000, 1, drawdown = "x"), "drawdown"), quelle = "Auswahl twr_index/worth"))
  # Abschneiden vor der ersten Rate ändert die Drawdowns der Tage davor nicht (Grundlage nach der Einstellung)
  d2 <- data.frame(date = werktage("2021-01-04", 30)); d2$A <- 100 * (1 + 0.1 * sin(seq_len(30)))
  v <- simulation(d2, st, dca = dca_plan(500, 1, skip = TRUE))
  k <- simulation(d2[1:15, ], st, dca = dca_plan(500, 1, skip = TRUE))
  tabelle("Drawdown-Grundlage, Abschneiden",
    ident(v$drawdowns[seq_along(k$drawdowns)], k$drawdowns, quelle = "erste Rate erst im Februar"))
})

test_that("Hinweis ohne Basiszins und eigener Steuersatz über einen Pfad", {
  d <- data.frame(date = werktage("2021-01-04", 30)); d$A <- 100; d$G <- 100
  hinweis <- function(expr) {
    m <- character(0)
    suppressWarnings(withCallingHandlers(expr, message = function(e) {
      m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage")
    }))
    any(grepl("ohne Basiszins", m))
  }
  fonds <- create_strategy(A = asset_config(asset_class = "etf"))
  gold <- create_strategy(G = asset_config(asset_class = "etc", deliverable = TRUE))
  st <- create_strategy(A = asset_config(asset_class = "etf", trading = "bnh"))
  tabelle("Hinweis ohne Basiszins",
    bed(hinweis(simulation(d, fonds, tax = tax_profile())), quelle = "Fonds ohne base_rate"),
    bed(!hinweis(simulation(d, fonds, tax = tax_profile(base_rate = 2.29))), quelle = "mit base_rate"),
    bed(!hinweis(simulation(d, gold, tax = tax_profile())), quelle = "ohne Investmentfonds"))
  # param_search hält den Fehler eines Kandidaten in der Spalte error fest (die übrigen rechnen)
  ps <- leise(param_search(d, space = list(tax.church_tax = c(0, 9)), strategy = st,
                           sim_args = list(tax = tax_profile(rate = 20, base_rate = 0)), cores = 1L))
  tabelle("Eigener Steuersatz über einen Pfad",
    bed(is.na(ps$results$error[1]), quelle = "church_tax = 0: eigener Satz gilt"),
    bed(grepl("rate und church_tax", ps$results$error[2]), quelle = "wie tax_profile(rate = 20, church_tax = 9)"),
    pruef(expect_error(tax_profile(rate = 20, church_tax = 9), "rate und church_tax"), quelle = "direkter Aufruf"))
})

test_that("Grenzfälle der Steuerrechnung", {
  # Spekulationsfrist (§ 23 Abs. 1 Nr. 2 EStG, Frist nach §§ 187, 188 Abs. 3 BGB): Kauf am 29.02.2024, die Frist endet
  # am 28.02.2025 (kein 29.02.). Verkauf am 28.02.2025 steuerpflichtig, am 03.03.2025 frei.
  for (ende in c("2025-02-28", "2025-03-03")) {
    d <- data.frame(date = c(as.Date("2024-02-29"), as.Date(ende))); d$G <- c(100, 150)
    st <- create_strategy(G = asset_config(asset_class = "etc", deliverable = TRUE))
    r <- leise(simulation(d, st, liquidate = TRUE,
                          tax = tax_profile(private_sale_threshold = 0, income = income_rate(marginal_rate = 40))))
    tabelle(sprintf("Spekulationsfrist, Verkauf %s", ende),
      wert(r$tax_report$total_taxes_paid, if (ende == "2025-02-28") 5000 * 0.40 else 0,
           quelle = "§ 23 EStG: Gewinn 5000, Grenzsteuersatz 40 % (income_rate ohne Soli, soli_rate = 0)", tol = 1e-12))
  }
  # Zwangsverkauf für die Vorabpauschale mit VP auf den Lots: 100 Stück zu 100 am 27.12.2021, Kurs am 31.12. 110,
  # Basiszins 2,5 %: VP = min(0,7 * 2,5 % * 100, 10) * 100 / 12 = 175 / 12 (§ 18 Abs. 1 InvStG, Erwerb im Dezember:
  # elf Zwölftel weniger nach § 18 Abs. 2 InvStG), Steuer r VP. Am ersten Handelstag 2022 wird so viel verkauft, dass
  # der Erlös nach eigener Steuer die Steuer deckt: je Stück Gewinn 10 minus VP v = 1,75 / 12 (§ 19 Abs. 1 Satz 3
  # InvStG), Erlös 110 - r (10 - v) -> n = r VP / (110 - r (10 - v)); danach kein Geld übrig.
  d <- data.frame(date = c(werktage("2021-12-27", 5), werktage("2022-01-03", 3)))
  d$A <- ifelse(d$date < as.Date("2021-12-31"), 100, 110)
  st <- create_strategy(A = asset_config(asset_class = "etf"))
  r <- leise(simulation(d, st, start_value = 10000, tax = tax_profile(sparer_pauschbetrag = 0, base_rate = 2.5)))
  vp <- 175 / 12
  nv <- vp * r_satz / (110 - r_satz * (10 - vp / 100))
  z <- zeile(r, "2022-01-03")
  tabelle("Zwangsverkauf mit Vorabpauschale",
    wert(r$report$A$worth[z], (100 - nv) * 110, quelle = "Stück nach dem Zwangsverkauf", tol = 1e-12),
    wert(r$report$A$money[z], 0, quelle = "Erlös deckt die Steuer genau", tol = 1e-9))
  # Rebalancing-Rest an eine Signal-Anlage mit 0 < Bestand <= 1 Stück: Startwert 20000, A (Signal, Kurs 20000, 0,5 Stück)
  # und B je 50 %. Am Rebalancing-Tag im Februar Kurs A 24000 und Sparrate 3000 (je 1500 Geld): A 13500, B 11500,
  # w V = 12500. A gibt 1000 aus dem Geld ab und kauft für den Rest 500 Stücke nach (500 / 24000), B kauft für 1000.
  d <- data.frame(date = werktage("2021-01-25", 10)); d$A <- ifelse(d$date < as.Date("2021-02-01"), 20000, 24000)
  d$B <- 100; d$k <- seq_len(10) == 1L; d$v <- FALSE
  st <- create_strategy(A = asset_config(share = 0.5, trading = "signal", signal_buy = "k", signal_sell = "v"),
                        B = asset_config(share = 0.5))
  r <- simulation(d, st, start_value = 20000, dca = dca_plan(3000, 1, skip = TRUE),
                  rebalance = rebalance_plan(start = "2021-02-01", skip = FALSE))
  z <- zeile(r, "2021-02-01")
  tabelle("Rebalancing-Rest an Signal-Anlage mit Bruchteil-Bestand",
    wert(r$report$A$money[z], 0, quelle = "Rest nachgekauft", tol = 1e-9),
    wert(r$report$A$worth[z], 12500, quelle = "w V", tol = 1e-9),
    wert(r$report$B$total[z], 12500, quelle = "w V", tol = 1e-9))
  # Erstattung über die Günstigerprüfung bis genau 0: persönlicher Satz 0 -> die ganze Abgeltungsteuer kommt zurück.
  d <- data.frame(date = werktage("2021-03-01", 6)); d$A <- c(rep(100, 5), 150)
  st <- create_strategy(A = asset_config(asset_class = "certificate"))
  r <- leise(simulation(d, st, liquidate = TRUE, tax = tax_profile(guenstigerpruefung = TRUE, sparer_pauschbetrag = 0,
                                                                   income = income_rate(marginal_rate = 0))))
  tabelle("Erstattung bis 0", ident(r$tax_report$total_taxes_paid, 0, quelle = "Günstigerprüfung mit Satz 0"))
})

test_that("Vorabpauschale zweier Anlagen aus dem Geld der ersten", {
  # Ganze Stücke, Kauf am 27.12.2021: A 1 Stück zu 9000 (1000 Geld bleiben), B 100 Stück zu 100 (kein Geld); Kurse am
  # 31.12. 9900 und 110, Basiszins 2,5 %. VP (§ 18 Abs. 1, 2 InvStG, Erwerb im Dezember: ein Zwölftel)
  # A 9000 * 0,7 * 2,5 % / 12 = 157,5 / 12, B 175 / 12. A zahlt seine Steuer aus dem eigenen Geld, die von B aus dem
  # freien Geld von A; niemand verkauft: Geld von A am 03.01.2022 1000 - r (157,5 + 175) / 12.
  d <- data.frame(date = c(werktage("2021-12-27", 5), werktage("2022-01-03", 3)))
  alt <- d$date < as.Date("2021-12-31")
  d$A <- ifelse(alt, 9000, 9900); d$B <- ifelse(alt, 100, 110)
  st <- create_strategy(A = asset_config(asset_class = "etf", share = 0.5), B = asset_config(asset_class = "etf", share = 0.5))
  r <- leise(simulation(d, st, start_value = 20000, fractions = FALSE,
                        tax = tax_profile(sparer_pauschbetrag = 0, base_rate = 2.5)))
  tabelle("Vorabpauschale aus dem Geld einer Anlage",
    wert(r$report$A$money[zeile(r, "2022-01-03")], 1000 - r_satz * (157.5 + 175) / 12, quelle = "kein Verkauf", tol = 1e-12))
})

test_that("Gemeinsame Zahlung: eine Anlage mit genug Geld zahlt aus dem eigenen Geld und verkauft nicht", {
  # Ganze Stücke, Kauf am 27.12.2021 mit 30000 zu je einem Drittel: A 1 Stück zu 9995 (5 Geld), B und C je 100 Stück zu
  # 100 (kein Geld); Kurse ab 31.12. 10994,5 bzw. 110, Basiszins 2,5 %, kein Pauschbetrag. VP (§ 18 Abs. 1, 2 InvStG,
  # Erwerb im Dezember: ein Zwölftel) A 9995 * 0,7 * 2,5 % / 12, B und C je 175 / 12; Steuer je r VP. A zahlt aus
  # seinem Geld, der Rest von A (5 - r VP_A) geht an B. B und C müssen verkaufen: je 1 Stück zu 110, Gewinn je
  # 10 - 1,75 / 12 (§ 19 Abs. 1 Satz 3 InvStG), Steuer des Tages-Batch r * 2 * (10 - 1,75 / 12) je zur Hälfte.
  d <- data.frame(date = c(werktage("2021-12-27", 5), werktage("2022-01-03", 3)))
  alt <- d$date < as.Date("2021-12-31")
  d$A <- ifelse(alt, 9995, 10994.5); d$B <- ifelse(alt, 100, 110); d$C <- d$B
  st <- create_strategy(A = asset_config(asset_class = "etf", share = 1/3), B = asset_config(asset_class = "etf", share = 1/3),
                        C = asset_config(asset_class = "etf", share = 1/3))
  r <- leise(simulation(d, st, start_value = 30000, fractions = FALSE,
                        tax = tax_profile(sparer_pauschbetrag = 0, base_rate = 2.5)))
  z <- zeile(r, "2022-01-03")
  vp_a <- 9995 * 0.7 * 0.025 / 12; vp_b <- 175 / 12; g <- 10 - 1.75 / 12
  tabelle("Gemeinsame Zahlung aus dem eigenen Geld",
    wert(r$report$A$worth[z], 10994.5, quelle = "A verkauft nicht", tol = 1e-12),
    wert(r$report$A$money[z], 0, quelle = "A zahlt seine VP, sein Rest zahlt einen Teil der VP von B", tol = 1e-9),
    wert(r$report$B$money[z], 110 - r_satz * g - (r_satz * vp_b - (5 - r_satz * vp_a)), quelle = "Handrechnung", tol = 1e-12),
    wert(r$report$C$money[z], 110 - r_satz * g - r_satz * vp_b, quelle = "Handrechnung", tol = 1e-12),
    wert(r$tax_report$total_taxes_paid, r_satz * (vp_a + 2 * vp_b + 2 * g), quelle = "VP rund 11,54 und Verkäufe von B und C",
         tol = 1e-12))
})

test_that("Vorabpauschale zweier Fonds: nur eine Anlage muss verkaufen, Zahlung je Anlage", {
  # Ganze Stücke, Kauf am 27.12.2021 mit 33812: A 26005 -> 1 Stück zu 26000 (Geld 5), B 7807 -> 78 Stück zu 100
  # (Geld 7); Kurse ab 31.12. 28600 bzw. 110, Basiszins 2,5 %, kein Pauschbetrag. VP (§ 18 Abs. 1, 2 InvStG, Erwerb im
  # Dezember: ein Zwölftel) A 26000 * 0,7 * 2,5 % / 12, Steuer r VP_A = 10,0005; B 7800 * 0,7 * 2,5 % / 12 = 11,375,
  # Steuer 3,0002. A zahlt 5 aus dem eigenen Geld und den Rest aus dem Geld von B (dort bleiben 7 - (r VP_A - 5));
  # B zahlt diesen Rest selbst und verkauft für den Fehlbetrag 1 Stück zu 110: Gewinn 10 - 11,375 / 78 (§ 19 Abs. 1
  # Satz 3 InvStG), Steuer r g. Nur B verkauft, daher zahlt jede Anlage für sich: die Zahlung von A steht in den
  # Details vor der Festsetzung von B (gemeinsamer Weg erst, wenn mindestens zwei Anlagen verkaufen müssten).
  d <- data.frame(date = c(werktage("2021-12-27", 5), werktage("2022-01-03", 3)))
  alt <- d$date < as.Date("2021-12-31")
  d$A <- ifelse(alt, 26000, 28600); d$B <- ifelse(alt, 100, 110)
  st <- create_strategy(A = asset_config(asset_class = "etf", share = 26005 / 33812),
                        B = asset_config(asset_class = "etf", share = 7807 / 33812))
  o <- utils::capture.output(r <- leise(simulation(d, st, start_value = 33812, fractions = FALSE, details = TRUE,
                                                   tax = tax_profile(sparer_pauschbetrag = 0, base_rate = 2.5))),
                             type = "output")
  z <- zeile(r, "2022-01-03")
  x_a <- r_satz * 26000 * 0.7 * 0.025 / 12; x_b <- r_satz * 7800 * 0.7 * 0.025 / 12; g <- 10 - 11.375 / 78
  i_a <- grep("Zahlung Vorabpauschale 5.00 EUR für A aus dem Geldbestand von B", o, fixed = TRUE)
  i_b <- grep("Vorabpauschale B (festgesetzt 2021-12-31)", o, fixed = TRUE)
  tabelle("Vorabpauschale, nur B verkauft",
    wert(r$report$A$worth[z], 28600, quelle = "A verkauft nicht", tol = 1e-12),
    wert(r$report$A$money[z], 0, quelle = "A zahlt 5 selbst, den Rest zahlt B", tol = 1e-9),
    wert(r$report$B$worth[z], 77 * 110, quelle = "B verkauft 1 Stück", tol = 1e-12),
    wert(r$report$B$money[z], 110 - r_satz * g - (x_b - (7 - (x_a - 5))), quelle = "Handrechnung", tol = 1e-12),
    wert(r$tax_report$total_taxes_paid, x_a + x_b + r_satz * g, quelle = "Steuer der VP 13,00 und Verkauf von B", tol = 1e-12),
    bed(length(i_a) == 1L && length(i_b) == 1L && i_a < i_b, quelle = "Zahlung je Anlage nacheinander"))
})

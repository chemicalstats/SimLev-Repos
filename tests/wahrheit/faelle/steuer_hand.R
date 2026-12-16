# Steuer (SIM): Handrechnung je Buchung für Mehranlagenfälle. Satz r = 25 % Kapitalertragsteuer + 5,5 % Soli = 26,375 %
# (§ 32d Abs. 1 EStG, § 4 SolZG); Fonds mit Teilfreistellung 0 (§ 20 InvStG). Schranke: absolut ≤ 1e-12 × Depotwert.
# Fälle: (1) Reihenfolge und Tages-Batch, (2) Vorabpauschale zweier Fonds ohne Geld = gemeinsame Zahlung,
# (3) Geldzinsen als Kapitalertrag, (4) Depotgebühr aus Geld und durch Verkauf, (5) Rebalancing mit Steuer als Fixpunkt.
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
r_satz <- 0.26375
werktage <- function(von, bis) { d <- seq(as.Date(von), as.Date(bis), by = "day"); d[!format(d, "%u") %in% c("6", "7")] }
fonds <- function(...) asset_config(partial_exemption = 0, ...)
pruef <- function(id, was, ist, soll, s) melde(id, was, zahl(ist), zahl(soll), isTRUE(abs(ist - soll) <= 1e-12 * s))
verk <- function(r, a) r$trades[[a]]$sells
perm <- function(v) if (length(v) <= 1) list(v) else do.call(c, lapply(seq_along(v), function(i) lapply(perm(v[-i]), function(p) c(v[i], p))))

# (1) drei Fonds je 10 000 EUR (100 Stück zu 100), am letzten Tag liquidiert: A +5 000, B −2 000, C +2 000. Tages-Batch:
# Saldo 5 000, minus Pauschbetrag 1 000 (§ 20 Abs. 9 EStG) = 4 000, Steuer 4 000 r = 1 055; getragen von den Gewinnen
# anteilig: A 5/7, C 2/7. Endwert 15 000 + 8 000 + 12 000 − 1 055. Gleich für jede Reihenfolge der Anlagen.
d <- werktage("2021-03-01", "2021-03-08"); n <- length(d)
D <- data.frame(date = d, A = c(rep(100, n - 1), 150), B = c(rep(100, n - 1), 80), C = c(rep(100, n - 1), 120))
for (o in perm(c("A", "B", "C"))) {
  l <- lapply(o, function(a) fonds(share = 1 / 3)); names(l) <- o
  r <- q(simulation(D[c("date", o)], do.call(create_strategy, l), start_value = 30000, tax = tax_profile(base_rate = 0), liquidate = TRUE))
  tag <- paste(o, collapse = "")
  pruef("SIM-STEUER-1", paste(tag, "Steuer gesamt"), r$tax_report$total_taxes_paid, 4000 * r_satz, 3e4)
  pruef("SIM-STEUER-1", paste(tag, "Endwert"), tail(r$worth, 1), 35000 - 4000 * r_satz, 3e4)
  for (a in c("A", "B", "C")) { v <- verk(r, a)[[1]]; g <- c(A = 5000, B = -2000, C = 2000)[[a]]; s <- c(A = 5 / 7, B = 0, C = 2 / 7)[[a]] * 4000 * r_satz
    pruef("SIM-STEUER-1", paste(tag, a, "Gewinn"), v$event_gain, g, 3e4); pruef("SIM-STEUER-1", paste(tag, a, "Steuer"), v$event_taxes, s, 3e4) }
}

# (2) zwei Fonds je 100 Stück zu 100, Kurs 110 ab 1.7.2021, Basiszins 2 %: Vorabpauschale je Stück
# min(100 · 0,7 · 0,02, 110 − 100) = 1,4 (§ 18 Abs. 1 InvStG, Kauf im Januar: kein Zwölftel weniger), gilt am ersten Werktag
# 2022 als zugeflossen (§ 18 Abs. 3). Je Fonds Steuer 140 r = 36,925, kein Geld: beide müssen verkaufen (gemeinsame Zahlung).
# Gewinn je verkauftem Stück 110 − 100 − 1,4 = 8,6 (§ 19 Abs. 1 Satz 3 InvStG); Erlös S deckt Steuer auf Vorabpauschale und
# auf den eigenen Verkaufsgewinn im selben Tages-Batch: S = 36,925 + r · 8,6/110 · S, also S = 36,925 / (1 − r · 8,6/110).
d <- werktage("2021-01-04", "2022-01-14"); D <- data.frame(date = d, A = ifelse(d >= as.Date("2021-07-01"), 110, 100)); D$B <- D$A
for (o in list(c("A", "B"), c("B", "A"))) {
  l <- lapply(o, function(a) fonds(share = 0.5)); names(l) <- o
  r <- q(simulation(D[c("date", o)], do.call(create_strategy, l), start_value = 20000, tax = tax_profile(base_rate = 2, sparer_pauschbetrag = 0)))
  S <- 140 * r_satz / (1 - r_satz * 8.6 / 110); tag <- paste(o, collapse = "")
  pruef("SIM-STEUER-2", paste(tag, "Steuer gesamt"), r$tax_report$total_taxes_paid, 2 * S, 2e4)
  for (a in c("A", "B")) { v <- verk(r, a)
    melde("SIM-STEUER-2", paste(tag, a, "Verkäufe und Tag"), sprintf("%d, %s", length(v), if (length(v)) format(v[[1]]$event_date) else "–"), "1, 2022-01-03",
          length(v) == 1 && identical(format(v[[1]]$event_date), "2022-01-03"))
    if (length(v)) { pruef("SIM-STEUER-2", paste(tag, a, "Stückzahl"), v[[1]]$asset_count, S / 110, 2e4)
                     pruef("SIM-STEUER-2", paste(tag, a, "Gewinn (nach angerechneter Vorabpauschale)"), v[[1]]$event_gain, S / 110 * 8.6, 2e4)
                     pruef("SIM-STEUER-2", paste(tag, a, "Steuer auf den Verkaufsgewinn"), v[[1]]$event_taxes, r_satz * S / 110 * 8.6, 2e4) } }
}

# (3) Geldzinsen: A kauft (Kurs 100 fest), B ist eine Signal-Anlage ohne Kaufsignal (10 000 EUR Geld). cash_rate 3 %:
# Geld wächst je Kalendertag mit f = 1,03^(1/365,25). Zinsen am 31.12.2021 (361 Tage ab 4.1.) und am letzten Tag
# 30.6.2022 (181 Tage) als Kapitalertrag (§ 20 Abs. 1 Nr. 7 EStG), Pauschbetrag 100 je Jahr, Steuer aus dem Geld von B.
d <- werktage("2021-01-04", "2022-06-30"); D <- data.frame(date = d, A = 100, kb = FALSE, ks = FALSE)
st <- create_strategy(A = fonds(share = 0.5), B = asset_config(share = 0.5, trading = "signal", signal_buy = "kb", signal_sell = "ks"))
D$B <- 100
r <- q(simulation(D, st, start_value = 20000, cash_rate = 3, tax = tax_profile(base_rate = 0, sparer_pauschbetrag = 100)))
f <- 1.03^(1 / 365.25); Z1 <- 10000 * (f^361 - 1); T1 <- r_satz * max(0, Z1 - 100); M1 <- 10000 + Z1 - T1
Z2 <- M1 * (f^181 - 1); T2 <- r_satz * max(0, Z2 - 100); M2 <- M1 + Z2 - T2
i1 <- which(r$dates == as.Date("2021-12-31"))
pruef("SIM-STEUER-3", "Geld B am 31.12.2021 nach Steuer", r$report$B$money[i1], M1, 2e4)
pruef("SIM-STEUER-3", "Geld B am 30.6.2022 nach Steuer", tail(r$report$B$money, 1), M2, 2e4)
pruef("SIM-STEUER-3", "Steuer gesamt", r$tax_report$total_taxes_paid, T1 + T2, 2e4)
pruef("SIM-STEUER-3", "Endwert", tail(r$worth, 1), 10000 + M2, 2e4)

# (4) Depotgebühr 50 EUR je Jahr (§ 20 Abs. 9 EStG: mindert keine Steuer). (a) aus Geld: A 15 000 EUR in Fonds (Kurs 100
# fest), B Signal-Anlage mit 5 000 EUR Geld; 31.12.2019 und 31.12.2020 je 50, letztes angebrochenes Jahr bis 30.6.2021
# anteilig 181/365 am letzten Tag. (b) durch Verkauf: B nur 30 EUR Geld, A steigt auf 120 (Gewinn 20 je Stück);
# am 31.12.2019 zahlt B 30, der Rest 20 kommt aus dem Verkauf von q Stück A mit 120 q = 20 + r · 20 q (Pauschbetrag 0).
d <- werktage("2019-01-01", "2021-06-30"); D <- data.frame(date = d, A = 100, B = 100, kb = FALSE, ks = FALSE)
st <- create_strategy(A = fonds(share = 0.75), B = asset_config(share = 0.25, trading = "signal", signal_buy = "kb", signal_sell = "ks"))
r <- q(simulation(D, st, start_value = 20000, costs = sim_costs(custody_fee = 50), tax = tax_profile(base_rate = 0)))
for (z in list(c("2019-12-31", 4950), c("2020-12-31", 4900))) pruef("SIM-STEUER-4", paste("Geld B am", z[1]), r$report$B$money[r$dates == as.Date(z[1])], as.numeric(z[2]), 2e4)
pruef("SIM-STEUER-4", "Geld B am 30.6.2021 (anteilig 181/365)", tail(r$report$B$money, 1), 4900 - 50 * 181 / 365, 2e4)
pruef("SIM-STEUER-4", "Steuer gesamt (Gebühr mindert nichts)", r$tax_report$total_taxes_paid, 0, 2e4)
d <- werktage("2019-01-01", "2019-12-31"); D <- data.frame(date = d, A = ifelse(d >= as.Date("2019-07-01"), 120, 100), B = 100, kb = FALSE, ks = FALSE)
st <- create_strategy(A = fonds(share = 0.997), B = asset_config(share = 0.003, trading = "signal", signal_buy = "kb", signal_sell = "ks"))
r <- q(simulation(D, st, start_value = 10000, costs = sim_costs(custody_fee = 50), tax = tax_profile(base_rate = 0, sparer_pauschbetrag = 0)))
qa <- 20 / (120 - 20 * r_satz); v <- verk(r, "A")
melde("SIM-STEUER-4", "Verkäufe A und Tag", sprintf("%d, %s", length(v), if (length(v)) format(v[[1]]$event_date) else "–"), "1, 2019-12-31",
      length(v) == 1 && identical(format(v[[1]]$event_date), "2019-12-31"))
if (length(v)) { pruef("SIM-STEUER-4", "Stückzahl A", v[[1]]$asset_count, qa, 1e4); pruef("SIM-STEUER-4", "Gewinn A", v[[1]]$event_gain, 20 * qa, 1e4) }
pruef("SIM-STEUER-4", "Steuer gesamt", r$tax_report$total_taxes_paid, r_satz * 20 * qa, 1e4)
pruef("SIM-STEUER-4", "Geld B nach der Gebühr", r$report$B$money[r$dates == as.Date("2019-12-31")], 0, 1e4)

# (5) Rebalancing mit Steuer als Fixpunkt, drei Fonds je 1/3, Start 30 000 (je 100 Stück zu 100); A verdoppelt sich
# (H_A = 20 000, TS = 40 000). Danach hat jede Anlage V/3; A verkauft H_A − V/3 mit Gewinnanteil 1/2, Steuer
# X = k (H_A − V/3), k = r/2; aus V = TS − X folgt V = (TS − k H_A) / (1 − k/3). Gleich für jede Reihenfolge.
d <- werktage("2021-01-04", "2021-03-12"); n <- length(d); D <- data.frame(date = d, A = c(rep(100, 20), rep(200, n - 20)), B = 100, C = 100, ev = seq_len(n) == 31L)
k <- r_satz / 2; V <- (40000 - k * 20000) / (1 - k / 3)
for (o in perm(c("A", "B", "C"))) {
  l <- lapply(o, function(a) fonds(share = 1 / 3)); names(l) <- o; tag <- paste(o, collapse = "")
  r <- q(simulation(D[c("date", o, "ev")], do.call(create_strategy, l), start_value = 30000, rebalance = rebalance_plan(event_col = "ev", event_mode = "replace", skip = TRUE),
                    tax = tax_profile(sparer_pauschbetrag = 0, base_rate = 0)))
  z <- which(r$dates == d[31])
  for (a in c("A", "B", "C")) pruef("SIM-STEUER-5", paste(tag, a, "Wert nach dem Rebalancing"), r$report[[a]]$total[z], V / 3, 4e4)
  pruef("SIM-STEUER-5", paste(tag, "Steuer"), r$tax_report$total_taxes_paid, 40000 - V, 4e4)
  v <- verk(r, "A"); if (length(v)) pruef("SIM-STEUER-5", paste(tag, "Verkauf A Gewinn"), v[[1]]$event_gain, (20000 - V / 3) / 2, 4e4)
}

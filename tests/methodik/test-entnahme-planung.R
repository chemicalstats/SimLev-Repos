# test-entnahme-planung.R
# Entnahme und Planung (seit 1.7.0): Basiszins vom Jahresanfang, Regel hebeler im letzten Planjahr, Sicherheits-
# aequivalent gescheiterter Pfade, nominale Betraege, Zielplanung mit spaeten Entnahmen, Knock-out im Hebelvergleich,
# ganze Bausteine als Listenelement im Raster von sensitivity_grid (seit 1.7.1), einzelner Baustein und Bausteinspalte
# als Kurztext (seit 1.7.1), Gleichstand in withdrawal_max_rate,
# Liquidation im Sparplan-Vergleich, Lots mit negativem Geldrest und Druck der Entnahme. Sollwerte aus Handrechnung,
# Gesetz und geschlossener Loesung (Herleitung je Test), ohne Blick in den Code.
testthat::local_edition(3)

meldungen <- function(expr) {
  m <- character(0); w <- character(0)
  r <- withCallingHandlers(expr,
                           message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") },
                           warning = function(e) { w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning") })
  list(r = r, m = m, w = w)
}

test_that("Vorabpauschale der Entnahme mit dem Basiszins vom Jahresanfang (Paragraf 18 Abs. 4 InvStG)", {
  # Ein Planjahr in Monaten, Rendite 0,5 % je Monat, Start 1 Mio., Konsum ganz aus income (kein Verkauf im Jahr).
  # Basiszins Januar 2 %, Februar bis Dezember 5 %. Gesetz: VP = Basiszins vom Jahresanfang x 0,7 x Wert am
  # Jahresanfang = 0,02 x 0,7 x 1e6 = 14 000 (Deckel Wertzuwachs 1,005^12 - 1 = 6,17 %, greift nicht); Teilfreistellung
  # 30 % -> 9 800; Pauschbetrag 1 000 -> 8 800; Steuer 26,375 % -> 2 321,00. Mit dem Dezemberwert waeren es
  # 0,05 x 0,7 x 1e6 = 35 000 -> 24 500 - 1 000 = 23 500 x 0,26375 = 6 198,125.
  R <- matrix(1.005, 12, 1)
  inc <- list(list(start = 1, amount = 1e6))
  sim <- function(B) suppressMessages(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1e6,
                                                            frequency = "month", tax = tax_profile(), base_rate = B, income = inc))
  expect_equal(sim(matrix(c(2, rep(5, 11)), 12, 1))$paths$taxes, 2321, tolerance = 1e-12)
  expect_equal(sim(matrix(2, 12, 1))$paths$taxes, 2321, tolerance = 1e-12)
  expect_equal(sim(matrix(c(5, rep(2, 11)), 12, 1))$paths$taxes, 6198.125, tolerance = 1e-12)
})

test_that("hebeler entnimmt im letzten Planjahr hoechstens das Depot und scheitert dort nicht", {
  # Start 100, drei Jahre, Renditen 1; 0,5; 1, exp_return 0, Glaettung 75 %: Jahr 1 Annuitaet 100 / 3 = 33,33;
  # Jahr 2 Depot 66,67, Annuitaet 66,67 / 2 = 33,33, Entnahme 0,75 x 33,33 + 0,25 x 33,33 = 33,33; Jahr 3 Depot
  # (66,67 - 33,33) x 0,5 = 16,67, geglaettet 0,75 x 33,33 + 0,25 x 16,67 = 29,17 > Depot -> hoechstens 16,67 = 100 / 6.
  a <- meldungen(withdrawal_simulation(matrix(c(1, 0.5, 1), 3, 1), withdrawal_rule("hebeler", exp_return = 0, smoothing = 75),
                                       start_value = 100))$r
  expect_equal(as.vector(a$planned), c(100 / 3, 100 / 3, 100 / 6), tolerance = 1e-14)
  expect_equal(as.vector(a$spending), c(100 / 3, 100 / 3, 100 / 6), tolerance = 1e-14)
  expect_true(a$paths$success)
  expect_equal(a$paths$terminal_real, 0)
})

test_that("ce_spending ist NA fuer gescheiterte Pfade, mit Hinweis", {
  # Konstante Entnahme 50 von 100: mit Rendite 1 reicht das Depot nur zwei Jahre (Pfad 1 scheitert), mit Rendite 2
  # waechst es jedes Jahr von 50 auf 100 (Pfad 2 traegt). Konstanter Konsum c hat das Sicherheitsaequivalent c.
  a <- meldungen(withdrawal_simulation(matrix(c(1, 1, 1, 2, 2, 2), 3, 2), withdrawal_rule("constant", rate = 50),
                                       start_value = 100))
  expect_equal(a$r$paths$success, c(FALSE, TRUE))
  expect_equal(a$r$paths$ce_spending, c(NA, 50))
  expect_length(grep("ce_spending", a$m), 1L)
})

test_that("ohne Inflation: Hinweis und Beschriftung nominal, Zahlen gleich", {
  R <- matrix(c(1.05, 0.97, 1.08, 1.02), 4, 1)
  a <- meldungen(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1000))
  b <- meldungen(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1000, inflation = 2))
  expect_length(grep("nominal", a$m), 1L); expect_length(grep("nominal", b$m), 0L)
  expect_true(a$r$nominal); expect_false(b$r$nominal)
  expect_match(paste(capture.output(print(a$r)), collapse = "\n"), "nominal (inflation = 0)", fixed = TRUE)
  expect_match(paste(capture.output(print(b$r)), collapse = "\n"), "real, in Startkaufkraft", fixed = TRUE)
  c0 <- suppressMessages(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1000, inflation = 0))
  expect_identical(a$r$paths, c0$paths)
})

test_that("planning_goal: Obergrenze des Rasters aus den Zahlungen bei spaeten Entnahmen", {
  # Deterministisch (eine Szenariozeile R): Start 10 000, 30 Einzahlungen 12 000, dann 30 Entnahmen 60 000, je zu
  # Periodenbeginn. R = 1,05: Vermoegen nach der Sparphase 10 000 x 1,05^30 + 12 000 x 1,05 (1,05^30 - 1) / 0,05 =
  # 880 349, Barwert der Entnahmen 60 000 x 1,05 (1 - 1,05^-30) / 0,05 = 968 464 -> Ruin sicher, Wahrscheinlichkeit 0.
  # R = 1,06: 1 063 055 gegen 875 443 -> Ziel sicher, Wahrscheinlichkeit 1. Raster bis 20 x Summe der Entnahmen = 3,6e7.
  cf <- c(rep(12000, 30), rep(-60000, 30))
  a <- meldungen(planning_goal(matrix(1.05, 1, 1), 10000, 0, 60, contributions = cf, n_grid = 301, n_sim = 100, seed = 1))
  expect_equal(a$r$probability, 0)
  expect_lt(a$r$probability_dp, 1e-3); expect_lt(unname(a$r$static), 1e-3)
  expect_equal(max(a$r$grid), 20 * 30 * 60000, tolerance = 1e-14)
  expect_length(grep("Szenariozeilen", a$w), 1L)
  b <- meldungen(planning_goal(matrix(1.06, 1, 1), 10000, 0, 60, contributions = cf, n_grid = 301, n_sim = 100, seed = 1))
  expect_equal(b$r$probability, 1)
  expect_gt(b$r$probability_dp, 1 - 1e-3); expect_gt(unname(b$r$static), 1 - 1e-3)
  # reiner Sparplan: Obergrenze wie bisher 20 x max(goal, start) = 20 x 150 = 3000
  set.seed(3); R <- matrix(exp(rnorm(300, 0.03, 0.1)), 150, 2)
  p <- meldungen(planning_goal(R, 100, 150, 5, contributions = 10, n_grid = 41, n_sim = 200, seed = 2))
  expect_equal(max(p$r$grid), 3000, tolerance = 1e-14)
  expect_length(grep("Szenariozeilen", p$w), 0L)
  expect_match(paste(capture.output(print(p$r)), collapse = "\n"), "Simulationsfehler", fixed = TRUE)
})

test_that("sensitivity_leverage: Knock-out mit cagr -1, ausgenommen; Sharpe-Hebel am Rand mit Hinweis", {
  # Ein Tag mit -45 %: Hebel 3 und 4 verlieren an diesem Tag 135 bzw. 180 % (Totalverlust), Hebel 1 und 2 nicht.
  set.seed(11); n <- 700
  r <- rnorm(n, 3e-4, 0.01); r[350] <- -0.45
  d <- data.frame(date = seq(as.Date("2015-01-01"), by = "day", length.out = n), idx = 100 * cumprod(1 + r))
  a <- meldungen(sensitivity_leverage(d, "idx", leverages = c(1, 2, 3, 4), cores = 1))
  expect_equal(a$r$knockout, c(FALSE, FALSE, TRUE, TRUE))
  expect_equal(a$r$cagr[3:4], c(-1, -1))
  expect_true(attr(a$r, "optimal")[["cagr"]] %in% c(1, 2))
  expect_length(grep("Knock-out", a$w), 1L)
  # Sharpe-Hebel: SR(L) etwa a + b / L mit b proportional zu Zins - TER - risikoloser Zins; Zins 3 % ohne Kosten
  # -> b > 0, die Sharpe Ratio faellt im Hebel, Optimum am unteren Rand (1) mit Hinweis
  d2 <- data.frame(date = d$date, idx = 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)))
  b <- meldungen(sensitivity_leverage(d2, "idx", leverages = c(1, 1.5, 2), rate = 3, cores = 1))
  expect_equal(attr(b$r, "optimal")[["sharpe"]], 1)
  expect_length(grep("am Rand des Rasters", b$m), 1L)
  expect_false(any(b$r$knockout))
})

test_that("sensitivity_grid: ganze Bausteine als Listenelement wie die Tabelle mit Listenspalte", {
  # Hilfe zu grid: ein ganzer Baustein je Lauf als Listen-Spalte. Die benannte Liste list(tax = list(a, b)) rechnet
  # dieselben Laeufe wie der data.frame mit Listenspalte (Sollwert); NULL laesst den Baustein weg (wie ohne ihn); ein
  # Baustein der falschen Art wird weiter mit der Meldung von simulation() abgelehnt.
  n <- 500
  d <- data.frame(date = seq(as.Date("2015-01-01"), by = "day", length.out = n),
                  A = 100 * cumprod(1 + 5e-4 + 0.01 * sin(seq_len(n) * 0.913)))
  st <- create_strategy(A = asset_config("etf", "bnh"))
  gr <- function(g) suppressWarnings(suppressMessages(sensitivity_grid(d, st, g, sim_args = list(liquidate = TRUE),
                                                                       cores = 1)))
  spalte <- function(k, v) { t <- data.frame(x = seq_along(v)); t[[k]] <- v; t$x <- NULL; t }
  tp <- list(tax_profile(), tax_profile(church_tax = 9))
  a <- gr(list(tax = tp))
  expect_identical(a, gr(spalte("tax", tp)))
  expect_true(a$cagr[1] > a$cagr[2])   # Kirchensteuer mindert die Rendite: beide Bausteine wirken
  sc <- list(NULL, sim_costs(order_fee = 5))
  b <- gr(list(costs = sc))
  expect_identical(b, gr(spalte("costs", sc)))
  expect_identical(b$cagr[1], gr(list(liquidate = TRUE))$cagr)
  falsch <- "tax muss NULL oder ein Objekt aus tax_profile() sein"
  expect_error(gr(list(tax = list(sim_costs()))), falsch, fixed = TRUE)
  expect_error(gr(spalte("tax", list(sim_costs()))), falsch, fixed = TRUE)
  expect_error(gr(list(tax = list())), "sensitivity_grid: Leeres Raster.", fixed = TRUE)   # wie bisher
})

test_that("sensitivity_grid: einzelner Baustein wie die Liste mit einem Element, Bausteinspalte als Kurztext", {
  # Hilfe zu grid und zum Ergebnis: ein Baustein ohne Liste ist ein Rasterpunkt, das Ergebnis gleich dem der Liste mit
  # einem Element. Die Bausteinspalte zeigt den Erzeuger und in Klammern die Felder, die vom Standardbaustein
  # (Erzeuger ohne Argumente; dca_plan und split_rule nur mit ihren Pflichtfeldern, die immer erscheinen) abweichen,
  # als feld=wert in der Reihenfolge der Felder, ", " getrennt; Zahlen wie as.character() (1/3 mit 15 Stellen
  # 0.333333333333333, 1e15 als 1e+15), Texte in "", TRUE/FALSE, Vektoren c(a, b), ein Baustein im Feld geschachtelt;
  # ohne Baustein "". Sollwerte von Hand aus dieser Regel; derselbe Text in Python und Julia.
  n <- 500
  d <- data.frame(date = seq(as.Date("2015-01-01"), by = "day", length.out = n),
                  A = 100 * cumprod(1 + 5e-4 + 0.01 * sin(seq_len(n) * 0.913)), sig = seq_len(n) %% 90 == 0)
  st <- create_strategy(A = asset_config("etf", "bnh"))
  gr <- function(g) suppressWarnings(suppressMessages(sensitivity_grid(d, st, g, sim_args = list(liquidate = TRUE),
                                                                       cores = 1)))
  # Liste einfacher Werte mit fehlendem Element: Text "NA" wie paste(c(20, 500), collapse = "/") bzw. paste(NA);
  # derselbe Text in Python und Julia
  expect_identical(gr(list(splits.thresh = list(c(20, 500), NA)))[["splits.thresh"]], c("20/500", "NA"))
  bs <- list(
    costs = list(NULL, sim_costs(), sim_costs(order_fee = 5), sim_costs(order_fee = 5, dca_fee = 0)),
    dca = list(NULL, dca_plan(100, 1), dca_plan(100, 1, unit = "quarter"), dca_plan(100, 1, days = c(1, 15), skip = TRUE)),
    rebalance = list(NULL, rebalance_plan(), rebalance_plan(unit = "year"), rebalance_plan(thresh = 2.5, event_col = "sig")),
    splits = list(NULL, split_rule(c(20, 500)), split_rule(c(1/3, 1e15))),
    tax = list(NULL, tax_profile(), tax_profile(church_tax = 9),
               tax_profile(base_rate = -0.5, harvest = harvest_rule(loss_pot = FALSE))))
  soll <- list(
    costs = c("", "sim_costs()", "sim_costs(order_fee=5)", "sim_costs(order_fee=5, dca_fee=0)"),
    dca = c("", "dca_plan(value=100, span=1)", "dca_plan(value=100, span=1, unit=\"quarter\")",
            "dca_plan(value=100, span=1, days=c(1, 15), skip=TRUE)"),
    rebalance = c("", "rebalance_plan()", "rebalance_plan(unit=\"year\")", "rebalance_plan(thresh=2.5, event_col=\"sig\")"),
    splits = c("", "split_rule(thresh=c(20, 500))", "split_rule(thresh=c(0.333333333333333, 1e+15))"),
    tax = c("", "tax_profile()", "tax_profile(church_tax=9)",
            "tax_profile(base_rate=-0.5, harvest=harvest_rule(loss_pot=FALSE))"))
  for (k in names(bs)) {
    g <- gr(setNames(list(bs[[k]]), k))
    expect_identical(g[[k]], soll[[k]])
    t <- data.frame(x = seq_along(bs[[k]])); t[[k]] <- bs[[k]]; t$x <- NULL
    expect_identical(gr(t)[[k]], soll[[k]])                                 # Tabellenform gleich
    e <- gr(setNames(list(bs[[k]][[3]]), k))                                # einzelner Baustein ohne Liste
    expect_identical(e, gr(setNames(list(list(bs[[k]][[3]])), k)))
    expect_identical(e, g[3, , drop = FALSE], ignore_attr = TRUE)
    expect_identical(e[[k]], soll[[k]][3])
  }
  # Bausteine als Feld und zweite Rasterspalte: Kurztext je Zeile, die Zahlenspalte bleibt
  m <- gr(list(tax = tax_profile(income = income_rate(42)), start_value = c(1000, 2000)))
  expect_identical(m$tax, rep("tax_profile(income=income_rate(marginal_rate=42))", 2))
  expect_identical(m$start_value, c(1000, 2000))
})

test_that("withdrawal_max_rate: gleiche Gewichte wirken wie keine", {
  # 20 Pfade mit fester Rendite g_i: die Entnahme zu Jahresbeginn traegt genau bis zur Rate 1 / sum(g^-j, j = 0..n-1)
  # (Perfect Withdrawal Rate). Zielquote 0,95 = 19 von 20: die gesuchte Rate ist die zweitkleinste PWR (bis tol).
  g <- 1 + seq(0, 0.038, length.out = 20); n <- 25
  R <- matrix(rep(g, each = n), n, 20)
  pwr <- 100 / vapply(g, function(z) sum(z^-(0:(n - 1))), 0)
  w0 <- suppressMessages(withdrawal_max_rate(R, success = 0.95))
  x <- structure(list(returns = R, inflation = matrix(1, n, 20), frequency = "year", weights = rep(0.1, 20)),
                 class = "withdrawal_paths")
  w1 <- suppressMessages(withdrawal_max_rate(x, success = 0.95))
  expect_equal(as.numeric(w0), sort(pwr)[2], tolerance = 0.005 / sort(pwr)[2])
  expect_identical(as.numeric(w1), as.numeric(w0))
})

test_that("planning_lumpsum_vs_dca mit liquidate und Kosten: Liquidation zaehlt einmal", {
  # Kurs waechst 0,03 % je Tag, Ordergebuehr 5 EUR, ein Monat Einstieg: der Sparplan kauft wie die Einmalanlage einmal
  # am ersten Tag; beide zahlen dieselben Gebuehren (Kauf, Liquidation am Horizont) -> Vorsprung 0.
  d <- data.frame(date = seq(as.Date("2015-01-01"), as.Date("2018-12-31"), by = "day")); d$A <- 100 * 1.0003^(seq_len(nrow(d)) - 1)
  st <- create_strategy(A = asset_config("etf", "bnh"))
  a <- suppressWarnings(suppressMessages(planning_lumpsum_vs_dca(d, st, amount = 10000, months = 1, horizon = 1,
                                                                 sim_args = list(liquidate = TRUE, costs = sim_costs(order_fee = 5)))))
  expect_lt(max(abs(a$advantage)), 1e-12)
  expect_false(any(a$exact))
})

test_that("Lots: negativer Geldrest mindert den aeltesten Lot der wertgroessten Anlage", {
  lots <- function(nl, u, p, v, wv, sv) .Call(SimLev:::C_wd_lots, as.integer(nl), u, p, v, wv, sv, 1e-12, 0L)
  # Eine Anlage, Lots 10 und 5 Stueck zu 1 und 2 EUR, VP 0,5 und 0, Wert 20, Start 18: Anteile 10/15 x 20 = 13,33 und
  # 6,67; Geldrest -2 mindert den aeltesten Lot auf 11,33 (Faktor 0,85: Basis 10 -> 8,5, VP 0,5 -> 0,425).
  a <- lots(2, c(10, 5), c(1, 2), c(0.5, 0), 20, 18)
  expect_equal(a$n, c(34 / 3, 20 / 3), tolerance = 1e-14)
  expect_equal(a$basis, c(8.5, 10), tolerance = 1e-14); expect_equal(a$vp, c(0.425, 0), tolerance = 1e-14)
  # Zwei Anlagen A (Wert 5, ein Lot) und B (Wert 15, Lots 2 und 1 Stueck), Start 10: Rest -10 nimmt den aeltesten Lot
  # von B (2/3 x 15 = 10) ganz; es bleiben A 5 und B 5, Gruppen 0 und 1.
  b <- lots(c(1, 2), c(1, 2, 1), c(1, 1, 1), c(0, 0, 0), c(5, 15), 10)
  expect_equal(b$n, c(5, 5), tolerance = 1e-14); expect_equal(b$basis, c(1, 1)); expect_equal(b$group, c(0L, 1L))
})

test_that("Druck der Entnahme: Konsumzeilen nach Laufzeit, Horizont, SWR ohne PWR, probs, Titel", {
  set.seed(7); R <- matrix(exp(rnorm(25 * 40, 0.04, 0.12)), 25, 40)
  a <- suppressMessages(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1000, inflation = 2))
  s <- summary(a)
  expect_equal(rownames(s$spending_by_year), c("Jahr 1", "Jahr 10", "Jahr 20", "Jahr 25"))
  out <- capture.output(print(a))
  expect_false(any(grepl("Entnahme Jahr 1", out, fixed = TRUE)))
  expect_true(any(grepl("q02.5", capture.output(print(summary(a, probs = c(0.025, 0.5, 0.975)))), fixed = TRUE)))
  expect_error(summary(a, probs = 1.5))
  h <- suppressMessages(withdrawal_simulation(R, withdrawal_rule("constant", rate = 4), start_value = 1000, inflation = 2,
                                              horizon = withdrawal_horizon("uniform", min = 10, max = 25, seed = 1)))
  sh <- summary(h)
  expect_true(any(grepl(sprintf("je Pfad %d bis %d Jahre", min(h$paths$horizon), max(h$paths$horizon)), capture.output(print(h)), fixed = TRUE)))
  expect_equal(tail(rownames(sh$spending_by_year), 1), paste("Jahr", max(h$paths$horizon)))
  Rq <- matrix(exp(rnorm(80 * 10, 0.01, 0.06)), 80, 10)
  q <- meldungen(withdrawal_simulation(Rq, withdrawal_rule("constant", rate = 4), start_value = 1000, frequency = "quarter",
                                       inflation = 2, horizon = withdrawal_horizon("fixed", years = 15)))$r
  sq <- meldungen(summary(q))
  expect_true(is.na(sq$r$swr)); expect_length(sq$w, 0L)
  expect_true(any(grepl("nicht verfügbar", capture.output(print(sq$r)), fixed = TRUE)))
  f <- tempfile(fileext = ".pdf"); grDevices::pdf(f)
  expect_silent(plot(a, main = "Eigener Titel", ylab = "y"))
  grDevices::dev.off(); unlink(f)
  # Rundungsrest eines verzehrten Depots: 1/n bei Rendite 1 in Monaten zahlt im letzten Jahr 12 x Depot / 12
  o <- suppressMessages(withdrawal_simulation(matrix(1, 24, 1), withdrawal_rule("one_over_n"), start_value = 1e6, frequency = "month"))
  expect_identical(o$paths$terminal_real, 0)
})

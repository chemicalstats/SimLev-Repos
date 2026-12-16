# test-konstante-verlaeufe.R
# Reihen ohne Schwankung (seit 1.7.0): eine Prüfung „Standardabweichung der Renditen höchstens 1e-10 je Periode“ mit
# einer Meldung (Funktions- und Spaltenname), Abbruch, wo ein Verfahren dafür nicht definiert ist, sonst NA mit Hinweis;
# Sharpe-Funktionen mit derselben Schwelle; Signale bei Gleichstand (relativ 1e-12) ohne Kauf und Verkauf; RSI ohne
# Kursänderung mit dem Vortageswert, Stochastik auf dem RSI dann 50. Sollwerte aus Handrechnung (Herleitung je Test)
# und aus der Hilfe; Prüfungen als Tabellen (helper-tabelle.R).
testthat::local_edition(3)

leise <- function(expr) suppressWarnings(suppressMessages(expr))
meldungen <- function(expr) {
  m <- character(0)
  r <- withCallingHandlers(expr, message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") },
                           warning = function(w) invokeRestart("muffleWarning"))
  list(r = r, m = m)
}
werktage <- function(n, ab = "2016-01-04") {
  d <- seq(as.Date(ab), by = "day", length.out = (n * 7) %/% 5 + 7)
  d[!(as.POSIXlt(d)$wday %in% c(0, 6))][seq_len(n)]
}
set.seed(4171)
n <- 400
dk <- data.frame(date = werktage(n))
dk$a <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01)); dk$b <- 50 * cumprod(1 + rnorm(n, 2e-4, 0.008))
dk$k <- rep(100, n); dk$g <- 100 * 1.0001^(0:(n - 1))

test_that("RSI (Wilder) ohne Kursänderung: Vortageswert; Stochastik auf dem RSI im flachen Abschnitt 50", {
  # Kurse 100, 101, 102, 101, 103, dann 12 Tage 103; n = 3. Änderungen +1, +1, -1, +2, 0, ...
  # Start: U = mean(1, 1, 0) = 2/3, D = mean(0, 0, 1) = 1/3 -> RSI an Zeile 4 = 100 (2/3) / 1 = 200/3.
  # Zeile 5 (+2): U = (2/3) (2/3) + (1/3) 2 = 10/9, D = (2/3) (1/3) = 2/9 -> RSI = 100 (10/9) / (12/9) = 250/3.
  # Ab Zeile 6 (Änderung 0): U und D je mal 2/3, der Quotient bleibt 250/3 (Vortageswert, Wilder 1978).
  # Stochastik auf dem RSI (n = 3, ohne Glättung): ab Zeile 8 liegen drei gleiche RSI-Werte im Fenster, Spanne 0 ->
  # K = 50 (Hilfe indicator_stochastic: Spanne 0 ergibt 50).
  x <- c(100, 101, 102, 101, 103, rep(103, 12))
  r <- indicator_rsi(x, n = 3)
  st <- indicator_stochastic(x, n = 3, source = "rsi", rsi_n = 3, smooth_k = 1, smooth_d = 1)
  tabelle("RSI im flachen Abschnitt",
    wert(r[4], 200 / 3, quelle = "Handrechnung: 100 (2/3) / (2/3 + 1/3)", tol = 1e-14),
    wert(r[5], 250 / 3, quelle = "Handrechnung: 100 (10/9) / (12/9)", tol = 1e-14),
    ident(r[6:17], rep(r[5], 12), quelle = "Antwort des Nutzers (Vortageswert übernehmen), Wilder 1978"),
    ident(st$k[8:17], rep(50, 10), quelle = "Hilfe indicator_stochastic (Spanne 0: 50)"))
})

test_that("Signale bei Gleichstand: weder Kauf noch Verkauf; der Startzustand des Bausteins bleibt", {
  # Konstanter Kurs: gleitendes Mittel = Kurs (Gleichstand) an jedem Tag -> keine Bedingung, für jede Höhe des Kurses
  # (bis 1.6.6 hing es an der Rundung: Kurs 100, n = 200 ergab 1 Kauf- und 2000 Verkaufstage). Momentum mit Rendite
  # genau 0 und threshold 0: feste Schwelle, Gleichheit kauft wie in der Hilfe (ab Zeile 21: 2180 Tage). Kurs erst
  # steigend, dann flach: im flachen Teil Gleichstand -> der Zustand
  # bleibt investiert (kein Verkaufssignal); simulation() auf konstantem Kurs: ohne Bestand, Endwert = Startwert
  # (Hilfe asset_config: ohne Bestand wartet das Geld auf das Kaufsignal).
  kurs <- rep(100, 2200)
  e1 <- signal_ema(kurs, n = 200); e2 <- signal_ema(kurs / 100, n = 200); s1 <- signal_sma(kurs * 1.2345, n = 50)
  m0 <- signal_momentum(kurs, n = 20)
  y <- c(seq(100, 120, length.out = 60), rep(120, 140))
  sy <- signal_sma(y, n = 20)
  st <- signal_state(sy, initial = FALSE)
  d <- data.frame(date = werktage(300), A = 100)
  d$buy <- signal_sma(d$A, n = 20)$buy; d$sell <- signal_sma(d$A, n = 20)$sell
  res <- leise(simulation(d, create_strategy(A = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell")),
                          start_value = 10000))
  tabelle("Gleichstand der Signale",
    ident(c(sum(e1$buy), sum(e1$sell), sum(e2$buy), sum(e2$sell)), c(0L, 0L, 0L, 0L),
          quelle = "Antwort des Nutzers (Gleichstand = halten), Kurs 100 und 1"),
    ident(c(sum(s1$buy), sum(s1$sell)), c(0L, 0L), quelle = "Antwort des Nutzers (auch signal_sma)"),
    ident(c(sum(m0$buy), sum(m0$sell)), c(2180L, 0L),
          quelle = "Hilfe signal_momentum: Rendite >= threshold kauft (feste Schwelle, kein Gleichstand von Kurs und Mittel)"),
    ident(sum(sy$sell[81:200]), 0L, quelle = "Handrechnung: Mittel der letzten 20 Kurse = 120 ab Zeile 80"),
    bed(all(st[61:200]), quelle = "Zustand nach dem Kauf im Anstieg bleibt im flachen Teil"),
    wert(tail(res$worth, 1), 10000, quelle = "Hilfe asset_config: ohne Kaufsignal kein Bestand", tol = 0))
})

test_that("Sharpe-Funktionen: eine Schwelle sd <= 1e-10 je Periode", {
  # Renditen 1e-3 + s z mit z standardisiert (sd genau 1 bis auf Rundung): s = 1e-11 liegt unter der Schwelle (Abbruch,
  # bis 1.6.6 nur bei Varianz genau 0: sharpe_test gab Sharpe Ratios um 1e8), s = 1e-9 darüber (Rechnung).
  z <- rnorm(300); z <- (z - mean(z)) / stats::sd(z)
  r1 <- 1e-3 + 1e-11 * z; r2 <- 1e-3 + 1e-9 * z; rn <- rnorm(300, 0, 0.01)
  tabelle("Schwelle der Sharpe-Funktionen",
    pruef(expect_error(sharpe_test(r1, rn, frequency = "day"), "Renditen von x ohne Schwankung"), quelle = "Antwort des Nutzers (eine Schwelle sd <= 1e-10)"),
    pruef(expect_error(sharpe_test(rn, r1, frequency = "day"), "Renditen von y ohne Schwankung"), quelle = "Antwort des Nutzers (eine Schwelle sd <= 1e-10)"),
    pruef(expect_error(sharpe_probabilistic(r1), "mit Schwankung"), quelle = "Antwort des Nutzers (eine Schwelle sd <= 1e-10)"),
    pruef(expect_error(sharpe_min_track_record(r1), "mit Schwankung"), quelle = "Antwort des Nutzers (eine Schwelle sd <= 1e-10)"),
    bed(is.finite(sharpe_test(r2, rn, frequency = "day")[["p_value"]]), is.finite(sharpe_probabilistic(r2)),
        quelle = "Standardabweichung 1e-9 über der Schwelle: Rechnung"),
    pruef(expect_error(sharpe_deflated(cbind(r1, rev(r1))), "alle Spalten ohne Schwankung"), quelle = "Schwelle wie bis 1.6.6"))
})

test_that("Abbruch mit Spaltennamen, wo das Verfahren ohne Schwankung nicht definiert ist", {
  # g: Geldmarkt mit festem Zins 0,01 % je Tag (Renditen gleich bis auf Rundung), k: konstanter Kurs. Regel je Gruppe
  # (Antwort des Nutzers): Taktik mit Risikoanlage, Optimierung (max_sharpe, max_diversification, CPCV), Abhängigkeit,
  # Szenarien, Regime, Signal-Analyse brechen mit dem Namen ab; die sichere Anlage der Taktik darf konstant sein.
  tabelle("Abbruch mit Spaltennamen",
    pruef(expect_error(tactical_target_volatility(dk, c(a = 0.6, g = 0.4), safe = "k"), "tactical_target_volatility: Spalte\\(n\\) 'g' ohne Schwankung \\(Standardabweichung der Renditen <= 1e-10 je Periode"),
          quelle = "Antwort des Nutzers (Taktik: Risikoanlage ohne Schwankung)"),
    bed(inherits(leise(tactical_target_volatility(dk, c(a = 0.6, b = 0.4), safe = "k")), "SimLevWeights"),
        quelle = "sichere Anlage ohne Schwankung: still"),
    pruef(expect_error(tactical_conditional_volatility(dk, c(a = 0.5, k = 0.5), safe = "g"), "Spalte\\(n\\) 'k' ohne Schwankung"),
          quelle = "Antwort des Nutzers (Taktik)"),
    pruef(expect_error(portfolio_optimize(dk, c("a", "b", "g"), method = "max_sharpe"), "max_sharpe: Anlage\\(n\\) 'g' ohne Schwankung"),
          quelle = "Antwort des Nutzers (max_sharpe Abbruch mit Spaltennamen)"),
    pruef(expect_error(portfolio_optimize(dk, c("a", "b", "g"), method = "max_diversification"), "'g' ohne Schwankung"),
          quelle = "Antwort des Nutzers (max_diversification Abbruch mit Spaltennamen)"),
    pruef(expect_message(suppressWarnings(portfolio_optimize(dk, c("a", "b", "g"), method = "min_variance")), "Hinweis: portfolio_optimize: Spalte\\(n\\) 'g' ohne Schwankung"),
          quelle = "Regeltabelle: sonst Hinweis"),
    pruef(expect_error(portfolio_cpcv(dk, c("a", "k")), "portfolio_cpcv: Spalte\\(n\\) 'k' ohne Schwankung"), quelle = "Regeltabelle (cpcv)"),
    pruef(expect_error(dependence_analysis(dk, c("a", "k")), "dependence_analysis: Spalte\\(n\\) 'k' ohne Schwankung"), quelle = "Regeltabelle (Abhängigkeit)"),
    pruef(expect_error(tail_covar(dk, "a", c("g", "b")), "tail_covar: Spalte\\(n\\) 'g' ohne Schwankung"), quelle = "Regeltabelle (Abhängigkeit)"),
    pruef(expect_error(scenario_copula(dk, c("a", "k"), n = 10, seed = 1), "scenario_copula: Spalte\\(n\\) 'k' ohne Schwankung"), quelle = "Regeltabelle (Szenarien)"),
    pruef(expect_error(regime_hmm(dk, c("a", "g"), frequency = "day"), "regime_hmm: Spalte\\(n\\) 'g' ohne Schwankung"), quelle = "Regeltabelle (Regime)"),
    pruef(expect_error(signal_analysis(dk, "a", "k"), "signal_analysis: Spalte\\(n\\) 'k' ohne Schwankung"), quelle = "Regeltabelle"))
  # Kalendertagsdaten mit konstanter Zielreihe: bis 1.6.6 die irreführende Meldung "horizon muss zwischen 1 und 0 liegen"
  dc <- data.frame(date = seq(as.Date("2020-01-01"), by = "day", length.out = 400), s = rnorm(400), z = 50)
  tabelle("Signal-Analyse auf Kalendertagen",
    pruef(expect_error(leise(signal_analysis(dc, "s", "z")), "signal_analysis: Spalte\\(n\\) 'z' ohne Schwankung"), quelle = "Regeltabelle"))
})

test_that("Fenster ohne Schwankung: rollierende Korrelation NA mit Hinweis; RSI nach Ehlers ohne Vorwert NA mit Hinweis", {
  # f: Kurs von Zeile 101 bis 260 konstant -> Tagesrenditen 102 bis 260 genau 0 (159 Werte). Fenster w = 20 ganz im
  # flachen Teil: 159 - 20 + 1 = 140 je Paar (ein Paar), dort NA (bis 1.6.6 0). Kurs ganz konstant: Ehlers ohne Vorwert,
  # NA an allen Zeilen, Hinweis mit n - 1 Zeilen ab der zweiten.
  f <- dk$a; f[101:260] <- f[101]; d2 <- data.frame(date = dk$date, a = dk$b, f = f)
  o <- meldungen(dependence_analysis(d2, c("a", "f"), frequency = "day", window = 20L, copulas = FALSE, dcc = FALSE, B = 0))
  rc <- o$r$rolling[["a ~ f"]]
  e <- meldungen(indicator_rsi(dk$k, method = "ehlers"))
  tabelle("Fenster ohne Schwankung",
    ident(sum(is.na(rc)) - 19L, 140L, quelle = "Handrechnung: 159 - 20 + 1 (19 Zeilen Anlauf)"),
    ident(which(is.na(rc))[20:159], 120:259, quelle = "Fenster mit Ende in den Renditezeilen 121 bis 260 (Zeile 1 ohne Rendite)"),
    bed(any(grepl("140 von 380 Fenstern ohne Schwankung", o$m, fixed = TRUE)), quelle = "Hinweis: Zahl der Fenster (380 = 399 - 20 + 1)"),
    bed(all(is.na(e$r)), any(grepl(sprintf("indicator_rsi: %d Zeilen ohne Schwankung", n - 1L), e$m, fixed = TRUE)),
        quelle = "Regeltabelle (Indikator: sonst NA mit Hinweis)"))
})

test_that("Studien auf einer Reihe ohne Schwankung: Sammelhinweis, param_bootstrap mit Ursache", {
  # Konstanter Kurs: Sharpe Ratio jedes Suchpunkts NA (keine Schwankung), ohne Fehler -> ein Hinweis mit 3 von 3.
  # param_bootstrap ohne ids findet keinen Punkt -> Abbruch mit der Ursache (bis 1.6.6 Meldung von bootstrap_study).
  h <- data.frame(us = rep(1, 300))
  db <- data.frame(date = seq(as.Date("2012-01-02"), by = "day", length.out = 301), us = 100)
  cfg <- bootstrap_config(c(us = "us"))
  st <- create_strategy(us = asset_config("etf", "signal", signal_buy = "buy", signal_sell = "sell"))
  o <- meldungen(param_search(db, function(p) list(strategy = st, signal = function(df) signal_sma(df$us, p$n)),
                              param_space(n = c(10, 20, 40)), burn_in = 50))
  b <- meldungen(bootstrap_study(h, cfg, strategies = list(bh = create_strategy(us = asset_config("etf", "bnh"))),
                                 method = "raw", n = 2, seed = 1, progress = FALSE))
  tabelle("Studien ohne Schwankung",
    bed(all(is.na(o$r$results$sharpe)), any(grepl("param_search: 3 von 3 Punkten ohne Zielgröße sharpe", o$m, fixed = TRUE)),
        quelle = "Antwort des Nutzers (Sammelhinweis)"),
    pruef(expect_error(leise(param_bootstrap(o$r, h, cfg, method = "raw", n = 2, progress = FALSE)),
                       "param_bootstrap: kein Suchpunkt mit Zielgröße sharpe"), quelle = "Antwort des Nutzers (Abbruch mit Ursache)"),
    bed(any(grepl("bootstrap_study: 2 von 2 Läufen", b$m, fixed = TRUE)), quelle = "Antwort des Nutzers (Sammelhinweis je Studie)"))
})

test_that("Schiefe und Kurtosis mit der Rauschschwelle der Auswertung", {
  # Renditen des Geldmarkts mit festem Zins: gleich bis auf Rundung -> Streuung im Rundungsrauschen -> NA (wie die
  # Auswertung von simulation(); bis 1.6.6 eine Zahl aus Rauschen). Normale Renditen: Zahl.
  rg <- diff(dk$g) / dk$g[-n]; ra <- diff(dk$a) / dk$a[-n]
  tabelle("Momente im Rundungsrauschen",
    ident(SimLev:::calculate_skewness(rg), NA, quelle = "Rauschschwelle wie simulation()"),
    ident(SimLev:::calculate_kurtosis(rg), NA, quelle = "Rauschschwelle wie simulation()"),
    bed(is.finite(SimLev:::calculate_skewness(ra)), quelle = "Reihe mit Schwankung"))
})

test_that("RSI nach Ehlers und Keltner-%B ohne Auslöschung (seit 1.7.1)", {
  # Ehlers, gamma g = 0,6, Kurs c + (0, 1, 1): Stufen im Gleichgewicht, e_1 = 1. Abstände D_k = L_{k-1} - L_k nach
  # Tag 1: 1 - g^2, -g (1 - g^2), g^2 (1 - g^2), also RSI = 100 (1 + g^2) / (1 + g + g^2) = 3400 / 49; nach Tag 2
  # (e_2 = g): 2 g (1 - g^2), (1 - g^2)(1 - 3 g^2), g (1 - g^2)(4 g^2 - 2); für g = 0,6 nur der erste positiv, also
  # RSI = 100 * 2 g / (2 g + 3 g^2 - 1 + 2 g - 4 g^3) = 100 * 1,2 / 1,616 = 7500 / 101, unabhängig von der Höhe c
  # (bis 1.7.0 für c = 1e6 rund 5e-11 daneben).
  # Keltner, n = atr_n = 2, k = 2, EMA a = 2/3 mit Start Mittel der ersten 2, Kurs c (1, 2, 2, ...): x - Mitte =
  # c / 2 * 3^-(t-1), ATR = c * 2^-(t-1) (Start (c + 0) / 2 an Zeile 3), %B = 0,5 + (1/8) (2/3)^(t-1) für Zeile
  # t + 1 >= 3 (bis 1.7.0 ab etwa Zeile 30 Rauschen bzw. 0,5).
  r <- lapply(c(1, 1000, 1e6), function(c0) leise(indicator_rsi(c0 + c(0, 1, 1), method = "ehlers", gamma = 0.6)))
  soll_k <- 0.5 + (2 / 3)^(1:59 - 1) / 8
  b <- lapply(c(1, 1000.7), function(c0) leise(indicator_bands(c0 * c(1, rep(2, 59)), type = "keltner", n = 2, k = 2)))
  tabelle("RSI nach Ehlers und Keltner-%B (Handrechnung)",
    wert(r[[1]], c(NA, 3400 / 49, 7500 / 101), tol = 1e-14, quelle = "Handrechnung (Herleitung im Test)"),
    wert(r[[2]], c(NA, 3400 / 49, 7500 / 101), tol = 1e-14, quelle = "Handrechnung (Herleitung im Test)"),
    wert(r[[3]], c(NA, 3400 / 49, 7500 / 101), tol = 1e-14, quelle = "Handrechnung (Herleitung im Test)"),
    wert(b[[1]]$pctb[3:60], soll_k[2:59], tol = 1e-14, quelle = "Handrechnung (Herleitung im Test)"),
    wert(b[[2]]$pctb[3:60], soll_k[2:59], tol = 1e-14, quelle = "Handrechnung (Herleitung im Test)"),
    bed(all(is.na(b[[1]]$pctb[1:2])), quelle = "Anlauf: ATR ab Zeile 3"))
})

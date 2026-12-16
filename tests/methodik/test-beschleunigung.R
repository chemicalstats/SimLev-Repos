# test-beschleunigung.R
# indicator_roc mit accel (Beschleunigung, experimentell, seit 1.7.1) gegen Handrechnungen: A(t) = M(t) - M(t - k)
# je type (zweite Differenz der Kurse bei diff, Differenz zweier Renditen bei return, zweier Log-Renditen bei log),
# skip, Anlauf n + k + 1 bzw. n + k + s, Glättung (sma, ema, wilder), Lücken, Fassung der Quelle in Monaten
# (Ardila-Alvarez, Forró, Sornette 2015, Gl. 1 und 3), Reihe ohne Schwankung (genau 0 mit der gemeinsamen Meldung),
# Kurse mal Konstante, Meldungen und der Hinweis "experimentell" (einmal je Sitzung, SIMLEV_EXPERIMENTAL=0).
# Prüfungen als Tabellen tabelle("<Thema>", wert(…), ident(…), bed(…), pruef(…)) (helper-tabelle.R).
testthat::local_edition(3)

sl <- asNamespace("SimLev")
still <- function(expr) suppressMessages(expr)
x <- c(100, 102, 101, 105, 107, 106, 110, 112, 111, 115)

test_that("Beschleunigung in Zeilen: Handrechnung je type", {
  # n = k = 2, Zeilen 1-basiert: diff A_t = x_t - 2 x_(t-2) + x_(t-4) ab Zeile 5:
  # 107 - 202 + 100 = 5, 106 - 210 + 102 = -2, 110 - 214 + 101 = -3, 112 - 212 + 105 = 5, 111 - 220 + 107 = -2,
  # 115 - 224 + 106 = -3 (ganze Zahlen, exakt)
  d_soll <- c(rep(NA, 4), 5, -2, -3, 5, -2, -3)
  r_soll <- c(rep(NA, 4), vapply(5:10, function(t) (x[t] / x[t - 2] - 1) - (x[t - 2] / x[t - 4] - 1), 0))
  l_soll <- c(rep(NA, 4), vapply(5:10, function(t) (log(x[t]) - log(x[t - 2])) - (log(x[t - 2]) - log(x[t - 4])), 0))
  # skip = 1, n = 3, k = 2: a = x_(t-1), b = x_(t-3); A_t = (x_(t-1) - x_(t-3)) - (x_(t-3) - x_(t-5)) ab Zeile 6:
  # (107 - 101) - (101 - 100) = 5, (106 - 105) - (105 - 102) = -2, (110 - 107) - (107 - 101) = -3,
  # (112 - 106) - (106 - 105) = 5, (111 - 110) - (110 - 107) = -2
  s_soll <- c(rep(NA, 5), 5, -2, -3, 5, -2)
  # sign: alle Zweitages-Änderungen von x sind positiv (M = 1 ab Zeile 3), also A = 0 ab Zeile 5
  tabelle("Zeilen",
    ident(still(indicator_roc(x, n = 2, type = "diff", accel = 2)), d_soll, quelle = "zweite Differenz (Handrechnung)"),
    wert(still(indicator_roc(x, n = 2, accel = 2)), r_soll, quelle = "Differenz zweier einfacher Renditen", tol = 1e-12),
    wert(still(indicator_roc(x, n = 2, type = "log", accel = 2)), l_soll, quelle = "Differenz zweier Log-Renditen",
         tol = 1e-12),
    ident(still(indicator_roc(x, n = 3, skip = 1, type = "diff", accel = 2)), s_soll, quelle = "skip = 1 (Handrechnung)"),
    ident(still(indicator_roc(x, n = 2, type = "sign", accel = 2)), c(rep(NA, 4), rep(0, 6)),
          quelle = "Vorzeichen konstant 1"),
    # k größer als n ist erlaubt: n = 1, k = 3, diff: (x_t - x_(t-1)) - (x_(t-3) - x_(t-4)) ab Zeile 5:
    # (107 - 105) - (102 - 100) = 0, (106 - 107) - (101 - 102) = 0, (110 - 106) - (105 - 101) = 0,
    # (112 - 110) - (107 - 105) = 0, (111 - 112) - (106 - 107) = 0, (115 - 111) - (110 - 106) = 0
    ident(still(indicator_roc(x, n = 1, type = "diff", accel = 3)), c(rep(NA, 4), rep(0, 6)),
          quelle = "k > n (Handrechnung)"),
    ident(still(indicator_roc(x, n = 2, type = "diff", accel = 2)),
          indicator_roc(x, n = 2, type = "diff") - c(rep(NA, 2), indicator_roc(x, n = 2, type = "diff")[1:8]),
          quelle = "A = M - M(t - k), M ohne accel um k Zeilen verschoben"))
})

test_that("Glättung und Anlauf", {
  # A (diff, n = k = 2) ab Zeile 5: 5, -2, -3, 5, -2, -3. sma s = 2 ab Zeile n + k + s = 6: 1.5, -2.5, 1, 1.5, -2.5.
  # wilder s = 2 (b = 1/2, Start Mittel der ersten 2 Werte = 1.5): -0.75, 2.125, 0.0625, -1.46875 (exakt).
  # ema s = 2 (a = 2/3): 1.5, 1.5 + 2/3 (-3 - 1.5) = -1.5, -1.5 + 2/3 (5 + 1.5) = 17/6, 17/6 + 2/3 (-2 - 17/6) = -7/18,
  # -7/18 + 2/3 (-3 + 7/18) = -115/54
  tabelle("Glättung",
    ident(still(indicator_roc(x, n = 2, type = "diff", accel = 2, smooth = 2)), c(rep(NA, 5), 1.5, -2.5, 1, 1.5, -2.5),
          quelle = "einfaches Mittel über 2 Werte"),
    ident(still(indicator_roc(x, n = 2, type = "diff", accel = 2, smooth = 2, ma = "wilder")),
          c(rep(NA, 5), 1.5, -0.75, 2.125, 0.0625, -1.46875), quelle = "Wilder-Glättung (Handrechnung)"),
    wert(still(indicator_roc(x, n = 2, type = "diff", accel = 2, smooth = 2, ma = "ema")),
         c(rep(NA, 5), 1.5, -1.5, 17 / 6, -7 / 18, -115 / 54), quelle = "EMA a = 2/(s + 1) (Handrechnung)", tol = 1e-12),
    ident(which(!is.na(still(indicator_roc(x, n = 3, accel = 4)))), 8:10, quelle = "erster Wert in Zeile n + k + 1"),
    ident(which(!is.na(still(indicator_roc(x, n = 2, accel = 2, smooth = 3)))), 7:10,
          quelle = "geglättet ab Zeile n + k + s"),
    pruef(expect_message(indicator_roc(x, n = 5, accel = 5), "Anlauf|NA"), quelle = "n + k länger als die Reihe: nur NA"))
})

test_that("Lücken und Tage ohne Handel", {
  # Wert in Zeile 6 fehlt: Abschnitte 1-5 und 7-14; je Abschnitt neuer Anlauf von n + k = 2 Zeilen
  y <- c(x, 117, 116, 120, 119)
  y[6] <- NA
  a <- still(indicator_roc(y, n = 1, type = "diff", accel = 1))
  # zweite Differenz y_t - 2 y_(t-1) + y_(t-2): Zeilen 3-5 aus dem ersten, 9-14 aus dem zweiten Abschnitt
  soll <- rep(NA_real_, 14)
  for (t in c(3:5, 9:14)) soll[t] <- y[t] - 2 * y[t - 1] + y[t - 2]
  # Tabelle mit Wochenenden (Kurs wie am Freitag): Rechnung auf Handelstagen, Wochenende mit dem Vorwert
  tage <- as.Date("2024-01-01") + 0:20                                   # Montag, 1. Januar 2024
  we <- format(tage, "%u") %in% c("6", "7")
  p <- 100 + cumsum(ifelse(we, 0, c(1, -2, 3, 1, -1, 2, 1)[(seq_along(tage) - 1) %% 7 + 1]))
  d <- data.frame(date = tage, a = p)
  r <- still(indicator_roc(d, columns = "a", n = 2, type = "diff", accel = 1))
  ah <- still(indicator_roc(p[!we], n = 2, type = "diff", accel = 1))
  tabelle("Lücken",
    ident(a, soll, quelle = "je Abschnitt neuer Anlauf (Handrechnung)"),
    ident(r$a[!we], ah, quelle = "nur Handelstage"),
    ident(r$a[which(we)], r$a[which(we) - 1L], quelle = "übrige Zeilen mit dem Vorwert"))
})

test_that("Fassung der Quelle in Kalendermonaten (Gl. 1 und 3)", {
  # Ein Kurs je Monat am Monatsersten: der Tag k Monate zuvor ist genau die Zeile k zuvor. Gl. 1, f = 6:
  # Gamma_t = (p_t / p_(t-6) - 1) - (p_(t-6) / p_(t-12) - 1) ab Zeile 13; Gl. 3 (Faktor, um 6 Monate verschoben):
  # Gamma_(t-6)(6) = (p_(t-6) / p_(t-12) - 1) - (p_(t-12) / p_(t-18) - 1) ab Zeile 19 (n = 12, skip = 6, accel = 6)
  tage <- seq(as.Date("2000-01-01"), by = "month", length.out = 30)
  p <- round(100 * exp(cumsum(0.03 * sin(seq_len(30) * 1.3))), 4)
  d <- data.frame(date = tage, a = p)
  r <- function(t, f) p[t] / p[t - f] - 1
  g1 <- c(rep(NA, 12), vapply(13:30, function(t) r(t, 6) - r(t - 6, 6), 0))
  g3 <- c(rep(NA, 18), vapply(19:30, function(t) r(t - 6, 6) - r(t - 12, 6), 0))
  tabelle("Quelle",
    wert(still(indicator_roc(d, columns = "a", n = 6, unit = "months", accel = 6))$a, g1,
         quelle = "Ardila-Alvarez, Forró, Sornette 2015, Gl. 1 (S. 3)", tol = 1e-12),
    wert(still(indicator_roc(d, columns = "a", n = 12, skip = 6, unit = "months", accel = 6))$a, g3,
         quelle = "Ardila-Alvarez, Forró, Sornette 2015, Gl. 3 (S. 4)", tol = 1e-12),
    # Monatsende: 31.03. minus 2 Monate = 31.01. (direkt von t aus), nicht 29.02. minus 1 Monat = 29.01.
    wert({
      dd <- data.frame(date = as.Date(c("2024-01-29", "2024-01-31", "2024-02-29", "2024-03-29", "2024-03-31")),
                       a = c(100, 104, 110, 120, 121))
      still(indicator_roc(dd, columns = "a", n = 1, type = "diff", unit = "months", accel = 1))$a[5]
    }, (121 - 110) - (110 - 104), quelle = "Monatsregel der Hilfe, Ziele n + k und k Monate vor t"))
})

test_that("Reihe ohne Schwankung und Kurse mal Konstante", {
  g <- 100 * 1.0003^(0:39)                                    # feste Wachstumsrate: M konstant, A mathematisch 0
  tabelle("ohne Schwankung",
    ident(still(indicator_roc(g, n = 5, accel = 5)), c(rep(NA, 10), rep(0, 30)), quelle = "A = 0 genau"),
    ident(still(indicator_roc(g, n = 5, type = "log", accel = 5, smooth = 3)), c(rep(NA, 12), rep(0, 28)),
          quelle = "A = 0 genau, auch geglättet"),
    ident(still(indicator_roc(rep(100, 20), n = 2, accel = 2)), c(rep(NA, 4), rep(0, 16)), quelle = "konstanter Kurs"),
    pruef(expect_message(indicator_roc(g, n = 5, accel = 5), "Spalte\\(n\\) 'x' ohne Schwankung"),
          quelle = "gemeinsame Meldung k.flach_hinweis"),
    pruef(expect_message(indicator_roc(data.frame(date = as.Date("2024-01-01") + 0:39, a = g), columns = "a", n = 5,
                                       accel = 5), "Spalte\\(n\\) 'a' ohne Schwankung"), quelle = "Tabelle"),
    # diff ist bei fester Wachstumsrate nicht 0: A = 100 q^(t-11) (q^5 - 1)^2 > 0
    bed(all(still(indicator_roc(g, n = 5, type = "diff", accel = 5))[11:40] > 0), quelle = "diff in Kurseinheiten"))
  set.seed(7)
  z <- 100 * cumprod(1 + rnorm(80, 0, 0.01))
  tabelle("Kurse mal Konstante",
    ident(still(indicator_roc(2 * z, n = 5, type = "diff", accel = 3)), 2 * still(indicator_roc(z, n = 5, type = "diff", accel = 3)),
          quelle = "diff: A mal c (c = 2 exakt)"),
    ident(still(indicator_roc(4 * z, n = 5, accel = 3)), still(indicator_roc(z, n = 5, accel = 3)),
          quelle = "return: unverändert (c = 4 exakt)"),
    wert(still(indicator_roc(1.7 * z, n = 5, type = "log", accel = 3)), still(indicator_roc(z, n = 5, type = "log", accel = 3)),
         quelle = "log: unverändert bis auf Rundung", tol = 1e-10),
    ident(sign(still(indicator_roc(1.7 * z, n = 5, type = "diff", accel = 3))),
          sign(still(indicator_roc(z, n = 5, type = "diff", accel = 3))), quelle = "diff: Zeichen gleich"))
})

test_that("Meldungen und Hinweis experimentell", {
  sl$.sl_experimentell_neu()
  alt <- Sys.getenv("SIMLEV_EXPERIMENTAL", unset = NA)
  on.exit(if (is.na(alt)) Sys.unsetenv("SIMLEV_EXPERIMENTAL") else Sys.setenv(SIMLEV_EXPERIMENTAL = alt), add = TRUE)
  Sys.unsetenv("SIMLEV_EXPERIMENTAL")
  tabelle("Meldungen",
    pruef(expect_error(indicator_roc(x, n = 2, smooth = 3), "smooth gilt nur mit accel"), quelle = "Meldung i2.roc_smooth"),
    pruef(expect_error(indicator_roc(x, n = 2, accel = 2, ma = "ema"), "ma gilt nur mit smooth"), quelle = "Meldung i2.roc_ma"),
    pruef(expect_error(indicator_roc(x, n = 2, accel = 0), "accel"), quelle = "accel ganze Zahl >= 1"),
    pruef(expect_error(indicator_roc(x, n = 2, accel = 2, smooth = 1.5), "smooth"), quelle = "smooth ganze Zahl >= 1"),
    pruef(expect_message(indicator_roc(x, n = 2, accel = 2), "indicator_roc\\(accel\\) ist experimentell"),
          quelle = "erster Aufruf der Sitzung"),
    pruef(expect_no_message(indicator_roc(x, n = 2, accel = 2)), quelle = "einmal je Sitzung"),
    pruef(expect_no_message(indicator_roc(x, n = 2)), quelle = "ohne accel kein Hinweis"))
  sl$.sl_experimentell_neu()
  Sys.setenv(SIMLEV_EXPERIMENTAL = "0")
  tabelle("abschalten", pruef(expect_no_message(indicator_roc(x, n = 2, accel = 2)), quelle = "SIMLEV_EXPERIMENTAL=0"))
})

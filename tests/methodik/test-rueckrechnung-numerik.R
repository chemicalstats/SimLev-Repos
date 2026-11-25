# test-rueckrechnung-numerik.R
# Numerikbausteine und Rückrechnung gegen geschlossene Lösungen, Gesetze und Handrechnungen: Konditionsprüfung des
# SPD-Lösers, Regression mit winzigen Spalten, direkte Kerndichte bis n ngrid = 1e8, fehlende Werte der rollierenden
# Volatilität, gewichtete Stichprobe ohne Zurücklegen; hybrides Ziel in Einheiten von drag, Rechnung auf Handelszeilen
# (Tabellenform), Achsenabschnitt je Kalendertag, spread bei m(L) = 0, Hinweis bei niedrigem R², kein Rückwärtsfüllen
# (ter, rate, risk_free), Reststreuung.
# Prüfungen als Tabellen tabelle("<Thema>", wert(…), ident(…), bed(…), pruef(…)) (helper-tabelle.R).
testthat::local_edition(3)

sl <- asNamespace("SimLev")
leise <- function(expr) suppressWarnings(suppressMessages(expr))

test_that("SPD-Löser: reziproke Kondition in der 1-Norm", {
  # A = [1, 1 - d; 1 - d, 1] mit d = 2^-k (1 - d exakt): Eigenwerte 2 - d und d, ||A||_1 = 2 - d,
  # A^-1 = [1, -(1 - d); -(1 - d), 1] / (2d - d^2), ||A^-1||_1 = (2 - d) / (2d - d^2) = 1/d, also
  # rcond = d / (2 - d). d = 2^-30: rcond ~ 4.7e-10 (angenommen, Fehler <= kappa u ~ 2.4e-7); d = 2^-52:
  # rcond ~ 1.1e-16 < 2^-52 (abgelehnt; die grobe Prüfung über die Diagonale des Cholesky-Faktors,
  # 2d - d^2 = 2^-51 >= 2^-52, nahm sie bisher an).
  A <- function(d) matrix(c(1, 1 - d, 1 - d, 1), 2)
  d <- 2^-30
  x_soll <- c(1, -(1 - d)) / (2 * d - d^2)
  # Hilbert-Matrizen (h_ij = 1 / (i + j - 1)): Kondition kappa_2(H_10) = 1,6e13, kappa_2(H_12) = 1,7e16 (Higham 2002,
  # Abschnitt 28.1); mit H x = H 1 ist x = 1 (Fehler <= kappa u ~ 2e-3 für H_10).
  H <- function(n) outer(seq_len(n), seq_len(n), function(i, j) 1 / (i + j - 1))
  tabelle("SPD-Löser",
    wert(sl$.sl_solve_spd(A(d), c(1, 0)), x_soll, quelle = "geschlossene Lösung der 2 x 2-Matrix", tol = 1e-6),
    pruef(expect_error(sl$.sl_solve_spd(A(2^-52), c(1, 0)), "numerisch singul"), quelle = "rcond = d / (2 - d) < 2^-52"),
    wert(as.vector(sl$.sl_solve_spd(H(10), drop(H(10) %*% rep(1, 10)))), rep(1, 10), quelle = "Hilbert 10, kappa 1,6e13", tol = 1e-2),
    pruef(expect_error(sl$.sl_solve_spd(H(12), rep(1, 12)), "numerisch singul"), quelle = "Hilbert 12, kappa 1,7e16"))
})

test_that("Regression: Spaltennorm unter 1e-154", {
  # Skalierung mit einer Zweierpotenz ist exakt: X c ergibt die Koeffizienten b / c (Gesetz der kleinsten Quadrate);
  # bis 1.6.6 NaN für alle Koeffizienten bei vollem Rang (Unterlauf im Spiegel).
  set.seed(2)
  X <- cbind(1, rnorm(50)); y <- drop(X %*% c(1, 2)) + rnorm(50, 0, 0.1)
  b <- sl$.sl_lsfit(X, y)$coefficients
  for (k in c(500, 540, 600)) {
    f <- sl$.sl_lsfit(X * 2^-k, y)
    tabelle(sprintf("lsfit, Skala 2^-%d", k),
      wert(f$coefficients, b * 2^k, quelle = "Skalierungsgesetz", tol = 1e-12),
      ident(f$rank, 2L, quelle = "voller Rang"))
  }
})

test_that("Kerndichte direkt bis n ngrid = 1e8", {
  # f(u_j) = sum_i phi((u_j - x_i) / h) / (n h) auf 512 Punkten; n = 40000 (n ngrid = 2,05e7, bis 1.6.6 Binning mit
  # Fehlern bis 1e-4 im Kern und einigen Prozent am Rand). Sollwert direkt in R (dnorm, je Gitterpunkt).
  set.seed(3); x <- rnorm(40000)
  k <- sl$.sl_kde(x, bw = 0.2, n = 512L, from = -4, to = 4)
  g <- seq(-4, 4, length.out = 512)
  soll <- vapply(g, function(u) sum(dnorm((u - x) / 0.2)) / (length(x) * 0.2), 0)
  tabelle("Kerndichte",
    wert(k$y, soll, quelle = "direkte Summe", tol = 1e-12))
})

test_that("Rollierende Volatilität: fehlender Wert im Fenster", {
  x <- 1 + c(0.01, -0.02, 0.015, NA, 0.01, -0.01, 0.02, 0.005)
  v <- sl$.sl_rolling_vol(x, 3L)
  # Fenster der Länge 3 mit der Lücke in Zeile 4: Zeilen 4, 5, 6; davor und danach sd der Nettorenditen
  tabelle("rollierende Volatilität",
    ident(is.na(v), c(FALSE, FALSE, FALSE, TRUE, TRUE, TRUE, FALSE, FALSE), quelle = "Fenster mit Lücke"),
    wert(v[3], sd(c(0.01, -0.02, 0.015)), quelle = "sd der Fensterwerte", tol = 1e-12),
    pruef(expect_error(sl$.sl_assign_regimes(v, c(0, 0.01, 1)), "Zeile 4 fehlt"), quelle = "Regime: Fehler statt höchstes Regime"))
})

test_that("Stichprobe ohne Zurücklegen mit Gewichten", {
  # w = (1, 2, 3) / 6, zwei Ziehungen ohne Zurücklegen: P(i in S) = w_i + sum_{j != i} w_j w_i / (1 - w_j)
  # = 5/12, 11/15, 17/20 (Handrechnung); 40000 Stichproben, Toleranz 5 Standardfehler (sqrt(p (1 - p) / N) <= 0,0025).
  w <- c(1, 2, 3) / 6
  st <- sl$.sl_stream(11)
  S <- vapply(1:40000, function(i) sl$.sl_sample(3, 2, prob = w, stream = st), integer(2))
  p <- tabulate(S, 3) / 40000
  tabelle("gewichtete Stichprobe",
    bed(all(S[1, ] != S[2, ]), quelle = "keine Dopplung"),
    wert(p, c(5 / 12, 11 / 15, 17 / 20), quelle = "Einschlusswahrscheinlichkeiten", tol = 0.0125 / 0.4),
    pruef(expect_error(sl$.sl_sample(2, 2, prob = c(1e308, 1e308)), "nicht endlich"), quelle = "Summe nicht endlich (Fehler)"),
    bed(!anyDuplicated(sl$.sl_sample(1e5, 5e4, prob = runif(1e5), stream = st)), quelle = "keine Dopplung, groß"))
})

# Daten der Rückrechnung: Handelstage (Mo-Fr), Produkt 2-fach mit Kosten, ab der Hälfte
bc_daten <- function(n = 1600, seed = 1, rausch = 5e-4) {
  set.seed(seed)
  kal <- seq.Date(as.Date("2012-01-02"), by = "day", length.out = n)
  hd <- as.integer(format(kal, "%u")) <= 5
  dh <- kal[hd]; m <- length(dh)
  x <- rnorm(m, 3e-4, 0.01); dd <- c(1, as.numeric(diff(dh)))
  etf <- 50 * cumprod(1 + 2 * x - 1.5 / 100 * dd / 360 - 0.6 / 100 * dd / 365 + rnorm(m, 0, rausch))
  etf[seq_len(m %/% 2)] <- NA
  list(th = data.frame(date = dh, idx = 100 * cumprod(1 + x), etf = etf, rate = 1.5), kal = kal, hd = hd)
}

test_that("hybrides Ziel in Einheiten von drag", {
  # Wert bei festem drag: sqrt(w A / c_ret + (1 - w) B / c_lvl) mit A, B = mittlere Quadrate der Rendite- bzw.
  # Niveaufehler (Ziel return bzw. level, loss mse) und den Einheiten aus den Beobachtungstagen t_j:
  # c_lvl = mean_j ((t_j - t_1) / 36500)^2, c_ret = mean_j ((t_{j+1} - t_j) / 36500)^2 (Wirkung von drag = 1 Prozent).
  b <- bc_daten()$th
  f <- function(obj, ...) leise(backcast_fit(b, "etf", "idx", ter = 0.6, leverage = 2, rate = "rate", validate = FALSE,
                                             objective = obj, fit = character(0), fixed = list(drag = 0.4), ...))$loss_value
  A <- f("return", loss = "mse"); B <- f("level", loss = "mse")
  t <- as.numeric(b$date[!is.na(b$etf)])
  cl <- mean(((t - t[1]) / 36500)^2); cr <- mean((diff(t) / 36500)^2)
  tabelle("hybrid: Wert",
    wert(f("hybrid", hybrid_weight = 0.3), sqrt(0.3 * A / cr + 0.7 * B / cl), quelle = "Formel mit Einheiten", tol = 1e-12))
  # Produkt ohne Rauschen mit drag 0,25 zusätzlich: alle drei Ziele treffen 0,25
  set.seed(7); d <- bc_daten(rausch = 0)$th
  r <- c(0, diff(d$etf) / head(d$etf, -1)); dd <- c(1, as.numeric(diff(d$date)))
  ok <- !is.na(r); r[ok] <- r[ok] - 0.25 / 100 * dd[ok] / 365
  d$etf[!is.na(d$etf)] <- d$etf[which(!is.na(d$etf))[1]] * cumprod(1 + c(0, r[ok][-1]))
  dr <- function(obj) leise(backcast_fit(d, "etf", "idx", ter = 0.6, leverage = 2, rate = "rate", validate = FALSE,
                                         objective = obj))$params$drag
  tabelle("hybrid: gemeinsame Lösung",
    wert(c(dr("level"), dr("return"), dr("hybrid")), rep(0.25, 3), quelle = "Konstruktion", tol = 1e-4))
})

test_that("Rechnung auf Handelszeilen: Tabellenform ohne Einfluss", {
  # Gesetz: Handelstagstabelle, Kalendertabelle mit filled, ohne filled (Regel auto) und Rohtabelle (NA an Tagen ohne
  # Handel) geben dieselben Parameter und an den Handelstagen dieselben Werte (Kosten über die Kalendertage).
  z <- bc_daten(); th <- z$th
  roh <- data.frame(date = z$kal, idx = NA_real_, etf = NA_real_, rate = 1.5)
  roh$idx[z$hd] <- th$idx; roh$etf[z$hd] <- th$etf
  kf <- leise(series_align(idx = th[, c("date", "idx")], etf = th[!is.na(th$etf), c("date", "etf")], calendar = "day",
                           fill = "locf", range = "all")); kf$rate <- 1.5
  ko <- kf; attr(ko, "filled") <- NULL
  for (m in c("structural", "linear")) for (o in c("level", "return", "hybrid")) {
    fs <- lapply(list(th, kf, ko, roh), function(d) leise(backcast_fit(d, "etf", "idx", ter = 0.6, leverage = 2,
                                                                       rate = "rate", model = m, objective = o,
                                                                       validate = FALSE)))
    vs <- lapply(fs, function(f) { b <- leise(backcast(f)); b$value[b$date %in% th$date] })
    tabelle(sprintf("Tabellenform %s/%s", m, o),
      ident(vapply(fs, function(f) f$params$drag, 0), rep(fs[[1]]$params$drag, 4), quelle = "Gesetz"),
      ident(vs[[2]], vs[[1]], quelle = "Gesetz"), ident(vs[[4]], vs[[1]], quelle = "Gesetz"))
  }
})

test_that("lineare Regression: Achsenabschnitt je Kalendertag", {
  # y_t = a dd_t + b x_t exakt (a = -2e-5 je Kalendertag, b = 1,8; montags dd = 3): die Regression trifft a und b
  z <- bc_daten(); d <- z$th
  x <- c(NA, diff(d$idx) / head(d$idx, -1)); dd <- c(1, as.numeric(diff(d$date)))
  y <- -2e-5 * dd + 1.8 * x
  p <- d$etf; k <- which(!is.na(p))
  p[k] <- p[k[1]] * cumprod(c(1, 1 + y[k[-1]]))
  d$etf <- p
  f <- leise(backcast_fit(d, "etf", "idx", model = "linear", validate = FALSE, fit = character(0)))
  tabelle("linear je Kalendertag",
    wert(unname(f$regression$coef), c(-2e-5, 1.8), quelle = "Konstruktion", tol = 1e-9))
})

test_that("spread bei m(L) = 0, Hinweis bei niedrigem R²", {
  d <- bc_daten()$th
  w <- character(0)
  f <- withCallingHandlers(backcast_fit(d, "etf", "idx", leverage = 0.5, fit = c("drag", "spread"), validate = FALSE),
                           warning = function(x) { w <<- c(w, conditionMessage(x)); invokeRestart("muffleWarning") })
  tabelle("spread und R²",
    bed(any(grepl("m(L) = 0", w, fixed = TRUE)), quelle = "m(0,5) = 0: Warnung"),
    ident(f$fitted, "drag", quelle = "spread nicht geschätzt"))
  set.seed(4); n <- 1200
  e <- data.frame(date = seq.Date(as.Date("2010-01-04"), by = "day", length.out = n))
  x <- rnorm(n, 2e-4, 0.01); e$idx <- 100 * cumprod(1 + x); e$etf <- 50 * cumprod(1 + x + rnorm(n, 0, 0.01))
  e$etf[1:600] <- NA                                              # R² rund 0,5
  tabelle("R²-Hinweis",
    pruef(expect_message(suppressWarnings(backcast_fit(e, "etf", "idx", model = "linear", validate = FALSE)),
                         "bedingten Erwartungswert"), quelle = "R² < 0,9"),
    pruef(expect_no_message(suppressWarnings(backcast_fit(e, "etf", "idx", validate = FALSE)),
                            message = "bedingten Erwartungswert"), quelle = "Strukturmodell ohne Hinweis"))
})

test_that("kein Rückwärtsfüllen", {
  d <- data.frame(date = seq.Date(as.Date("2020-01-01"), by = "day", length.out = 400))
  set.seed(3); d$idx <- 100 * cumprod(1 + rnorm(400, 3e-4, 0.01))
  d$etf <- c(rep(NA, 199), 50 * cumprod(c(1, 1 + 2 * diff(d$idx[200:400]) / d$idx[200:399])))
  d$zins <- c(rep(NA, 30), rep(2, 370))
  tb <- data.frame(date = as.Date("2020-02-15"), rate = 1.5)
  tabelle("ohne Rückwärtsfüllen",
    pruef(expect_message(b <- backcast(data = d, product = "etf", index = "idx", leverage = 2, rate = "zins"),
                         "kein Rückwärtsfüllen"), quelle = "Hinweis"),
    ident(which(!is.na(b$value))[1], 31L, quelle = "erste Zeile mit Zins"),
    pruef(expect_message(l <- series_leverage(d, "idx", leverage = 2, rate = tb), "kein Rückwärtsfüllen"), quelle = "Hinweis"),
    ident(c(sum(is.na(l)), l[46]), c(45, 100), quelle = "Startwert am ersten Zinstag"),
    pruef(expect_message(r <- result_analysis(list(A = data.frame(date = d$date, A = d$idx)), risk_free = tb),
                         "kein Rückwärtsfüllen"), quelle = "Hinweis"),
    bed(is.na(r$metrics["sharpe", "A"]), quelle = "Kennzahl mit Zins ohne Wert"))
})

test_that("Reststreuung", {
  # R² = 0,5: die Rückrechnung ohne Residuen schwankt um sqrt(R²) zu wenig; mit Residuen wie das Produkt (10 %).
  set.seed(4); n <- 3000
  d <- data.frame(date = seq.Date(as.Date("2010-01-04"), by = "day", length.out = n))
  x <- rnorm(n, 2e-4, 0.01); d$idx <- 100 * cumprod(1 + x); d$etf <- 50 * cumprod(1 + x + rnorm(n, 0, 0.01))
  d$etf[1:1500] <- NA
  f <- leise(backcast_fit(d, "etf", "idx", model = "linear", validate = FALSE))
  b0 <- backcast(f); r1 <- backcast(f, residuals = "resample", seed = 1)
  bk <- b0$source == "backcast" & !is.na(b0$return)
  sp <- sd(diff(d$etf) / head(d$etf, -1), na.rm = TRUE)
  tabelle("Reststreuung",
    ident(backcast(f, residuals = "none"), b0, quelle = "ohne Angabe wie ohne Residuen"),
    ident(backcast(f, residuals = "resample", seed = 1), r1, quelle = "Startwert wiederholbar"),
    ident(r1$model, b0$model, quelle = "model ohne Residuen"),
    wert(sd(b0$return[bk]) / sp, sqrt(0.5), quelle = "Faktor sqrt(R²)", tol = 0.05 / 0.7),
    wert(sd(r1$return[bk]) / sp, 1, quelle = "Schwankung wie das Produkt", tol = 0.1),
    pruef(expect_error(backcast(data = d, product = "etf", index = "idx", residuals = "resample"), "braucht einen Fit"),
          quelle = "ohne Fit"))
})

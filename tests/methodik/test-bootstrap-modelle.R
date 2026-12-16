# test-bootstrap-modelle.R
# Modellverfahren des Bootstraps gegen geschlossene Lösungen, Handrechnungen und die Regeln der Hilfe: MS-GARCH mit
# parallelen Varianzpfaden (Langfrist-Varianz aus der stationären Verteilung), Rückfall der GARCH-Schätzung auf
# konstante Schwankung, Anteil kappa der GJR-Persistenz, Drift der GARCH-Pfade, Spiegelung um das Spaltenmittel (reset),
# Kopplung joint und Randtag passend zur Krise (evt), Abbruch bei zu kurzen Rändern und gleichen Überschreitungen,
# Standardverfahren und gleichmäßige Pfadauswahl, Richtung und Wilson-Intervall der Studienauswertung, Kenndaten der
# Zwischendateien.
# Prüfungen als Tabellen tabelle("<Thema>", wert(…), ident(…), bed(…), pruef(…)) (helper-tabelle.R).
testthat::local_edition(3)

sl <- asNamespace("SimLev")
leise <- function(expr) suppressWarnings(suppressMessages(expr))

# Erwartungen der parallelen Varianzpfade im stationären Zustand, unabhängig von SimLev hergeleitet: q[j, k] =
# E[h_k 1(s = j)] erfüllt q[, k] = (I - b_k P')^-1 (w_k pi + a_k P' d) mit d_j = q[j, j], a_k = alpha_k + gamma_k / 2
# (z symmetrisch, E z^2 = 1, Regimekette exogen). Mit r_k = (I - b_k P)^-1 e_k: d = c + A d, c_k = w_k r_k' pi,
# A[k, ] = a_k (P r_k)'. Rückgabe E[h_k | s = j] (K x K) und V = E[eps^2] = sum d.
ms_soll <- function(om, al, be, ga, P) {
  K <- length(om)
  ev <- eigen(t(P)); pi <- Re(ev$vectors[, which.min(abs(ev$values - 1))]); pi <- pi / sum(pi)
  a <- al + ga / 2
  A <- matrix(0, K, K); cc <- numeric(K)
  for (k in seq_len(K)) {
    r <- solve(diag(K) - be[k] * P, diag(K)[, k])
    cc[k] <- om[k] * sum(r * pi)
    A[k, ] <- a[k] * as.vector(P %*% r)
  }
  d <- solve(diag(K) - A, cc)
  q <- sapply(seq_len(K), function(k) solve(diag(K) - be[k] * t(P), om[k] * pi + a[k] * as.vector(t(P) %*% d)))
  list(pi = pi, H = q / pi, V = sum(d))
}
ms_info <- function(om, al, be, ga, P, tvtp = FALSE) {
  n <- 40L; reg <- rep(1:2, length.out = n)
  .Call(sl$C_sl_bst_ms_info, 0.01 * sin(seq_len(n)), as.integer(reg), rep(1e-4, n), om, al, be, ga, as.double(P),
        c(0L, as.integer(tvtp), 1L))
}

test_that("MS-GARCH: Langfrist-Varianz je Regime aus der stationären Verteilung, simulierte Varianz trifft das Modell", {
  # Unabhängige Regime (alle Zeilen von P gleich (0,5; 0,5)): E[h_k | s] = m_k = (w_k + a_k V) / (1 - b_k) mit
  # V = sum pi w/(1 - b) / (1 - sum pi a/(1 - b)). w = (1e-6, 4e-6), a = (0,05; 0,1), b = (0,9; 0,8):
  # sum pi w/(1 - b) = 0,5 (1e-5) + 0,5 (2e-5) = 1,5e-5, sum pi a/(1 - b) = 0,25 + 0,25 = 0,5, also V = 3e-5,
  # m_1 = (1e-6 + 1,5e-6)/0,1 = 2,5e-5, m_2 = (4e-6 + 3e-6)/0,2 = 3,5e-5. Mit gamma = (0,04; 0,08) und
  # alpha = (0,03; 0,06) gilt a = alpha + gamma/2 = (0,05; 0,1), also dieselben Werte.
  P0 <- matrix(0.5, 2, 2)
  u1 <- ms_info(c(1e-6, 4e-6), c(0.05, 0.1), c(0.9, 0.8), c(0, 0), P0)$unc
  u2 <- ms_info(c(1e-6, 4e-6), c(0.03, 0.06), c(0.9, 0.8), c(0.04, 0.08), P0)$unc
  # Beharrende Regime: geschlossene Lösung des linearen Systems (ms_soll); in einer unabhängigen Simulation
  # (4000 Ketten, je 5000 Zeilen) traf sie 1,0381e-4, die Näherung mit unabhängigen Regimen 1,0000e-4 nicht.
  P <- matrix(c(0.99, 0.02, 0.01, 0.98), 2)
  om <- c(2e-6, 1e-5); al <- c(0.05, 0.1); be <- c(0.9, 0.8); ga <- c(0.04, 0.08)
  so <- ms_soll(om, al, be, ga, P)
  u3 <- ms_info(om, al, be, ga, P)$unc
  # Simulation mit dem Kern: mu = phi = lambda = 0, z symmetrisch mit mittlerem Quadrat 1 (E z^2 1(z < 0) = 1/2),
  # 10^6 Zeilen; Monte-Carlo-Fehler der mittleren quadrierten Rendite rund 0,75 % (aus der Streuung von Teilpfaden).
  z <- qnorm((seq_len(2000) - 0.5) / 2000); z <- z / sqrt(mean(z^2))
  s <- sl$.sl_stream(7)
  g <- sl$.sl_boot_ms_garch(1000000L, 0L, 1L, 2L, c(0, 0), om, al, be, ga, c(0, 0), c(0, 0), P, matrix(0, 2, 2),
                            diag(so$H), so$pi, list(1:2000, 1:2000), z, integer(0), numeric(0), numeric(0),
                            numeric(0), numeric(0), logical(0), numeric(0), NULL, stream = s)
  r <- g$ret[-(1:2000), 1] - 1
  tabelle("MS-GARCH: Langfrist-Varianz und simulierte Varianz",
    wert(u1, c(2.5e-5, 3.5e-5), tol = 1e-13, quelle = "Handrechnung (Herleitung im Test)"),
    wert(u2, c(2.5e-5, 3.5e-5), tol = 1e-13, quelle = "Handrechnung (Herleitung im Test)"),
    wert(u3, diag(so$H), tol = 1e-12, quelle = "geschlossene Lösung (lineares System, Herleitung im Test)"),
    wert(mean(r^2), so$V, tol = 0.025, quelle = "Haas, Mittnik, Paolella (2004): E[eps^2] im stationären Zustand"),
    bed(abs(mean(r^2) / 1e-4 - 1) > 0.025, quelle = "Näherung mit unabhängigen Regimen trifft nicht"))
})

# Seit 1.7.1: Start der Pfade aus den Daten, Regimemittel mit den geglätteten Wahrscheinlichkeiten, Kennzahlen. Soll
# unabhängig von SimLev: Hamilton-Filter mit h1 = var(y) und Start in der stationären Verteilung, Rückwärtsschritt von
# Kim (1994) xs[t, i] = filt[t, i] sum_j P[i, j] xs[t + 1, j] / pred[t + 1, j]; Start h0[j, k] = sum_t xs[t, j] h[t, k] /
# sum_t xs[t, j]; mu_k = sum_t xs[t, k] y_t / sum_t xs[t, k] + c mit sum_k pi_k mu_k = mean(y).
ms_glatt <- function(y, om, al, be, ga, P) {
  n <- length(y); K <- length(om); pi <- c(P[2, 1], P[1, 2]) / (P[1, 2] + P[2, 1])
  H <- F <- Pr <- matrix(0, n, K); h <- rep(var(y), K); pr <- pi
  for (t in seq_len(n)) {
    if (t > 1) h <- om + (al + ga * (y[t - 1] < 0)) * y[t - 1]^2 + be * h
    H[t, ] <- h; Pr[t, ] <- pr
    f <- pr * exp(-0.5 * y[t]^2 / h) / sqrt(2 * pi_c * h); F[t, ] <- f / sum(f); pr <- as.vector(F[t, ] %*% P)
  }
  S <- F
  for (t in (n - 1):1) S[t, ] <- F[t, ] * as.vector(P %*% (S[t + 1, ] / Pr[t + 1, ]))
  w <- colSums(S); h0 <- sapply(seq_len(K), function(k) colSums(S * H[, k]) / w)
  m <- colSums(S * y) / w
  list(h0 = h0, mu = m + (mean(y) - sum(pi * m)), pi = pi)
}
pi_c <- base::pi

test_that("MS-GARCH: Start aus den Daten, Mittel mit Stichprobenmittel, Kennzahl der Trennung, Warnmerker der Pfade", {
  n <- 300L; t <- seq_len(n); y <- 0.01 * sin(t * 0.7) * (1 + (t > 150)) + 2e-4
  reg <- as.integer(1 + (t > 150))
  om <- c(2e-6, 1e-5); al <- c(0.05, 0.1); be <- c(0.9, 0.8); ga <- c(0.04, 0.08); P <- matrix(c(0.97, 0.05, 0.03, 0.95), 2)
  so <- ms_glatt(y, om, al, be, ga, P)
  r0 <- .Call(sl$C_sl_bst_ms_info, y, reg, rep(1e-4, n), om, al, be, ga, as.double(P), c(0L, 0L, 1L))
  d <- diag(so$h0)
  # Pfadstart: Varianz konstant (alpha = gamma = omega = 0, beta = 1), also mittlere Varianz = Start; Merker hoch genau
  # über dem 4-Fachen von vref
  z <- c(-1, 1); s <- sl$.sl_stream(3)
  gen <- function(vref) sl$.sl_boot_ms_garch(20L, 0L, 1L, 2L, c(0, 0), c(0, 0), c(0, 0), c(1, 1), c(0, 0), c(0, 0), c(0, 0),
                                             diag(2), matrix(0, 2, 2), c(1, 1), c(1, 0), list(1:2, 1:2), z, integer(0),
                                             numeric(0), numeric(0), numeric(0), numeric(0), logical(0), numeric(0), NULL,
                                             h_start = matrix(4e-4, 2, 2), vref = vref, stream = s)
  g1 <- gen(1e-4 * (1 - 1e-9)); g2 <- gen(1e-4 * (1 + 1e-9))
  tabelle("MS-GARCH: Start, Mittel, Kennzahlen (seit 1.7.1)",
    wert(r0$h0, so$h0, tol = 1e-12, quelle = "Kim (1994), Rückwärtsschritt; Herleitung im Test"),
    wert(r0$mu, so$mu, tol = 1e-12, quelle = "geglättet gewichtete Mittel mit gemeinsamer Verschiebung"),
    wert(sum(r0$stat * r0$mu), mean(y), tol = 1e-14, quelle = "sum pi_k mu_k = Stichprobenmittel"),
    wert(r0$kenn, c(var(y), sqrt(max(d) / min(d)), as.numeric(sqrt(max(d) / min(d)) < 1.5)), tol = 1e-12,
         quelle = "Stichprobenvarianz, Volatilitätsverhältnis der Regime, Grenze 1,5"),
    ident(g1$hoch, TRUE, quelle = "mittlere Varianz 4e-4 > 4 vref"), ident(g2$hoch, FALSE, quelle = "4e-4 < 4 vref"),
    wert(abs(g1$ret[, 1] - 1), rep(0.02, 20), tol = 1e-15, quelle = "Schock sqrt(4e-4) |z| mit |z| = 1"))
})

# Reihe ohne Schwankungscluster (gleichverteilte Folge frac(t sqrt 2), deterministisch): die ML-Schätzung landet am Rand
frac2 <- function(n) { t <- seq_len(n) * sqrt(2); 0.01 * (t - floor(t) - 0.5) + 3e-4 }

test_that("GARCH: Randlösung fällt auf konstante Schwankung zurück, konstante Reihe läuft, Startvarianz der Kopplung > 0", {
  e <- frac2(300)
  f <- NULL
  expect_message(f <- sl$.fit_garch11(e, quiet = TRUE), "konstante Schwankung")
  g <- NULL
  expect_message(g <- sl$.fit_garch11(e, gjr = TRUE, quiet = TRUE), "konstante Schwankung")
  # konstante Reihe: Pfad = 100 (1 + 3e-4)^t (bis 1.6.6 Rohfehler "argument is of length zero")
  dk <- data.frame(a = rep(1.0003, 120))
  bk <- leise(bootstrap(dk, bootstrap_config(c(a = "a")), "garch", n = 1, seed = 1, cores = 1, progress = FALSE))
  # Reihe mit Randlösung: Pfade mit konstanter Schwankung, Varianz der Pfadrenditen = Stichprobenvarianz (z = die
  # standardisierten Renditen, eps = sd z)
  dr <- data.frame(a = 1 + e)
  br <- leise(bootstrap(dr, bootstrap_config(c(a = "a")), "garch", n = 1, path_length = 300, seed = 1, cores = 1,
                        progress = FALSE))
  x <- diff(log(br$paths[[1]][, 1]))
  tabelle("GARCH: Rückfall auf konstante Schwankung",
    ident(f$method, "konstant", quelle = "Antwort des Nutzers (Rückfall bei entarteter Schätzung) (Rückfall mit Hinweis)"),
    wert(c(f$mu, f$omega, f$alpha, f$beta, f$gamma, f$persistence, f$s2_init), c(mean(e), var(e), 0, 0, 0, 0, var(e)),
         tol = 1e-14, quelle = "Antwort des Nutzers (Rückfall bei entarteter Schätzung): omega = Stichprobenvarianz, alpha = beta = 0"),
    ident(g$method, "konstant", quelle = "Antwort des Nutzers (Rückfall bei entarteter Schätzung)"),
    wert(unname(bk$paths[[1]][, 1]), 100 * cumprod(c(1, rep(1.0003, 120))), tol = 1e-13,
         quelle = "Handrechnung: konstante Rendite 3e-4"),
    bed(all(is.finite(x)), length(x) == 300L, quelle = "Lauf ohne Abbruch"),
    pruef(expect_error(sl$.sl_boot_garch(10L, 0L, 2L, 0, 1e-4, 0, 0, 0, 1e-4, rep(0.5, 20), 1:20, 1L, 0, 0, 0, 0,
                                         FALSE, 0, matrix(0.5, 20, 1), stream = sl$.sl_stream(1)),
                       "Startvarianz <= 0"), quelle = "Antwort des Nutzers (Rückfall bei entarteter Schätzung): cross_init prüft omega > 0 und Startvarianz > 0"))
})

test_that("GJR-GARCH: Persistenz und Startvarianz mit kappa = mean(z^2 1(z < 0)); Drift wählbar", {
  set.seed(5); n <- 2000
  e <- numeric(n); h <- 1e-4
  for (i in seq_len(n)) {   # GJR-Daten mit schiefen Schocks (z = (chi^2_3 - 3)/sqrt(6), gespiegelt)
    zz <- -(stats::rchisq(1, 3) - 3) / sqrt(6)
    e[i] <- 3e-4 + sqrt(h) * zz
    h <- 2e-6 + (0.03 + 0.1 * (e[i] < 3e-4)) * (e[i] - 3e-4)^2 + 0.88 * h
  }
  f <- leise(sl$.fit_garch11(e, gjr = TRUE))
  kappa <- mean(f$z^2 * (f$z < 0))
  pers <- f$alpha + f$beta + kappa * f$gamma
  ret <- matrix(1 + e, ncol = 1, dimnames = list(NULL, "a"))
  cfg <- bootstrap_config(c(a = "a"))
  im <- leise(sl$.prepare_method_info(ret, cfg, "garch", list()))
  is <- leise(sl$.prepare_method_info(ret, cfg, "garch", list(garch_drift = "sample")))
  tabelle("GJR-GARCH: kappa der gezogenen Residuen; Drift",
    ident(f$method, "ml", quelle = "Daten mit GJR-Effekt"),
    bed(kappa > 0.55, quelle = "schiefe Residuen: kappa deutlich über 1/2"),
    wert(f$persistence, pers, tol = 1e-14, quelle = "Antwort des Nutzers (GJR-Startvarianz): Persistenz alpha + beta + kappa gamma"),
    wert(f$s2_init, f$omega / (1 - pers), tol = 1e-14, quelle = "Antwort des Nutzers (GJR-Startvarianz): Startvarianz omega / (1 - Persistenz)"),
    wert(is$garch$mu, mean(e), tol = 1e-14, quelle = "Antwort des Nutzers (Drift wählbar): Drift = Stichprobenmittel"),
    bed(im$garch$mu != is$garch$mu, quelle = "Antwort des Nutzers (Drift wählbar): Standard bleibt der Modellwert"),
    pruef(expect_error(leise(bootstrap(data.frame(a = 1 + e), cfg, "garch", n = 1, params = list(garch_drift = "x"),
                                       progress = FALSE)), "garch_drift"), quelle = "nur model oder sample"))
})

# Reihen aus einem GARCH(1,1)-/GJR-Erzeuger mit bekannter Wahrheit (Tagesvolatilität 1 %, mu = 3e-4, Persistenz 0,98,
# Start stationär, 2000 Tage Vorlauf; a = alpha, b = beta, g = gamma; out: Rendite am Tag n %/% 2 ersetzt), als Kurse
# geschrieben und wieder als Renditen gelesen. Die vier Seeds stammen aus einer Simulationsstudie zu entarteten Schätzungen.
gen_g2 <- function(a, b, g, n, seed, out = 0) {
  set.seed(seed); N <- 2000L + n; z <- rnorm(N); om <- 0.01^2 * (1 - (a + g / 2 + b)); h <- 0.01^2; r <- numeric(n)
  for (t in seq_len(N)) { e <- sqrt(h) * z[t]; if (t > 2000L) r[t - 2000L] <- 3e-4 + e; h <- om + (a + (if (e < 0) g else 0)) * e * e + b * h }
  if (out != 0) r[n %/% 2] <- out
  px <- 100 * cumprod(c(1, 1 + r)); px[-1] / px[-length(px)] - 1
}

test_that("GARCH: Rand bei omega nahe 0 relativ, Startvarianz im Band, gemeinsame Warnung (seit 1.7.1)", {
  yk <- gen_g2(0.08, 0.90, 0, 2500L, 172250139L, -0.30)   # ein Tag -30 %, GJR: ML mit omega um 1e-35
  y5 <- gen_g2(0.08, 0.90, 0, 500L, 172230016L)           # GARCH: Persistenz fast 1, Langfrist-Niveau weit über den Daten
  y3 <- gen_g2(0.08, 0.90, 0, 250L, 172220015L, -0.30)    # GJR: Persistenz mit kappa der Residuen über 1
  y0 <- gen_g2(0.08, 0.90, 0, 1250L, 172240001L)          # gewöhnliche Schätzung
  raw <- leise(sl$.sl_garch11_fit(yk, TRUE))
  fk <- leise(sl$.fit_garch11(yk, gjr = TRUE, quiet = TRUE))
  f5 <- leise(sl$.fit_garch11(y5, quiet = TRUE)); f3 <- leise(sl$.fit_garch11(y3, gjr = TRUE, quiet = TRUE))
  f0 <- leise(sl$.fit_garch11(y0, quiet = TRUE))
  lv <- function(f, y) f$omega / (1 - f$persistence) / var(y)
  k3 <- mean(f3$z^2 * (f3$z < 0))
  cfg <- bootstrap_config(c(a = "a"))
  inf <- function(y, m) { w <- character(0)
    withCallingHandlers(suppressMessages(sl$.prepare_method_info(matrix(1 + y, ncol = 1, dimnames = list(NULL, "a")), cfg, m, list())),
                        warning = function(x) { w <<- c(w, conditionMessage(x)); invokeRestart("muffleWarning") })
    w }
  w5 <- inf(y5, "garch"); w3 <- inf(y3, "gjr_garch"); w0 <- inf(y0, "garch")
  bk <- leise(bootstrap(data.frame(a = 100 * cumprod(c(1, 1 + yk))), bootstrap_config(c(a = "a"), input = "prices"), "gjr_garch",
                        n = 20, path_length = 500, seed = 1, cores = 1, progress = FALSE))
  vk <- sd(unlist(lapply(bk$paths, function(p) p[-1, 1] / p[-nrow(p), 1] - 1))) / sd(yk)
  tabelle("GARCH: Rand relativ, Startvarianz, Warnung",
    bed(raw$omega > 0, raw$omega / var(yk) <= 1e-6, max(raw$alpha, raw$alpha + raw$gamma) > 1e-6,
        quelle = "rohe ML-Lösung: omega > 0, aber vernachlässigbar gegen die Stichprobenvarianz, Reaktion auf Schocks vorhanden"),
    ident(fk$method, "konstant", quelle = "Rand seit 1.7.1: omega <= 1e-6 x Stichprobenvarianz (bis 1.7.0 nur omega > 0)"),
    wert(c(fk$s2_init, fk$warn, fk$lv_ratio), c(var(yk), 0, 1), tol = 1e-14, quelle = "konstante Schwankung: Start Stichprobenvarianz, kein Merker"),
    bed(vk > 0.5, quelle = "Pfade stehen nicht still (bis 1.7.0 Pfadvolatilität rund 1e-5 der Daten)"),
    bed(f5$method == "ml", f5$persistence >= 0.99, f5$persistence < 1, sqrt(lv(f5, y5)) > 2, quelle = "Lage der Schätzung"),
    ident(f5$warn, 5L, quelle = "Merker 1 (Persistenz ab 0,99) und 4 (Langfrist-Volatilität außerhalb 0,5- bis 2-fach)"),
    wert(c(f5$s2_init, f5$lv_ratio), c(var(y5), sqrt(lv(f5, y5))), tol = 1e-12, quelle = "außerhalb des Bands: Start bei der Stichprobenvarianz"),
    ident(w5, sl$chk_msg("m.prepare_method_info", paste(sl$chk_msg("m.garch_w_pers", f5$persistence), sl$chk_msg("m.garch_w_lang", sqrt(lv(f5, y5))), sep = "; ")),
          quelle = "eine gemeinsame Warnung mit beiden Gründen"),
    wert(f3$persistence, f3$alpha + f3$beta + k3 * f3$gamma, tol = 1e-14, quelle = "GJR-Persistenz mit kappa der gezogenen Residuen"),
    bed(f3$persistence > 1, f3$alpha + f3$beta + f3$gamma / 2 < 1, quelle = "Schranke der Schätzung mit 1/2, Persistenz der Pfade mit kappa über 1"),
    ident(c(f3$warn, is.na(f3$lv_ratio)), c(3L, 1L), quelle = "Merker 1 und 2 (Persistenz ab 1), kein Langfrist-Niveau"),
    wert(f3$s2_init, var(y3), tol = 1e-14, quelle = "Start bei der Stichprobenvarianz"),
    ident(w3, sl$chk_msg("m.prepare_method_info", sl$chk_msg("m.garch_w_instat", f3$persistence)), quelle = "Text sagt Persistenz ab 1 (bis 1.7.0 'nahe IGARCH')"),
    ident(c(f0$warn, length(w0)), c(0L, 0L), quelle = "gewöhnliche Schätzung ohne Warnung"),
    wert(f0$s2_init, f0$omega / (1 - f0$persistence), tol = 1e-14, quelle = "im Band: Start bei omega / (1 - Persistenz)"))
})

test_that("reset spiegelt jedes Segment, auch das erste, mit Wahrscheinlichkeit 1/2 um das Spaltenmittel; Abbruch bei v >= 2 bzw. Spiegelbild <= 0", {
  # Jeder Pfadtag ist v_t oder 2 mu - v_t; mu = 8,01/8 = 1,00125, also 2 mu - v = 2,0025 - v. Mit p_break = 1 beginnt an
  # jedem Tag ein Segment mit eigenem Münzwurf: in 400 Pfaden kommen je Zeile genau diese beiden Werte vor.
  d <- data.frame(a = c(1.01, 0.99, 1.02, 1.00, 1.03, 0.98, 1.01, 0.97))
  b <- leise(bootstrap(d, bootstrap_config(c(a = "a")), "reset", n = 400, params = list(p_break = 1), seed = 1,
                       cores = 1, progress = FALSE))
  r1 <- sapply(b$paths, function(P) P[-1, 1] / P[-nrow(P), 1])
  ist_zeile <- lapply(seq_len(8), function(t) sort(unique(round(r1[t, ], 12))))
  soll_zeile <- lapply(seq_len(8), function(t) sort(c(d$a[t], round(2.0025 - d$a[t], 12))))
  d2 <- d; d2$a[3] <- 2.5
  d3 <- data.frame(a = c(0.3, 0.3, 0.3, 1.5, 0.3, 0.3))   # mu = 0,5: 2 mu - 1,5 = -0,5
  tabelle("reset: Spiegelung 2 mu - v",
    ident(ist_zeile, soll_zeile, quelle = "Handrechnung (Herleitung im Test)"),
    pruef(expect_error(leise(bootstrap(d2, bootstrap_config(c(a = "a")), "reset", n = 1, progress = FALSE)),
                       "Zeile 3 der Spalte 'a' ist >= 2"), quelle = "Antwort des Nutzers (reset): Abbruch bei v >= 2"),
    pruef(expect_error(leise(bootstrap(d3, bootstrap_config(c(a = "a")), "reset", n = 1, progress = FALSE)),
                       "Zeile 4 der Spalte 'a' liegt nicht unter dem doppelten Spaltenmittel"),
          quelle = "Spiegelbild <= 0 wäre ein Kurs <= 0"))

  # Sollwerte der Spiegelung (schnelle Größe: 60 Tage, 4000 Pfade; Schranken 5 Zufallsfehler ZF): s_t = +1 (Pfadtag
  # v_t) bzw. -1 (2 mu - v_t). Münzwurf je Segment: jeder Tag mit 1/2 gespiegelt (ZF sqrt(1/4 / 4000) = 0,0079, also
  # |E[s_t]| = |1 - 2 Anteil| <= 0,08), sichtbarer Wechsel je Tag mit p/2 (Bruch mal 1/2), unabhängig vom Zustand,
  # mittleres s_t s_t+1 = 1 - p; p_break = 0: jeder Pfad sind die Daten oder ihr volles Spiegelbild, Pfadmittel = mu.
  n <- 60L; m <- 4000L
  v <- 1 + 3e-4 + 0.01 * sin(1.3 * seq_len(n)); mu <- mean(v)
  zeichen <- function(p) {
    bb <- leise(bootstrap(data.frame(a = v), bootstrap_config(c(a = "a")), "reset", n = m, params = list(p_break = p),
                          seed = 7, cores = 1, progress = FALSE))
    R <- sapply(bb$paths, function(P) P[-1, 1] / P[-nrow(P), 1])
    S <- ifelse(abs(R - v) <= 1e-9, 1, ifelse(abs(R - (2 * mu - v)) <= 1e-9, -1, NA))
    list(R = R, S = S)
  }
  fenster <- list(1L, 2:10, 11:30, 31:60)
  for (p in c(0.05, 0.2)) {
    S <- zeichen(p)$S
    a <- S[-n, ]; z <- S[-1, ]
    wz <- function(sel) { w <- mean(a[sel] != z[sel]); zf <- sqrt(p / 2 * (1 - p / 2) / sum(sel)); abs(w - p / 2) / zf }
    tabelle(sprintf("reset: Sollwerte der Spiegelung, p_break = %g", p),
      ident(sum(is.na(S)), 0L, quelle = "jeder Pfadtag ist v oder 2 mu - v"),
      bed(all(vapply(fenster, function(f) abs(mean(S[f, ] < 0) - 0.5) <= 0.04, NA)), quelle = "Anteil gespiegelt an Tag 1 und je Fenster 1/2 (5 ZF)"),
      bed(max(abs(rowMeans(S))) <= 0.08, quelle = "Impulsprobe |E[s_t]| je Tag (5 ZF)"),
      bed(wz(a == a) <= 5, quelle = "sichtbare Wechsel je Tag p/2 (5 ZF)"),
      bed(wz(a > 0) <= 5 && wz(a < 0) <= 5, quelle = "Wechsel nach ungespiegelt und nach gespiegelt je p/2"),
      bed(abs(mean(a * z) - (1 - p)) <= 10 * sqrt(p / 2 * (1 - p / 2) / length(a)), quelle = "Mittel s_t s_t+1 = 1 - p"))
  }
  z0 <- zeichen(0)
  tabelle("reset: p_break = 0",
    bed(all(apply(z0$S, 2, function(s) all(s == s[1]))), quelle = "Pfad = Daten oder volles Spiegelbild"),
    bed(abs(mean(z0$S[1, ] < 0) - 0.5) <= 0.04, quelle = "je etwa die Hälfte (5 ZF)"),
    wert(unname(colMeans(z0$R)), rep(mu, m), tol = 1e-13, quelle = "Pfadmittel = Datenmittel (2 mu - mittel(v) = mu)"))
})

test_that("evt: Kopplung joint als Standard, Randtag mit der nächsten Überschreitung; Abbruch mit Rat", {
  n <- 400; t <- seq_len(n)
  a <- 1 + 0.02 * qnorm(((t * sqrt(2)) %% 1) * 0.98 + 0.01)
  b <- 1 + 0.005 * sin(0.7 * t) - 0.3 * (a - 1)
  ret <- cbind(a = a, b = b)
  cfg <- bootstrap_config(c(a = "a", b = "b"))
  info <- leise(sl$.prepare_method_info(ret, cfg, "evt", list()))
  l <- info$left; r <- info$right
  zieh <- function(joint) sl$.sl_boot_evt(ret, 0L, 3000L, l$prob, l$thresh, l$scale, l$shape, l$pool, r$prob,
                                         r$thresh, r$scale, r$shape, r$pool, info$bulk,
                                         stream = sl$.sl_stream(3), joint = joint)
  gj <- zieh(TRUE); gr <- zieh(FALSE)
  li <- which(gj$idx %in% l$pool); re <- which(gj$idx %in% r$pool)
  x <- l$thresh - gj$ret[li, 1]                         # gezogene Überschreitungen links
  exc <- l$thresh - a[l$pool]
  naechst <- vapply(seq_along(li), function(i) abs(exc[match(gj$idx[li[i]], l$pool)] - x[i]) <= min(abs(exc - x[i])), NA)
  # kurze Reihe: 60 Werte, tail_prob 0,05: Schwelle Typ 7 an Stelle 1 + 59 0,05 = 3,95, also 3 Werte darunter
  d60 <- data.frame(a = a[1:60])
  # 10 gleiche kleinste Werte: Schwelle an Stelle 1 + 199 0,05 = 10,95 liegt über ihnen, 10 gleiche Überschreitungen
  d10 <- data.frame(a = a[1:200]); d10$a[order(d10$a)[1:10]] <- min(d10$a) - 0.01
  tabelle("evt: Kopplung und Randtag",
    ident(bootstrap_config(c(a = "a"))$cross, "joint", quelle = "Antwort des Nutzers (Kopplung): Standard joint"),
    ident(info$joint, TRUE, quelle = "Antwort des Nutzers (Kopplung): cross auch bei evt"),
    bed(length(li) > 20, length(re) > 20, quelle = "Fall trifft beide Ränder"),
    wert(gj$ret[c(li, re), 2], b[gj$idx[c(li, re)]], tol = 0, quelle = "joint: übrige Reihe unverändert aus dem Randtag"),
    wert(gr$ret[li, 2], gr$ret[li, 1] * b[gr$idx[li]] / a[gr$idx[li]], tol = 1e-15,
         quelle = "ratio: gezogene Referenz mal historisches Verhältnis"),
    bed(all(naechst), quelle = "Antwort des Nutzers (Kopplung): Randtag passend zur Stärke der gezogenen Krise"),
    pruef(expect_error(leise(bootstrap(d60, bootstrap_config(c(a = "a")), "evt", n = 1, progress = FALSE)),
                       "nur 3 Werte jenseits der Schwelle.*tail_prob vergr.*method = \"raw\""),
          quelle = "Antwort des Nutzers (evt bei kurzen Reihen): Abbruch mit Rat"),
    pruef(expect_error(leise(bootstrap(d10, bootstrap_config(c(a = "a")), "evt", n = 1, progress = FALSE)),
                       "nicht bestimmbar: alle 10 Werte"), quelle = "Antwort des Nutzers (gleiche Überschreitungen): Abbruch bei Spannweite 0"))
})

test_that("Standardverfahren stationary; gleichmäßige Pfadauswahl; Richtung und Wilson-Intervall der Auswertung", {
  d <- data.frame(a = 1 + frac2(200))
  b <- leise(bootstrap(d, bootstrap_config(c(a = "a")), n = 2, seed = 1, cores = 1, progress = FALSE))
  # Pfadauswahl floor(i N / m) + 1: N = 10, m = 4 -> 1, 3, 6, 8; N = 9, m = 3 -> 1, 4, 7
  # Wilson (1927), z = qnorm(0,975): p = 0, n = 1000: obere Grenze z^2 / (n + z^2) = 3,8414588 / 1003,8414588;
  # p = 0,5, n = 4: Mitte 0,5, halbe Breite z sqrt(1/16 + z^2/64) / (1 + z^2/4) = 0,34996101
  z <- qnorm(0.975)
  w0 <- sl$.research_vec(33L, c(rep(0, 1000), rep(1, 1000)), c(0, 1000, 1000, 0, 1), 8L)
  w5 <- sl$.research_vec(33L, c(1, 1, 0, 0, rep(1, 4)), c(0, 4, 4, 0, 1), 8L)
  pa <- c(0.1, 0.2, 0.3); pb <- c(0.2, 0.3, 0.4)
  kl <- vapply(0:2, function(ri) sl$.research_vec(33L, c(pa, pb, rep(1, 3)), c(1, 3, 3, ri, 1), 12L)[1L], 0)
  st <- structure(list(results = data.frame(strategy = "s", path = 1:1000, weight = 1, cagr = 0.05)),
                  class = "SimLevBootstrapStudy")
  pr <- bootstrap_probability(st, cagr < 0)
  tabelle("Standardverfahren, Pfadauswahl, Studie",
    ident(b$method, "stationary", quelle = "Antwort des Nutzers (Standardverfahren): Blöcke als Standard"),
    ident(formals(bootstrap)$method, "stationary", quelle = "Antwort des Nutzers (Standardverfahren)"),
    ident(.Call(sl$C_sl_dep_path_pick, 10, 4, 1L), c(1L, 3L, 6L, 8L), quelle = "Handrechnung (Herleitung im Test)"),
    ident(.Call(sl$C_sl_dep_path_pick, 9, 3, 1L), c(1L, 4L, 7L), quelle = "Handrechnung (Herleitung im Test)"),
    ident(.Call(sl$C_sl_bst_richtung, c("sd", "lpm", "taxes", "max_drawdown", "cagr", "sharpe", "skewness", "eigene"), 1L),
          c(1L, 1L, 1L, 1L, 0L, 0L, 2L, 2L), quelle = "Antwort des Nutzers (Studien): sd, lpm, taxes kleiner ist besser, unklare neutral"),
    ident(.Call(sl$C_sl_bst_richtung, c("sd", "max_drawdown", "skewness"), 0L), c(0L, 1L, 0L),
          quelle = "Regel 0 wie bis 1.6.6 (param_plateau)"),
    wert(kl, c(0, 1, 0), tol = 0, quelle = "Richtung 0 größer, 1 kleiner, 2 Anteil größer (Strategie überall kleiner)"),
    wert(w0[7:8], c(0, 3.841458820694124 / 1003.841458820694), tol = 1e-12, quelle = "Wilson (1927), Handrechnung"),
    wert(w5[7:8], c(0.5 - 0.3499610108478506, 0.5 + 0.3499610108478506), tol = 1e-12, quelle = "Wilson (1927)"),
    wert(c(pr$probability, pr$se, pr$lower, pr$upper), c(0, 0, 0, z^2 / (1000 + z^2)), tol = 1e-12,
         quelle = "Antwort des Nutzers (Studien): Intervall auch bei p = 0"))
})

test_that("Zwischendateien einer Studie tragen Kenndaten; fremde und alte Dateien werden abgelehnt", {
  set.seed(2); n <- 400
  p <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
  p$aktien <- 100 * cumprod(1 + rnorm(n, 3e-4, 0.01))
  cfg <- bootstrap_config(c(akt = "aktien"), input = "prices")
  strat <- list(etf = create_strategy(akt = asset_config("etf", "bnh")))
  dir <- tempfile("chunks"); on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  lauf <- function(nn, d = dir) leise(bootstrap_study(p, cfg, "stationary", n = nn, params = list(L = 20),
                                                      path_length = 200, strategies = strat, seed = 1, cores = 1,
                                                      chunk_size = 2, chunk_dir = d, progress = FALSE))
  s1 <- lauf(4); s2 <- lauf(4)
  alt <- tempfile("alt"); dir.create(alt); on.exit(unlink(alt, recursive = TRUE), add = TRUE)
  saveRDS(list(1, 2), file.path(alt, paste0(sl$.chunk_stem(1, 1, "none", 0), "_r.rds")))
  tabelle("Zwischendateien mit Kenndaten",
    ident(s2$results, s1$results, quelle = "gleicher Lauf liest die eigenen Dateien"),
    pruef(expect_error(lauf(6), "anderen Einstellungen"), quelle = "Antwort des Nutzers (Studien): fremde Datei abgelehnt"),
    pruef(expect_error(lauf(4, alt), "keine Kenndaten"), quelle = "Antwort des Nutzers (Studien): alte Datei abgelehnt"))
})

test_that("Plateau einer ganzzahligen Kennzahl ist das einmal gerundete Mittel", {
  # Gitter mit fünf Punkten, Nachbarn im Abstand 1: {1, 2}, {1, 2, 3}, {2, 3, 4}, {3, 4, 5}, {4, 5}. Für ganze Zahlen
  # ist die Summe genau, das Mittel also Summe / Anzahl einmal gerundet: 211/2, 321/3, 257/3, 134/3, 24/2
  PT <- data.frame(id = 1:5, a = c(0, 2.5, 5, 7.5, 10), sharpe = c(0.1, 0.3, 0.2, 0.5, 0.4),
                   trades = c(82L, 129L, 110L, 18L, 6L), error = NA_character_)
  x <- structure(list(results = PT, params = "a", method = "grid", space = param_space(a = param_range(0, 10, n = 5)),
                      objective = "sharpe", maximize = TRUE, elapsed = 0), class = "SimLevParamSearch")
  p <- param_plateau(x, metric = "trades")
  tabelle("Plateau ganzer Zahlen",
    ident(p$plateau_mean, c(211, 321, 257, 134, 24) / c(2, 3, 3, 3, 2),
          quelle = "Mittel ganzer Zahlen: genaue Summe durch Anzahl; Handrechnung"),
    ident(p$plateau_min, c(82, 82, 18, 6, 6), quelle = "ungünstigster Wert der Nachbarn (größer ist besser)"))
})

test_that("GARCH: rohe Residuen wählbar (garch_resid = \"raw\"), Standard zentriert und auf Streuung 1 (seit 1.7.1)", {
  # Sollwert roh: z = (e - mu) / sqrt(s2) mit mu und s2 der Schätzung, ohne Nachnormierung (wie arch std_resid);
  # kappa der GJR-Persistenz aus den gezogenen Residuen.
  y0 <- gen_g2(0.08, 0.90, 0, 1250L, 172240001L)
  y1 <- gen_g2(0.03, 0.88, 0.1, 2000L, 172240002L)
  fn <- leise(sl$.fit_garch11(y0, quiet = TRUE)); fr <- leise(sl$.fit_garch11(y0, quiet = TRUE, raw = TRUE))
  gn <- leise(sl$.fit_garch11(y1, gjr = TRUE, quiet = TRUE)); gr <- leise(sl$.fit_garch11(y1, gjr = TRUE, quiet = TRUE, raw = TRUE))
  roh <- (y0 - fr$mu) / sqrt(fr$s2); roh1 <- (y1 - gr$mu) / sqrt(gr$s2)
  kr <- mean(gr$z^2 * (gr$z < 0))
  ret <- matrix(1 + y1, ncol = 1, dimnames = list(NULL, "a")); cfg <- bootstrap_config(c(a = "a"))
  i0 <- leise(sl$.prepare_method_info(ret, cfg, "gjr_garch", list()))
  i1 <- leise(sl$.prepare_method_info(ret, cfg, "gjr_garch", list(garch_resid = "normalized")))
  i2 <- leise(sl$.prepare_method_info(ret, cfg, "gjr_garch", list(garch_resid = "raw")))
  tabelle("GARCH: rohe oder normierte Residuen",
    ident(c(fn$method, gn$method), c("ml", "ml"), quelle = "gewöhnliche Schätzungen"),
    wert(fr$z, roh, tol = 1e-12, quelle = "Sollwert roh: z = (e - mu) / sqrt(s2), arch std_resid"),
    wert(gr$z, roh1, tol = 1e-12, quelle = "Sollwert roh (GJR): z = (e - mu) / sqrt(s2)"),
    ident(fr[c("mu", "omega", "alpha", "beta", "s2")], fn[c("mu", "omega", "alpha", "beta", "s2")],
          quelle = "Schätzung und Filter unabhängig von der Wahl"),
    wert(c(mean(fn$z), sd(fn$z)), c(0, 1), tol = 1e-14, quelle = "Standard: zentriert und auf Streuung 1"),
    bed(abs(mean(fr$z)) > 1e-6, quelle = "roh: Mittel der Residuen nicht 0"),
    wert(gr$persistence, gr$alpha + gr$beta + kr * gr$gamma, tol = 1e-14,
         quelle = "Persistenz mit kappa der gezogenen (rohen) Residuen"),
    ident(i1$garch, i0$garch, quelle = "Standard \"normalized\" = Verhalten bis 1.7.0 (bitgleich)"),
    ident(i2$garch$z, gr$z, quelle = "params$garch_resid = \"raw\" reicht die rohen Residuen durch"),
    pruef(expect_error(leise(bootstrap(data.frame(a = 1 + y1), cfg, "garch", n = 1, params = list(garch_resid = "roh"),
                                       progress = FALSE)), "garch_resid"), quelle = "nur normalized oder raw"))
})

# test-abhaengigkeit.R
# Abhaengigkeit (seit 1.6.7): Teiler der Randabhaengigkeit, p-Wert und gueltige Wiederholungen des Regimevergleichs,
# Startraster und Vergleich mit konstanter Korrelation der DCC, Randhinweise fuer den zweiten Copula-Parameter,
# Guete der Vine-Kanten an den gezeigten Parametern, Bootstrap-Intervalle von tail_covar und frueher Abbruch
# unerfuellbarer Stress-Baender. Sollwerte aus Handrechnung und geschlossener Loesung (Herleitung je Test), ohne Blick
# in den Code.
testthat::local_edition(3)

meldungen <- function(expr) {
  m <- character(0); w <- character(0)
  r <- withCallingHandlers(expr,
                           message = function(e) { m <<- c(m, conditionMessage(e)); invokeRestart("muffleMessage") },
                           warning = function(e) { w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning") })
  list(r = r, m = m, w = w)
}

test_that("tail_dependence: vollstaendige Abhaengigkeit gibt genau 1, Teiler k = floor(q (n + 1))", {
  # y = x: die Raenge sind 1 ... n; im unteren Rand liegen genau die k = floor(q (n + 1)) Raenge <= q (n + 1), und alle
  # sind gemeinsam im Rand -> k / k = 1 (oben ebenso). Mit dem frueheren Teiler n q: n = 997, q = 0,07 -> 69 / 69,79.
  set.seed(1)
  for (n in c(100, 333, 997)) {
    x <- rnorm(n)
    q <- c(0.01, 0.03, 0.05, 0.07, 0.1, 0.2)
    q <- q[q * (n + 1) >= 1]
    t <- tail_dependence(x, x, q = q)
    expect_identical(t$lower, rep(1, length(q)))
    expect_identical(t$upper, rep(1, length(q)))
    expect_identical(t$n_lower, as.integer(floor(q * (n + 1) + 1e-9)))
  }
})

test_that("tail_dependence: Handrechnung mit zehn Paaren und q = 0,25", {
  # x = 1 ... 10, y = (3, 1, 2, 4, ..., 10): q (n + 1) = 2,75, k = 2. Unten: Paare mit beiden Raengen <= 2,75: nur
  # (2, 1) -> 1 / 2 = 0,5 (frueher 1 / 2,5 = 0,4). Oben: 11 - Rang <= 2,75, also Raenge 9 und 10: (9, 9), (10, 10) ->
  # 2 / 2 = 1 (frueher 0,8).
  t <- tail_dependence(1:10 + 0, c(3, 1, 2, 4:10) + 0, q = 0.25)
  expect_identical(t$lower, 0.5)
  expect_identical(t$upper, 1)
  expect_identical(c(t$n_lower, t$n_upper), c(1L, 2L))
})

test_that("tail_dependence: kein Rang im Rand gibt NA", {
  # n = 50, q = 0,01: q (n + 1) = 0,51 < 1 -> k = 0, lower und upper NA (frueher 0); q = 0,1: k = 5, Werte endlich.
  set.seed(2)
  t <- tail_dependence(rnorm(50), rnorm(50), q = c(0.01, 0.1))
  expect_true(is.na(t$lower[1]) && is.na(t$upper[1]))
  expect_identical(t$n_lower[1], 0L)
  expect_true(is.finite(t$lower[2]) && is.finite(t$upper[2]))
})

regime_daten <- function(n, hoch, tief, seed) {
  set.seed(seed)
  d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n))
  infl <- 2 + cumsum(rnorm(n, 0, 0.05)); e1 <- rnorm(n); e2 <- rnorm(n)
  rho <- ifelse(infl > stats::median(infl), hoch, tief)
  d$stocks <- 100 * exp(cumsum(0.01 * e1))
  d$bonds <- 100 * exp(cumsum(0.005 * (rho * e1 + sqrt(1 - rho^2) * e2)))
  d$inflation <- infl
  d
}

test_that("dependence_analysis: p-Wert mit Zuschlag, nie 0", {
  # Korrelation 0,9 gegen -0,3 in zwei Regimen zu je rund 750 Tagen: jede Wiederholung zeigt eine positive Differenz,
  # also Anzahl(d <= 0) = 0 und p = min(1, 2 (0 + 1) / (B + 1)) = 2 / 50 = 0,04 bei B = 49 und 2 / 20 = 0,1 bei
  # B = 19 (frueher 0). Alle Wiederholungen gueltig: n_boot = B.
  d <- regime_daten(1500, 0.9, -0.3, 1)
  for (B in c(19L, 49L)) {
    da <- suppressMessages(dependence_analysis(d, c("stocks", "bonds"), conditions = "inflation", B = B, seed = 1,
                                               dcc = FALSE, copulas = FALSE, frequency = "day", n_regimes = 2))
    df <- da$differences
    expect_identical(df$p_pearson, 2 / (B + 1))
    expect_identical(df$p_spearman, 2 / (B + 1))
    expect_identical(df$n_boot, B)
  }
})

test_that("dependence_analysis: zu wenige gueltige Wiederholungen geben NA mit Warnung", {
  # Ein Regime mit genau 10 Perioden: in einer Bootstrap-Ziehung hat es oft weniger als 10 und die Wiederholung
  # zaehlt nicht. Regel: Intervall und p-Wert NA genau dann, wenn weniger als B / 2 Wiederholungen gueltig sind, dann
  # mit Warnung; der Schaetzwert bleibt.
  set.seed(5); n <- 61
  d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "day", length.out = n),
                  stocks = 100 * exp(cumsum(rnorm(n, 0, 0.01))), bonds = 100 * exp(cumsum(rnorm(n, 0, 0.01))),
                  state = c(rep(0, 50), rep(1, 11)))
  for (s in c(1L, 7L)) {                       # seed 1: 59 von 99 gueltig (p endlich), seed 7: 43 (NA)
    r <- meldungen(dependence_analysis(d, c("stocks", "bonds"), conditions = "state", B = 99, seed = s, dcc = FALSE,
                                       copulas = FALSE, frequency = "day", breaks = list(state = c(-Inf, 0.5, Inf))))
    df <- r$r$differences
    expect_identical(r$r$regimes$state$n[2], 10L)
    expect_true(is.finite(df$diff_pearson))
    wenige <- df$n_boot < 99 / 2
    expect_identical(wenige, s == 7L)
    expect_identical(is.na(df$p_pearson), wenige)
    expect_identical(is.na(df$lo_pearson), wenige)
    expect_identical(any(grepl("Bootstrap-Wiederholungen gültig", r$w)), wenige)
    expect_true(df$n_boot < 99)
    # p mit Zuschlag auf den gueltigen Wiederholungen: ein ganzzahliges Vielfaches von 2 / (n_boot + 1)
    if (!wenige) expect_equal(df$p_pearson * (df$n_boot + 1) / 2, round(df$p_pearson * (df$n_boot + 1) / 2), tolerance = 1e-12)
  }
})

dcc_ll <- function(z, rho, a, b) {
  # Korrelationsteil der Quasi-Log-Likelihood von DCC(1,1) fuer zwei Reihen, Q_1 = Qbar (Engle 2002), von Hand
  n <- nrow(z); q11 <- 1; q22 <- 1; q12 <- rho; s <- 0
  for (t in seq_len(n)) {
    if (t > 1) {
      q11 <- (1 - a - b) + a * z[t - 1, 1]^2 + b * q11
      q22 <- (1 - a - b) + a * z[t - 1, 2]^2 + b * q22
      q12 <- (1 - a - b) * rho + a * z[t - 1, 1] * z[t - 1, 2] + b * q12
    }
    r <- q12 / sqrt(q11 * q22)
    s <- s - 0.5 * (log(1 - r^2) + (z[t, 1]^2 - 2 * r * z[t, 1] * z[t, 2] + z[t, 2]^2) / (1 - r^2) -
                      z[t, 1]^2 - z[t, 2]^2)
  }
  s
}

test_that("dependence_dcc: Likelihood-Quotient gegen konstante Korrelation von Hand", {
  # Konstante Korrelation (a = b = 0, R_t = Qbar mit rho = cor(z)): loglik_const = -1/2 sum(log(1 - rho^2) +
  # (z1^2 - 2 rho z1 z2 + z2^2) / (1 - rho^2) - z1^2 - z2^2); LR = 2 (loglik - loglik_const); p = P(chi^2_2 > LR) =
  # exp(-LR / 2). Dazu die Schaetzung nicht schlechter als jeder Punkt des Startrasters (Likelihood von Hand).
  set.seed(1); n <- 600
  e <- matrix(rnorm(2 * n), n); rho_t <- 0.5 + 0.3 * sin(seq_len(n) / 40)
  R <- cbind(a = 0.01 * e[, 1], b = 0.01 * (rho_t * e[, 1] + sqrt(1 - rho_t^2) * e[, 2]))
  fit <- suppressMessages(dependence_dcc(R))
  z <- fit$z; rho <- stats::cor(z[, 1], z[, 2])
  l0 <- -0.5 * sum(log(1 - rho^2) + (z[, 1]^2 - 2 * rho * z[, 1] * z[, 2] + z[, 2]^2) / (1 - rho^2) - z[, 1]^2 - z[, 2]^2)
  expect_equal(fit$loglik_const, l0, tolerance = 1e-10)
  expect_equal(fit$lr_stat, 2 * (fit$loglik - l0), tolerance = 1e-9)
  expect_equal(fit$p_value, stats::pchisq(fit$lr_stat, 2, lower.tail = FALSE), tolerance = 1e-10)
  expect_equal(fit$loglik, dcc_ll(z, rho, fit$a, fit$b), tolerance = 1e-10)
  raster <- expand.grid(a = c(0.01, 0.03, 0.05, 0.1, 0.2, 0.3), b = c(0.5, 0.7, 0.8, 0.9, 0.95, 0.97))
  raster <- raster[raster$a + raster$b < 0.999, ]
  best <- max(mapply(function(a, b) dcc_ll(z, rho, a, b), raster$a, raster$b))
  expect_gte(fit$loglik, best - 1e-9 * abs(best))
  # konstante wahre Korrelation: Test ohne Ablehnung bei schwacher Dynamik nicht erzwungen, aber p in (0, 1]
  set.seed(2)
  R2 <- matrix(rnorm(2 * n, 0, 0.01), n) %*% chol(matrix(c(1, 0.4, 0.4, 1), 2))
  f2 <- suppressMessages(dependence_dcc(R2))
  expect_true(f2$lr_stat >= 0 && f2$p_value > 0 && f2$p_value <= 1)
  expect_equal(f2$p_value, exp(-f2$lr_stat / 2), tolerance = 1e-12)
})

test_that("copula_fit: Randhinweis fuer den zweiten Parameter (t: nu an 2, Tawn: psi an 0,05)", {
  # Bivariate t mit nu = 1 (Cauchy-Raender): das Maximum liegt unter der Suchgrenze nu = 2 -> Hinweis. Tawn-Daten mit
  # psi = 0,03 (unter der Grenze 0,05) aus der Umkehrung der h-Funktion -> psi = 0,05 mit Hinweis.
  set.seed(3); n <- 1000
  z <- matrix(rnorm(2 * n), n) %*% chol(matrix(c(1, 0.5, 0.5, 1), 2)); w <- sqrt(stats::rchisq(n, 1))
  r <- meldungen(copula_fit(z[, 1] / w, z[, 2] / w, c("t", "gaussian")))
  expect_equal(r$r$par2[r$r$family == "t"], 2, tolerance = 1e-12)
  expect_true(any(grepl("zweite Parameter der Familie 't' liegt am Rand des Suchbereichs (2, Grenze 2)", r$m, fixed = TRUE)))
  set.seed(1); u <- stats::runif(800); v <- SimLev:::.cop_eval("tawn1", c(4, 0.03), u, stats::runif(800), 4L)
  r <- meldungen(copula_fit(u, v, "tawn1"))
  expect_identical(r$r$par2, 0.05)
  expect_true(any(grepl("zweite Parameter der Familie 'tawn1' liegt am Rand des Suchbereichs (0.05, Grenze 0.05)", r$m,
                        fixed = TRUE)))
  # ohne Randlage kein Hinweis fuer den zweiten Parameter
  set.seed(4); a <- rnorm(500); b <- 0.5 * a + rnorm(500)
  r <- meldungen(copula_fit(a, b, c("t", "tawn1")))
  expect_false(any(grepl("zweite Parameter", r$m)))
})

test_that("copula_vine_fit: t-Kante mit nu > 500 an (rho, 500) bewertet", {
  # Gauss-Daten, nur t als Familie: das Maximum liegt bei nu = Inf, gezeigt wird 500. Log-Likelihood der Kante von Hand
  # aus der Dichte der bivariaten t-Verteilung geteilt durch die Randdichten (x = qt(u, nu), y = qt(v, nu)):
  # log c = lgamma((nu + 2) / 2) + lgamma(nu / 2) - 2 lgamma((nu + 1) / 2) - log(1 - rho^2) / 2
  #         - (nu + 2) / 2 log(1 + (x^2 - 2 rho x y + y^2) / (nu (1 - rho^2))) + (nu + 1) / 2 (log(1 + x^2 / nu) + log(1 + y^2 / nu)).
  # AIC = 2 * 2 - 2 loglik. Bis 1.6.6 galt loglik fuer nu = Inf (Gauss-Copula).
  set.seed(1); n <- 400
  X <- matrix(rnorm(2 * n), n) %*% chol(matrix(c(1, 0.6, 0.6, 1), 2)); colnames(X) <- c("A", "B")
  fit <- suppressMessages(copula_vine_fit(as.data.frame(X), families = "t"))
  p <- fit$pairs
  expect_identical(p$par2, 500)
  u <- rank(X[, 1]) / (n + 1); v <- rank(X[, 2]) / (n + 1); nu <- 500; rho <- p$par1
  x <- stats::qt(u, nu); y <- stats::qt(v, nu)
  lc <- lgamma((nu + 2) / 2) + lgamma(nu / 2) - 2 * lgamma((nu + 1) / 2) - log(1 - rho^2) / 2 -
    (nu + 2) / 2 * log1p((x^2 - 2 * rho * x * y + y^2) / (nu * (1 - rho^2))) + (nu + 1) / 2 * (log1p(x^2 / nu) + log1p(y^2 / nu))
  expect_equal(p$loglik, sum(lc), tolerance = 1e-9)
  expect_equal(p$aic, 4 - 2 * sum(lc), tolerance = 1e-9)
  expect_equal(fit$loglik, sum(lc), tolerance = 1e-9)
  expect_identical(p$loglik, suppressMessages(copula_fit(X[, 1], X[, 2], "t"))$loglik)   # wie copula_fit
})

covar_daten <- function(n, seed) {
  set.seed(seed)
  d <- data.frame(date = seq.Date(as.Date("2015-01-01"), by = "day", length.out = n))
  e <- rnorm(n)
  d$aktien <- 100 * cumprod(1 + 0.01 * e)
  d$anleihen <- 100 * cumprod(1 + 0.004 * (0.3 * e + rnorm(n)))
  d$portfolio <- 0.6 * d$aktien + 0.4 * d$anleihen
  d
}

test_that("tail_covar: Bootstrap-Intervalle nur auf Wunsch, Punktschaetzung unveraendert", {
  # B = 0 (Standard): dieselbe Tabelle wie ohne Argument, keine neuen Spalten. B > 0: Punktschaetzung gleich, Intervall
  # aus dem 5- und 95-%-Quantil der Wiederholungen (lower <= upper), Standardfehler >= 0, keine Ausfaelle; gleicher seed
  # gleiches Ergebnis.
  d <- covar_daten(3 * 365, 1)
  a0 <- tail_covar(d, "portfolio", c("aktien", "anleihen"), q = 0.05)
  a1 <- tail_covar(d, "portfolio", c("aktien", "anleihen"), q = 0.05, B = 0)
  expect_identical(a0, a1)
  expect_null(a0$summary$beta_se)
  b <- tail_covar(d, "portfolio", c("aktien", "anleihen"), q = 0.05, B = 49, seed = 1)
  expect_identical(b$summary[, names(a0$summary)], a0$summary)
  s <- b$summary
  expect_true(all(s$beta_lower <= s$beta_upper & s$delta_covar_lower <= s$delta_covar_upper))
  expect_true(all(s$beta_se >= 0 & s$delta_covar_se >= 0))
  expect_identical(s$B_failed, c(0L, 0L))
  expect_identical(b$B, 49L)
  expect_identical(tail_covar(d, "portfolio", c("aktien", "anleihen"), q = 0.05, B = 49, seed = 1)$summary, s)
  expect_true(any(grepl("90%-KI", utils::capture.output(print(b)), fixed = TRUE)))
})

test_that("scenario_copula: unerfuellbare Stress-Baender brechen nach dem ersten aussichtslosen Block ab", {
  # Drei stark positiv korrelierte Anlagen, Baender A unten, B oben, C unten (je 0,1 %): kein Treffer im ersten Block
  # von 1e5 Ziehungen. Mit der optimistischen Trefferzahl 0 + 5 sqrt(0) + 7 = 7 waeren fuer 10 000 Szenarien weitere
  # 1e4 * 1e5 / 7 = 1,4e8 Ziehungen noetig, mehr als die Grenze 5e7 -> Abbruch nach 1e5 Ziehungen (bis 1.6.6 erst nach
  # 5e7). Vine (Bloecke zu 4096 Zeilen): Abbruch nach 9 Bloecken = 36 864 Ziehungen, denn 4096 k (1 + 1e4 / 7) > 5e7
  # erst ab k = 9.
  set.seed(1); n <- 500
  z <- matrix(rnorm(3 * n), n) %*% chol(matrix(c(1, 0.9, 0.9, 0.9, 1, 0.9, 0.9, 0.9, 1), 3))
  d <- data.frame(date = seq.Date(as.Date("2010-01-01"), by = "week", length.out = n),
                  A = 100 * exp(cumsum(0.02 * z[, 1])), B = 100 * exp(cumsum(0.02 * z[, 2])), C = 100 * exp(cumsum(0.02 * z[, 3])))
  st <- list(A = c(0, 0.001), B = c(0.999, 1), C = c(0, 0.001))
  e <- tryCatch(suppressMessages(scenario_copula(d, c("A", "B", "C"), family = "gaussian", stress = st, seed = 1)),
                error = conditionMessage)
  expect_match(e, "bei 1e+05 Ziehungen", fixed = TRUE)
  e <- tryCatch(suppressMessages(scenario_copula(d, c("A", "B", "C"), families = "gaussian", stress = st, seed = 1)),
                error = conditionMessage)
  expect_match(e, "bei 4e+04 Ziehungen", fixed = TRUE)
})

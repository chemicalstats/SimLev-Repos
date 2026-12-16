# test-abhaengigkeit.R
# Abhaengigkeit (seit 1.7.0): Teiler der Randabhaengigkeit, p-Wert und gueltige Wiederholungen des Regimevergleichs,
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
  raster <- expand.grid(a = c(0.003, 0.006, 0.01, 0.03, 0.05, 0.1, 0.2, 0.3),
                        b = c(1e-6, 0.1, 0.2, 0.3, 0.4, 0.5, 0.7, 0.8, 0.9, 0.95, 0.97))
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

test_that("Frank: Umkehrung der h-Funktion ohne Ausloeschung bei grossem theta (seit 1.7.1)", {
  # Sollwerte: u = -log1p(p expm1(-th) / (e^(-th v) (1 - p) + p)) / th mit Rmpfr auf 500 Bit (Gegenprobe der Codepruefung);
  # bis 1.7.0 z. B. 0,9999999999 statt 0,98902 bei (0,99 | 0,9; 40). Rundlauf h1(h1^-1(p | v) | v) = p bis theta +-60.
  soll <- data.frame(th = c(30, 34, 40, 40, 60, 60, 60), p = c(0.3, 0.9, 0.3, 0.99, 0.5, 0.01, 0.9),
                     v = c(0.6, 0.2, 0.6, 0.9, 0.5, 0.95, 0.3),
                     u = c(0.5717566513973005, 0.2646278918370538, 0.5788175522867881, 0.9890195018387150, 0.5,
                           0.8734062896099432, 0.3366204096504740))
  ist <- mapply(function(t, p, v) SimLev:::.cop_eval("frank", t, p, v, 3L), soll$th, soll$p, soll$v)
  set.seed(3); p <- stats::runif(300); v <- stats::runif(300)
  rl <- vapply(c(-60, -30, -1, 1, 10, 30, 45, 60), function(th) {
    u <- SimLev:::.cop_eval("frank", th, p, v, 3L)
    max(abs(SimLev:::.cop_eval("frank", th, u, v, 1L) - p))
  }, 0)
  tabelle("Frank h1^-1",
    wert(ist, soll$u, tol = 1e-12, quelle = "Rmpfr 500 Bit"),
    bed(all(rl < 1e-12), quelle = "Rundlauf h1(h1^-1(p | v) | v) = p"))
})

test_that("Tawn: Typ und Drehung wie VineCopula 104/114/124/134 und 204/214/224/234 (seit 1.7.1)", {
  # Referenz: VineCopula 2.6.1, BiCopPDF, BiCopHfunc2 (= h1(u | v) = dC/dv) und BiCopHfunc1 (= h2(v | u) = dC/du) mit
  # par = -theta bei 90/270 Grad; theta = 2,5, psi = 0,35. Bis 1.7.0 rechnete tawn1_90 wie 224, tawn2_90 wie 124 (270 ebenso).
  u <- c(0.05, 0.3, 0.6, 0.9, 0.2); v <- c(0.7, 0.1, 0.55, 0.85, 0.95)
  ref <- list(
    tawn1 = list(logc = c(-0.952289702350831, 0.0355358269473616, -0.0327167598547461, 0.0484497577637013, -2.88807609274285),
      h1 = c(0.0132541679551743, 0.447419899216138, 0.689205274439929, 0.918875745653099, 0.00577282051033336),
      h2 = c(0.959546383735961, 0.101858596238469, 0.458750151366421, 0.605177323854478, 0.998912730798738)),
    tawn1_90 = list(logc = c(0.213405693732352, -0.540752475480865, -0.104090694926095, -0.370600724855616, -0.32359374505854),
      h1 = c(0.0260413315491244, 0.0634784886966276, 0.663989356895527, 0.931057767689298, 0.464169883169859),
      h2 = c(0.181511626304252, 0.0375311081432112, 0.662040361390508, 0.899619673226501, 0.965986922106089)),
    tawn1_180 = list(logc = c(-0.410660144185366, 0.759623198714744, 0.109401816152016, 0.441199071689273, -0.349484513813093),
      h1 = c(0.0328193700829967, 0.566406774222411, 0.49625649336504, 0.807890170590316, 0.135185848544793),
      h2 = c(0.801275571502407, 0.11620658579484, 0.559000162005443, 0.771844598339002, 0.964784978460746)),
    tawn1_270 = list(logc = c(0.0188249803408344, -0.387623713404294, 0.226806480433569, -2.08758232035075, 0.600048604997495),
      h1 = c(0.0504835114398157, 0.202892966490396, 0.589792801251191, 0.995263703256411, 0.375281690982463),
      h2 = c(0.548820965817742, 0.066357708521107, 0.49418093658419, 0.989555987176487, 0.902240435137995)),
    tawn2 = list(logc = c(-0.299735372473063, 0.441849744512633, 0.106174431387544, 0.808062106188051, -0.411621784391587),
      h1 = c(0.0369742101067175, 0.462863606806961, 0.533145353503019, 0.73073052143288, 0.132437759859372),
      h2 = c(0.792568697000122, 0.158140658035038, 0.624335001647038, 0.794079302968613, 0.96719322351004)),
    tawn2_90 = list(logc = c(-0.382106900479156, -0.295830217510061, 0.214397500773422, -1.76371010723941, 1.00973205071853),
      h1 = c(0.0331990530409784, 0.207750922765797, 0.531336217036433, 0.989522616570387, 0.629283037081923),
      h2 = c(0.466020216080682, 0.0740962475336672, 0.558415693929596, 0.990404229973235, 0.933053583164171)),
    tawn2_180 = list(logc = c(-2.30591468486756, -0.307632951583721, 0.00648623543423151, 0.291472081029715, -1.72274491430725),
      h1 = c(0.00194977089915715, 0.519710172171379, 0.632777442695586, 0.868910023691807, 0.012949484233253),
      h2 = c(0.986642042020367, 0.0685687279138595, 0.43313843186148, 0.727449187700513, 0.993992009995991)),
    tawn2_270 = list(logc = c(0.501873102927817, -1.20835402204031, -0.124358806717586, -0.391368781476992, 0.168225504861585),
      h1 = c(0.0776347998683168, 0.0406986979119039, 0.702136518527066, 0.933741248623578, 0.34179217519329),
      h2 = c(0.450078905007528, 0.0115781095627752, 0.633332025773669, 0.898693889467688, 0.941510857533715)))
  for (nm in names(ref)) for (w in 0:2) {
    r <- ref[[nm]][[w + 1L]]
    expect_equal(SimLev:::.cop_eval(nm, c(2.5, 0.35), u, v, w), r, tolerance = 1e-9, label = paste(nm, "Auswertung", w))
  }
  # Umkehrungen passen zu den h-Funktionen derselben Familie
  for (nm in names(ref)) {
    x <- SimLev:::.cop_eval(nm, c(2.5, 0.35), ref[[nm]]$h1, v, 3L)
    expect_equal(x, u, tolerance = 1e-10, label = paste(nm, "h1^-1"))
  }
})

# Copula-Standard seit 1.7.1: sechs Familien, Unabhaengigkeit nach dem BIC (keine Familie mit BIC unter 0), sonst die
# Familie nach dem AIC; eigene Familienlisten wie bis 1.7.0; Galambos/Tawn nur mit Namen und Hinweis "experimentell".
# Sollwerte aus der Definition: die Familienzeilen sind die von criterion = "aic", die Unabhaengigkeit folgt aus dem
# kleinsten BIC der Tabelle mit criterion = "bic". Daten ohne Zufall (Weyl-Folgen), in R, Python und Julia gleich.
cop_daten <- function() {
  i <- 1:300
  list(a = (i * 0.6180339887498949) %% 1, b = (i * i * 0.7548776662466927 + 0.3) %% 1,
       w = (i * 0.41421356237 + 0.1) %% 1)
}

test_that("copula_fit: Standard bic_aic (Unabhaengigkeit nach BIC, sonst Familie nach AIC)", {
  d <- cop_daten(); a <- d$a; b <- d$b; y <- 0.15 * a + d$w
  F6 <- c("gaussian", "t", "clayton", "clayton_180", "gumbel", "gumbel_180", "frank", "joe", "joe_180")
  F6n <- c("gaussian", "t", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "frank", "joe_90", "joe_270")
  # (a, b): Tau < 0, keine Familie mit BIC unter 0 -> Unabhaengigkeit; das AIC allein waehlte clayton_270 (AIC < 0)
  plain <- function(x) { attr(x, "tau") <- NULL; attr(x, "n") <- NULL; rownames(x) <- NULL; x }
  f <- suppressMessages(copula_fit(a, b)); fa <- suppressMessages(copula_fit(a, b, criterion = "aic"))
  fb <- suppressMessages(copula_fit(a, b, criterion = "bic"))
  expect_true(attr(f, "tau") < 0)
  expect_identical(sort(fa$family), sort(F6n))
  expect_true(min(fb$bic) >= 0)
  expect_identical(fa$family[1], "clayton_270"); expect_true(fa$aic[1] < 0)
  expect_identical(plain(f[1, ]), data.frame(family = "independence", par1 = NA_real_, par2 = NA_real_, loglik = 0, aic = 0, bic = 0,
                                      lambda_lower = 0, lambda_upper = 0, stringsAsFactors = FALSE))
  expect_identical(plain(f[-1, ]), plain(fa))
  expect_identical(attributes(f)[c("tau", "n")], attributes(fa)[c("tau", "n")])
  # (a, 0,15 a + w): kleinstes BIC unter 0 -> Familie nach AIC, keine Unabhaengigkeits-Zeile
  g <- suppressMessages(copula_fit(a, y)); ga <- suppressMessages(copula_fit(a, y, criterion = "aic"))
  expect_true(min(suppressMessages(copula_fit(a, y, criterion = "bic"))$bic) < 0)
  expect_identical(g, ga); expect_identical(g$family[1], "gaussian")
  expect_identical(sort(g$family), sort(F6))
  # "all" = Standardliste; eigene Liste wie bis 1.7.0 (Standard dann "aic", keine Unabhaengigkeits-Zeile)
  expect_identical(suppressMessages(copula_fit(a, b, families = "all")), f)
  e <- copula_fit(a, b, families = F6n)
  expect_identical(e, fa)
  expect_identical(copula_fit(a, b, families = F6n, criterion = "bic_aic"), f)
  expect_error(copula_fit(a, b, criterion = "aicc"), "criterion")
})

test_that("copula_vine_fit und scenario_copula: Standard bic_aic je Paar", {
  d <- cop_daten(); X <- data.frame(a = d$a, b = d$b); Y <- data.frame(a = d$a, y = 0.15 * d$a + d$w)
  v <- suppressMessages(copula_vine_fit(X)); va <- suppressMessages(copula_vine_fit(X, criterion = "aic"))
  expect_identical(v$criterion, "bic_aic"); expect_identical(va$criterion, "aic")
  expect_identical(v$pairs$family, "independence")          # wie copula_fit
  expect_identical(va$pairs$family, "clayton_270")          # AIC mit der Unabhaengigkeit als Kandidat (AIC 0)
  w <- suppressMessages(copula_vine_fit(Y))
  expect_identical(w$pairs$family, "gaussian")
  expect_identical(w$pairs$aic, suppressMessages(copula_fit(Y$a, Y$y))$aic[1])
  expect_identical(suppressMessages(copula_vine_fit(X, families = c("gaussian", "t"))$criterion), "aic")   # eigene Liste
  expect_true(any(grepl("Kriterium AIC, Unabhängigkeit nach BIC", capture.output(print(v)), fixed = TRUE)))
  s <- suppressMessages(scenario_copula(X, c("a", "b"), n = 200, families = "all", seed = 1))
  expect_identical(s$copula$family, "independence")
})

test_that("Galambos und Tawn experimentell: nur mit Namen, Hinweis einmal je Sitzung und Funktion", {
  d <- cop_daten(); a <- d$a; b <- d$b; X <- data.frame(a = a, b = b)
  SimLev:::.sl_experimentell_neu()
  alt <- Sys.getenv("SIMLEV_EXPERIMENTAL", unset = NA)
  on.exit(if (is.na(alt)) Sys.unsetenv("SIMLEV_EXPERIMENTAL") else Sys.setenv(SIMLEV_EXPERIMENTAL = alt), add = TRUE)
  on.exit(SimLev:::.sl_experimentell_neu(), add = TRUE)
  Sys.unsetenv("SIMLEV_EXPERIMENTAL")
  expect_no_message(copula_fit(a, b, families = "all"))
  expect_false(any(grepl("galambos|tawn", copula_fit(a, b)$family)))
  expect_message(copula_fit(a, b, families = c("gaussian", "galambos_90")),
                 "copula_fit(families: galambos, tawn1, tawn2) ist experimentell", fixed = TRUE)
  expect_no_message(copula_fit(a, b, families = c("tawn2_270")))
  expect_message(copula_vine_fit(X, families = c("gumbel", "tawn1")),
                 "copula_vine_fit(families: galambos, tawn1, tawn2) ist experimentell", fixed = TRUE)
  expect_message(scenario_copula(X, c("a", "b"), n = 50, families = "galambos", seed = 1),
                 "scenario_copula(families: galambos, tawn1, tawn2) ist experimentell", fixed = TRUE)
  SimLev:::.sl_experimentell_neu()
  Sys.setenv(SIMLEV_EXPERIMENTAL = "0")
  expect_no_message(copula_fit(a, b, families = "galambos"))
})

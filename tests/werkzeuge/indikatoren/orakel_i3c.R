# tests/werkzeuge/indikatoren/orakel_i3c.R – zweite Rechnungen für den Orakelvergleich (seit 1.6.6;
# eingebunden von orakel.R): Persistenz, Varianzquotient, Turbulenz unabhängig vom Kern von SimLev. Nur Entwicklung.
#   ref_hurst  R pracma::hurstexp(w, d)$Hal je Fenster der letzten n Log-Renditen (pracma 2.4.4, Werons Form; nur
#              Fenster mit L* = n und d <= 340, dort rechnet pracma wie SimLev), jede k-te Zeile, sonst NA
#   ref_dfa    DFA in Basis-R nach dfa.c: Profil cumsum(w - mean(w)), Boxen ab Fensteranfang, Trend über lm.fit mit
#              poly() (orthogonale Polynome von R), F(s), Steigung über lm(); jede k-te Zeile
#   ref_vr     Varianzquotient nach Lo & MacKinlay (CLM 1997, Gl. 2.4.39/2.4.43; Gewichte (2 (q - j) / q)^2) je Fenster
#   ref_turb   Turbulenz über stats::mahalanobis(r_t, colMeans(E), cov(E)) mit E = n Renditen vor t (solve über LAPACK)
# Log-Renditen wie im Kern über log1p (die Rechnung danach ist unabhängig).
lrend <- function(x) log1p(diff(x) / x[-length(x)])
ref_hurst <- function(x, n, d, jede = 20) {
  r <- lrend(x); out <- rep(NA_real_, length(x))
  for (i in seq(n, length(r), by = jede)) {
    w <- r[(i - n + 1):i]
    if (anyNA(w)) next
    out[i + 1] <- pracma::hurstexp(w, d = d, display = FALSE)$Hal
  }
  out
}
ref_dfa <- function(x, n, smin = NULL, K = 1, jede = 20) {
  r <- lrend(x); out <- rep(NA_real_, length(x))
  if (is.null(smin)) smin <- 2 * K + 2
  s <- smin; j <- 1
  repeat { v <- floor(smin * 2^(j / 8) + 0.5); if (v > n %/% 4) break; if (v > s[length(s)]) s <- c(s, v); j <- j + 1 }
  for (i in seq(n, length(r), by = jede)) {
    w <- r[(i - n + 1):i]
    if (anyNA(w)) next
    y <- cumsum(w - mean(w))
    F <- vapply(s, function(ss) {
      nb <- n %/% ss; X <- cbind(1, stats::poly(seq_len(ss), K))
      rss <- sum(vapply(seq_len(nb), function(b) sum(stats::lm.fit(X, y[(b - 1) * ss + seq_len(ss)])$residuals^2), 0))
      sqrt(rss / (nb * ss))
    }, 0)
    out[i + 1] <- unname(stats::coef(stats::lm(log10(F) ~ log10(s)))[2])
  }
  out
}
ref_vr <- function(x, n, q = 2, out = "ratio") {
  e <- lrend(x); res <- rep(NA_real_, length(x))
  for (i in n:length(e)) {
    w <- e[(i - n + 1):i]
    if (anyNA(w)) next
    N <- n; mu <- mean(w); sa <- sum((w - mu)^2) / (N - 1)
    Q <- vapply(q:N, function(k) sum(w[(k - q + 1):k]), 0)
    m <- q * (N - q + 1) * (1 - q / N); vr <- (sum((Q - q * mu)^2) / m) / sa
    res[i + 1] <- switch(out, ratio = vr,
      z_homo = sqrt(N) * (vr - 1) / sqrt(2 * (2 * q - 1) * (q - 1) / (3 * q)),
      z = { d <- (w - mu)^2
            th <- sum(vapply(1:(q - 1), function(j) (2 * (q - j) / q)^2 * N * sum(d[(j + 1):N] * d[1:(N - j)]) / sum(d)^2, 0))
            sqrt(N) * (vr - 1) / sqrt(th) })
  }
  res
}
ref_turb <- function(X, n, je = FALSE) {
  X <- as.matrix(X); R <- apply(X, 2, lrend); res <- rep(NA_real_, nrow(X))
  for (t in (n + 1):nrow(R)) {
    E <- R[(t - n):(t - 1), , drop = FALSE]
    if (anyNA(E) || anyNA(R[t, ])) next
    d <- stats::mahalanobis(R[t, ], colMeans(E), stats::cov(E))
    res[t + 1] <- if (je) d / ncol(X) else d
  }
  res
}
# SimLev mit mehreren Spalten (Tabelle mit Kalenderdaten, alle Zeilen Handelstage)
sl_turb <- function(X, ...) {
  X <- as.data.frame(X); nm <- paste0("s", seq_len(ncol(X))); names(X) <- nm
  indicator_turbulence(data.frame(date = as.Date("2000-01-03") + seq_len(nrow(X)) - 1, X), columns = nm,
                       trading_days = "all", ...)$turbulence
}

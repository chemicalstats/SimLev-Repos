# Rückrechnung (KON): Rückrechnung bei zeitversetzter Bewertung (Vor-/Nachlauf). Fälle und Erzeugung wie
# quellen/rueckrechnung/q02_async.R (6 Fälle, je 200 Läufe, Fit über 1 300 Tage); geprüft wird der Schätzer von
# backcast_fit(fit = c("drag", "beta")) gegen die wahre Summe der Gewichte (1) und gegen den besten bekannten Schätzer je
# Fall (soll/rueckrechnung_bester.tsv, aus q02_async.R: kleinste Streuung unter den unverzerrten Schätzern).
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
n <- 2100; n0 <- 800; f <- (n0 + 1):(n - 1); B <- 200
faelle <- list(nachlauf_60_40 = list(w = c(0, .6, .4), phi = 0, s = 0, zuf = 0), nachlauf_rausch = list(w = c(0, .6, .4), phi = 0, s = .003, zuf = 0),
  vorlauf_30_70 = list(w = c(.3, .7, 0), phi = 0, s = 0, zuf = 0), nachlauf_idxAR = list(w = c(0, .6, .4), phi = 0.15, s = 0, zuf = 0),
  nachlauf_zuf = list(w = c(0, .6, .4), phi = 0, s = 0, zuf = 0.2), synchron_rausch = list(w = c(0, 1, 0), phi = 0, s = .003, zuf = 0))
tage <- { k <- seq(as.Date("2000-01-03"), by = "day", length.out = 3200); k[!(as.POSIXlt(k)$wday %in% c(0, 6))][1:n] }
best <- lies_soll("rueckrechnung_bester.tsv")
for (fn in names(faelle)) { F <- faelle[[fn]]; set.seed(9200 + match(fn, names(faelle))); est <- rep(NA_real_, B); se_da <- FALSE
  for (b in 1:B) { x <- as.numeric(arima.sim(list(ar = F$phi), n, sd = 0.01 * sqrt(1 - F$phi^2))); if (F$phi == 0) x <- rnorm(n, 0, 0.01)
    a <- if (F$zuf > 0) pmin(1, pmax(0, F$w[2] + runif(n, -F$zuf, F$zuf))) else rep(F$w[2], n)
    xv <- c(x[-1], 0); xn <- c(0, head(x, -1)); an <- c(a[1], head(a, -1))
    y <- if (F$w[1] > 0) F$w[1] * xv + F$w[2] * x else a * x + (1 - an) * xn
    y <- y + rnorm(n, 0, F$s)
    p <- rep(NA_real_, n); p[f] <- 100 * cumprod(1 + y[f])
    D <- data.frame(date = tage, p = p, i = 100 * cumprod(1 + x))
    r <- tryCatch(q(backcast_fit(D, "p", "i", fit = c("drag", "beta"), validate = FALSE)), error = function(e) NULL)
    if (!is.null(r)) { est[b] <- r$params$beta; se_da <- se_da || !is.null(r$params$beta_se) || !is.null(r$regression) } }
  soll <- sum(F$w); m <- mean(est, na.rm = TRUE); s <- sd(est, na.rm = TRUE); bz <- best[best$fall == fn, ]; bsd <- as.numeric(bz$sd)
  melde("KON-RUECKRECHNUNG-1", paste(fn, "Mittel beta (wahr", soll, ")"), zahl(m), sprintf("%g ± 2 SE (%.3g)", soll, 2 * s / sqrt(B)), isTRUE(abs(m - soll) <= 2 * s / sqrt(B)))
  melde("KON-RUECKRECHNUNG-2", paste(fn, "Streuung beta"), zahl(s), sprintf("≤ 1,05 × %s (%s)", bz$sd, bz$schaetzer), isTRUE(s <= 1.05 * bsd))
  melde("KON-RUECKRECHNUNG-3", paste(fn, "Deckung des 95-%-Intervalls"), if (se_da) "Standardfehler vorhanden" else "kein Standardfehler", "92–98 %", FALSE)
  melde("KON-RUECKRECHNUNG-1", paste(fn, "Läufe ohne Ergebnis"), sum(is.na(est)), 0, !anyNA(est))
}

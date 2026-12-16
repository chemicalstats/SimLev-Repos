# Pruefung des verteilten Nachlaufs und von beta im Zustandsraum-Schaetzer. 5 Jahre Fit, 200 Laeufe je Fall.
.arg <- commandArgs(TRUE); suppressMessages(library(stats)); dyn.load(file.path(.arg[2], "llgls.so"))
llgls <- function(e, Z, d = rep(1, length(e)), lam = -1) { Z <- as.matrix(Z); k <- ncol(Z)
  o <- .C("llgls", as.double(e), as.double(Z), as.double(d), as.integer(length(e)), as.integer(k), as.double(lam),
          b = double(k), V = double(k * k), lam = double(1), s2 = double(1), ll = double(1), neff = integer(1), NAOK = TRUE)
  list(b = o$b, se = sqrt(diag(matrix(o$V, k))), V = matrix(o$V, k), lam = o$lam) }
n <- 2100; n0 <- 800; f <- (n0 + 1):(n - 1); B <- 200
v <- function(z, h) sd(diff(z[seq(1, length(z), h)])) * sqrt(252 / h) * 100
# Faelle: Gewichte auf x_{t+1}, x_t, x_{t-1}; phi = Autokorrelation des Index; s = eigenes Renditerauschen; zuf = Tagesanteil schwankt
faelle <- list(nachlauf_60_40 = list(w = c(0, .6, .4), phi = 0, s = 0, zuf = 0), nachlauf_rausch = list(w = c(0, .6, .4), phi = 0, s = .003, zuf = 0),
  vorlauf_30_70 = list(w = c(.3, .7, 0), phi = 0, s = 0, zuf = 0), nachlauf_idxAR = list(w = c(0, .6, .4), phi = 0.15, s = 0, zuf = 0),
  nachlauf_zuf = list(w = c(0, .6, .4), phi = 0, s = 0, zuf = 0.2), synchron_rausch = list(w = c(0, 1, 0), phi = 0, s = .003, zuf = 0))
out <- NULL; vt <- NULL
for (fn in names(faelle)) { F <- faelle[[fn]]; set.seed(9200 + match(fn, names(faelle))); est <- matrix(NA, B, 7); se <- matrix(NA, B, 7); tl <- numeric(B); vol <- matrix(NA, B, 8); lam <- matrix(NA, B, 2)
  for (b in 1:B) { x <- as.numeric(arima.sim(list(ar = F$phi), n, sd = 0.01 * sqrt(1 - F$phi^2))); if (F$phi == 0) x <- rnorm(n, 0, 0.01)
    a <- if (F$zuf > 0) pmin(1, pmax(0, F$w[2] + runif(n, -F$zuf, F$zuf))) else rep(F$w[2], n)
    xv <- c(x[-1], 0); xn <- c(0, head(x, -1)); an <- c(a[1], head(a, -1))
    y <- if (F$w[1] > 0) F$w[1] * xv + F$w[2] * x else a * x + (1 - an) * xn       # Rest des Vortags kommt heute an (Summe bleibt 1)
    y <- y + rnorm(n, 0, F$s); ly <- y[f]; lx <- x[f]; lx1 <- x[f - 1]; lxv <- x[f + 1]
    m0 <- summary(lm(ly ~ lx))$coefficients; est[b, 1] <- m0[2, 1]; se[b, 1] <- m0[2, 2]
    m1 <- lm(ly ~ lx + lx1); c1 <- coef(m1); est[b, 2] <- sum(c1[2:3]); se[b, 2] <- sqrt(sum(vcov(m1)[2:3, 2:3])); tl[b] <- summary(m1)$coefficients[3, 3]
    m2 <- lm(ly ~ lxv + lx + lx1); c2 <- coef(m2); est[b, 3] <- sum(c2[2:4]); se[b, 3] <- sqrt(sum(vcov(m2)[2:4, 2:4]))
    e <- cumsum(ly); tr <- seq_along(e); Zx <- cumsum(lx); Z1 <- cumsum(lx1); Zv <- cumsum(lxv)
    g <- llgls(e, cbind(tr, Zx), lam = 0); est[b, 4] <- g$b[2]; se[b, 4] <- g$se[2]                    # Niveau-KQ, freier Achsenabschnitt
    g <- llgls(e, cbind(tr, Zx)); est[b, 5] <- g$b[2]; se[b, 5] <- g$se[2]; lam[b, 1] <- g$lam          # Zustandsraum (Standard)
    g <- llgls(e, cbind(tr, Zx, Z1)); est[b, 6] <- sum(g$b[2:3]); se[b, 6] <- sqrt(sum(g$V[2:3, 2:3])); lam[b, 2] <- g$lam   # Zustandsraum + Nachlauf
    g <- llgls(e, cbind(tr, Zv, Zx, Z1)); est[b, 7] <- sum(g$b[2:4]); se[b, 7] <- sqrt(sum(g$V[2:4, 2:4]))                    # Zustandsraum + Vor-/Nachlauf
    xb <- x[2:n0]; xb1 <- x[1:(n0 - 1)]; xbv <- x[3:(n0 + 1)]; w <- cumsum(y[2:n0])
    vol[b, ] <- c(v(w, 1), v(w, 5), v(cumsum(c1[2] * xb + c1[3] * xb1), 1), v(cumsum(c1[2] * xb + c1[3] * xb1), 5),
                  v(cumsum(c2[2] * xbv + c2[3] * xb + c2[4] * xb1), 1), v(cumsum(c2[2] * xbv + c2[3] * xb + c2[4] * xb1), 5), v(cumsum(est[b, 1] * xb), 1), v(cumsum(est[b, 1] * xb), 5)) }
  nm <- c("kq_rendite_0", "kq_rendite_0..1", "kq_rendite_-1..1", "niveau_kq_lam0", "zustandsraum", "zustandsraum_0..1", "zustandsraum_-1..1"); soll <- sum(F$w)
  for (k in 1:7) out <- rbind(out, data.frame(fall = fn, schaetzer = nm[k], mittel = mean(est[, k]), sd = sd(est[, k]), se_mittel = mean(se[, k]),
    deckung95 = mean(abs(est[, k] - soll) < 1.96 * se[, k]), lam_med = c(NA, NA, NA, 0, median(lam[, 1]), median(lam[, 2]), NA)[k]))
  vt <- rbind(vt, data.frame(fall = fn, t(round(colMeans(vol), 2)), anteil_t_nachlauf_gt2 = mean(abs(tl) > 2))) }
names(vt)[2:9] <- c("wahr_1", "wahr_5", "lag01_1", "lag01_5", "lag-11_1", "lag-11_5", "lag0_1", "lag0_5")
out[, 3:7] <- signif(out[, 3:7], 4); print(out, row.names = FALSE); print(vt, row.names = FALSE)
write.table(out, file.path(.arg[1], "q02_ergebnis.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
write.table(vt, file.path(.arg[1], "q02_vola.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)

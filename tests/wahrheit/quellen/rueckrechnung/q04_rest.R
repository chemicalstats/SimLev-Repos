.arg <- commandArgs(TRUE)
# (a) Blockziehen der Reststreuung: Wirkung auf Kennzahlen des PRODUKTS, auch wenn Rest-Vola mit Index-Vola geht.
#           (b) Deflationierung mit Referenzindex (Verzug 3 Monate) bei wechselnder Inflation gegen Stufe und Interpolation.
garch2 <- function(n, a = 0.10, b = 0.88) { h <- 1; z <- rt(n, 5) / sqrt(5 / 3); o <- numeric(n); hh <- numeric(n); for (i in 1:n) { hh[i] <- h; o[i] <- sqrt(h) * z[i]; h <- 1 - a - b + a * o[i]^2 + b * h }; list(r = o, h = hh) }
sb <- function(m, n, L) { neu <- runif(n) < 1 / L; neu[1] <- TRUE; st <- sample.int(m, sum(neu), TRUE); g <- cumsum(neu); (st[g] + seq_len(n) - match(g, g) - 1L) %% m + 1L }
mdd <- function(r) { w <- cumprod(1 + r); max(1 - w / cummax(w)) * 100 }
w20 <- function(r) { c <- cumsum(log1p(r)); min(c[21:length(c)] - c[1:(length(c) - 20)]) * 100 }
kz <- function(r) c(sd = sd(r) * 100, mdd = mdd(r), schlecht20 = w20(r), kurt = mean((r - mean(r))^4) / var(r)^2)
B <- 400; nb <- 2520; nf <- 1300; erg <- list()
for (fall in c("Rest_unabhaengig", "Rest_Vola_mit_Index")) { set.seed(6400 + nchar(fall)); R <- array(NA, c(B, 4, 4))
  for (b in 1:B) { gi <- garch2(nb + nf); x <- 3e-4 + 0.011 * gi$r
    rs <- if (fall == "Rest_unabhaengig") 0.0043 * garch2(nb + nf)$r else 0.0043 * sqrt(gi$h) * rt(nb + nf, 5) / sqrt(5 / 3)
    pool <- rs[(nb + 1):(nb + nf)]; xb <- x[1:nb]
    # Variante "skaliert": Rest durch gleitende Index-Vola (60 Tage, nur Vergangenheit) teilen, in der Rueckrechnung wieder malnehmen
    vx <- sqrt(stats::filter(x^2, rep(1 / 60, 60), sides = 1)); vx <- c(NA, head(vx, -1)); vx[is.na(vx)] <- mean(vx, na.rm = TRUE)
    pst <- pool / vx[(nb + 1):(nb + nf)]
    R[b, 1, ] <- kz(xb + rs[1:nb]); R[b, 2, ] <- kz(xb + sample(pool, nb, TRUE)); R[b, 3, ] <- kz(xb + pool[sb(nf, nb, 20)]); R[b, 4, ] <- kz(xb + pst[sb(nf, nb, 20)] * vx[1:nb]) }
  M <- apply(R, c(2, 3), mean); S <- apply(R[, 2:4, ] - R[, rep(1, 3), ], c(2, 3), function(z) sd(z) / sqrt(B))
  dimnames(M) <- list(c("Wahrheit", "iid", "Block20", "Block20_skaliert"), c("sd_%", "mdd_%", "schlechteste_20T_%", "Kurtosis"))
  cat(fall, " (Produkt = Index + Rest, 2520 Tage, ", B, " Laeufe)\n"); print(round(M, 3)); cat("Standardfehler der Differenz zur Wahrheit (iid, Block20, skaliert):\n"); print(signif(S, 2))
  erg[[fall]] <- data.frame(fall = fall, verfahren = rownames(M), round(M, 4), check.names = FALSE) }
write.table(do.call(rbind, erg), file.path(.arg[1], "q04_block.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
# ---- (b) Deflationierung: wahres Preisniveau taeglich; Monatsindex = Niveau zur Monatsmitte, datiert auf den Monatsersten
dd <- seq.Date(as.Date("2012-01-01"), as.Date("2023-12-31"), by = "day"); lt <- as.POSIXlt(dd); jahr <- as.numeric(dd - dd[1]) / 365.25
infl <- ifelse(jahr < 6, 0.02, ifelse(jahr < 7, 0.02 + 0.06 * (jahr - 6), ifelse(jahr < 8.5, 0.08, ifelse(jahr < 9.5, 0.08 - 0.06 * (jahr - 8.5), 0.02))))
P <- exp(cumsum(log1p(infl) / 365.25)); mi <- (lt$year - 112) * 12 + lt$mon + 1; mitte <- tapply(seq_along(dd), mi, function(i) i[ceiling(length(i) / 2)])
cpi <- P[mitte]; Dm <- as.numeric(tapply(seq_along(dd), mi, length))[mi]; ok <- mi > 3 & mi < max(mi)
stufe <- cpi[mi]; ref <- rep(NA, length(dd)); ref[ok] <- cpi[mi[ok] - 3] + (lt$mday[ok] - 1) / Dm[ok] * (cpi[mi[ok] - 2] - cpi[mi[ok] - 3])
tm <- as.numeric(mitte); interp <- exp(approx(tm, log(cpi), seq_along(dd), rule = 1)$y)                                   # log-linear zwischen Monatsmitten (ex post)
nom <- 100 * 1.01^jahr; f <- function(pidx) { r <- log(nom / pidx); j <- which(ok & !is.na(interp)); j <- j[j + 365 <= max(which(ok))]
  r1 <- (r[j + 365] - r[j]) * 100; w1 <- (log(nom / P)[j + 365] - log(nom / P)[j]) * 100; lr <- diff(r[ok & !is.na(interp)])
  c(max_fehler_1J_real_PP = max(abs(r1 - w1)), mittl_abs_fehler_1J_PP = mean(abs(r1 - w1)), kuenstl_vola_pa = sd(lr - diff(log(nom / P)[ok & !is.na(interp)])) * sqrt(365) * 100, kleinste_tagesrendite = min(lr) * 100) }
r7 <- rbind(Stufe = f(stufe), Referenz_Verzug3 = f(ref), Interpolation_expost = f(interp)); print(round(r7, 4))
write.table(data.frame(verfahren = rownames(r7), round(r7, 5)), file.path(.arg[1], "q04_deflate.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)

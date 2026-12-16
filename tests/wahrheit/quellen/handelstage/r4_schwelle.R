# Vorschlag (Wiederholung = kein Handelstag, wiederholte Werktage zaehlen, ueber Schwelle filled/Kalender verlangen) auf den Faellen aus r1_handelstage.R.
# Gleiche Fallkonstruktion und gleicher Seed wie r1_handelstage.R (Reihenfolge der Zufallszahlen gleich).
.arg <- commandArgs(TRUE); set.seed(73019)
kal <- seq(as.Date("2008-01-01"), as.Date("2019-12-31"), by = 1); wd <- as.POSIXlt(kal)$wday; N <- length(kal); yr <- format(kal, "%Y")
werk <- !(wd %in% c(0, 6)); werkSD <- !(wd %in% c(5, 6))
feier <- function(basis, k) { f <- rep(FALSE, N); for (y in unique(yr)) { i <- which(yr == y & basis); f[sample(i, k)] <- TRUE }; f }
fA <- feier(werk, 9); fB <- fA; ii <- which(fA); weg <- sample(ii, length(ii) %/% 2); fB[weg] <- FALSE; fB[sample(which(werk & !fA), length(weg))] <- TRUE; fS <- feier(werkSD, 9)
mk <- function(handel, sig, runden = NA, start = 100, mu = 2e-4) { r <- ifelse(handel, rnorm(N, mu, sig), 0); p <- start * exp(cumsum(r)); if (!is.na(runden)) { p <- round(p, runden); for (i in 2:N) if (!handel[i]) p[i] <- p[i - 1] }; p }
hA <- werk & !fA; hB <- werk & !fB; alleT <- rep(TRUE, N)
F <- list(F1 = list(zeile = werk, ha = hA, a = mk(hA, 0.011)), F2 = list(zeile = alleT, ha = hA, a = mk(hA, 0.011)), F3 = list(zeile = alleT, ha = hA, a = mk(hA, 0.0002, 2, 100, 5e-5)),
  F4 = list(zeile = alleT, ha = alleT, a = mk(alleT, 0.03, 2, 0.5)), F5 = list(zeile = werk, ha = hA, a = mk(hA, 0.011), b = mk(hA, 0.009)), F6 = list(zeile = werk, ha = hA, a = mk(hA, 0.011), b = mk(hB, 0.009)),
  F7a = list(zeile = alleT, ha = hA, a = mk(hA, 0.011), b = mk(alleT, 0.03)), F7b = list(zeile = alleT, ha = alleT, a = mk(alleT, 0.03, 2, 0.5), b = mk(hA, 0.011)),
  F8 = list(zeile = alleT, ha = werkSD & !fS, a = mk(werkSD & !fS, 0.011)), F9 = list(zeile = werk, ha = hA, a = mk(hA, 0.0002, 2, 25, 5e-5), b = mk(hA, 0.011, 2, 3000)),
  F10 = list(zeile = hA, ha = hA, a = mk(hA, 0.0002, 2, 25, 5e-5)), F11 = list(zeile = alleT, ha = hA, a = mk(hA, 0.011), b = mk(hA, 0.009)))
# zusaetzlich: uebliche Aktie, Kurs 100 und Kurs 5, 2 Stellen, MoFr mit Feiertagszeilen
F$F12_Aktie100_rund <- list(zeile = werk, ha = hA, a = mk(hA, 0.011, 2, 100)); F$F13_Aktie5_rund <- list(zeile = werk, ha = hA, a = mk(hA, 0.011, 2, 5, 0))
res <- NULL
for (s in names(F)) { z <- F[[s]]; zi <- z$zeile; a <- z$a[zi]; h <- z$ha[zi]; w <- wd[zi]; n <- length(a); ra <- c(FALSE, a[-1] == a[-n]); wt <- !(w %in% c(0, 6))
  ant <- function(i) sum(ra[i] & wt[i]) / sum(wt[i]); teil <- sapply(seq(250, n, by = 250), function(k) ant(1:k))
  res <- rbind(res, data.frame(Fall = s, Zeilen = n, Anteil_wiederholte_Werktage = round(ant(1:n), 4), Anteil_min_Praefix = round(min(teil), 4), Anteil_max_Praefix = round(max(teil), 4),
    echte_verworfen = sum(h & ra), echte_verworfen_Anteil = round(sum(h & ra) / sum(h), 4), wahre_Nichthandels_Werktage_Anteil = round(sum(!h & wt) / sum(wt), 4))) }
res$ueber_Schwelle_5.4 <- res$Anteil_wiederholte_Werktage > 0.054; res$Praefix_wechselt_Seite <- (res$Anteil_min_Praefix > 0.054) != (res$Anteil_max_Praefix > 0.054)
write.table(res, file.path(.arg[1], "r4_schwelle.tsv"), sep = "\t", quote = FALSE, row.names = FALSE); options(width = 250); print(res, row.names = FALSE)

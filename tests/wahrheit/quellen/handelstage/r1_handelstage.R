# Handelstagsregeln W/Z gegen alle Zeilen gegen heute, gleiche Faelle, bekannte Wahrheit. Eigener Seed.
.arg <- commandArgs(TRUE); suppressMessages(library(SimLev, lib.loc = .arg[1])); q <- function(e) suppressMessages(suppressWarnings(e)); set.seed(73019)
locf <- function(v, m) { o <- rep(NA_real_, length(m)); o[m] <- v; i <- cummax(ifelse(m, seq_along(m), 0L)); o[i > 0] <- o[i[i > 0]]; o }
ind <- list(vol20 = function(D, td) indicator_volatility(D, n = 20, ppy = 252, columns = "a", trading_days = td)$a,
            vol252 = function(D, td) indicator_volatility(D, n = 252, ppy = 252, columns = "a", trading_days = td)$a,
            sma200 = function(D, td) indicator_ma(D, n = 200, columns = "a", trading_days = td)$a,
            roc20 = function(D, td) indicator_roc(D, n = 20, columns = "a", trading_days = td)$a)
mit <- function(d, m, f) locf(q(f(d[m, c("date", "a"), drop = FALSE], "all")), m)
kal <- seq(as.Date("2008-01-01"), as.Date("2019-12-31"), by = 1); wd <- as.POSIXlt(kal)$wday; N <- length(kal); yr <- format(kal, "%Y")
werk <- !(wd %in% c(0, 6)); werkSD <- !(wd %in% c(5, 6))                       # Mo-Fr bzw. So-Do
feier <- function(basis, k) { f <- rep(FALSE, N); for (y in unique(yr)) { i <- which(yr == y & basis); f[sample(i, k)] <- TRUE }; f }
fA <- feier(werk, 9); fB <- fA; ii <- which(fA); weg <- sample(ii, length(ii) %/% 2); fB[weg] <- FALSE; fB[sample(which(werk & !fA), length(weg))] <- TRUE
fS <- feier(werkSD, 9)
mk <- function(handel, sig, runden = NA, start = 100, mu = 2e-4) { r <- ifelse(handel, rnorm(N, mu, sig), 0); p <- start * exp(cumsum(r)); if (!is.na(runden)) { p <- round(p, runden); for (i in 2:N) if (!handel[i]) p[i] <- p[i - 1] }; p }
hA <- werk & !fA; hB <- werk & !fB; alleT <- rep(TRUE, N)
# Fall: zeile = Zeilen der Tabelle, ha = wahre Handelstage Zielspalte a, a = Kurs, b = zweite Spalte oder NULL
F <- list(
  F1_MoFr_1Sp_Feiertag_LOCF      = list(zeile = werk,  ha = hA, a = mk(hA, 0.011)),
  F2_Kal_1Sp_LOCF                = list(zeile = alleT, ha = hA, a = mk(hA, 0.011)),
  F3_Kal_1Sp_Geldmarkt_rund      = list(zeile = alleT, ha = hA, a = mk(hA, 0.0002, 2, 100, 5e-5)),
  F4_Kal_1Sp_Krypto_rund         = list(zeile = alleT, ha = alleT, a = mk(alleT, 0.03, 2, 0.5)),
  F5_MoFr_2Sp_gleicher_Kalender  = list(zeile = werk,  ha = hA, a = mk(hA, 0.011), b = mk(hA, 0.009)),
  F6_MoFr_2Sp_versch_Feiertage   = list(zeile = werk,  ha = hA, a = mk(hA, 0.011), b = mk(hB, 0.009)),
  F7a_Kal_Aktie_neben_Krypto     = list(zeile = alleT, ha = hA, a = mk(hA, 0.011), b = mk(alleT, 0.03)),
  F7b_Kal_Krypto_rund_neben_Aktie = list(zeile = alleT, ha = alleT, a = mk(alleT, 0.03, 2, 0.5), b = mk(hA, 0.011)),
  F8_Kal_1Sp_SoDo_Boerse         = list(zeile = alleT, ha = werkSD & !fS, a = mk(werkSD & !fS, 0.011)),
  F9_MoFr_Geldmarkt_rund_neben_Index = list(zeile = werk, ha = hA, a = mk(hA, 0.0002, 2, 25, 5e-5), b = mk(hA, 0.011, 2, 3000)),
  F10_Handelstabelle_Geldmarkt_rund = list(zeile = hA, ha = hA, a = mk(hA, 0.0002, 2, 25, 5e-5)),
  F11_Kal_2Sp_gleicher_Kalender  = list(zeile = alleT, ha = hA, a = mk(hA, 0.011), b = mk(hA, 0.009)))
res <- NULL
for (s in names(F)) { z <- F[[s]]; zi <- z$zeile; d <- data.frame(date = kal[zi], a = z$a[zi]); if (!is.null(z$b)) d$b <- z$b[zi]
  h <- z$ha[zi]; w <- wd[zi]; we <- w %in% c(0, 6); n <- nrow(d); rp <- function(v) c(FALSE, v[-1] == v[-n])
  ra <- rp(d$a); alle <- if (is.null(z$b)) ra else ra & rp(d$b)
  regeln <- list(wahr = h, alle_Zeilen = rep(TRUE, n), W = !(ra & we), Z = !((ra & we) | (ra & alle & !we)),
                 heute_wiederholt = !ra)
  if (is.null(z$b)) regeln$Z <- NULL                                           # bei einer Spalte gilt W
  jahre <- as.numeric(d$date[n] - d$date[1]) / 365.25
  for (k in names(regeln)) { m <- regeln[[k]]; zeile <- data.frame(Fall = s, Regel = k, Zeilen_je_Jahr = round(sum(m) / jahre, 1), echte_verworfen = sum(h & !m), gefuellte_behalten = sum(!h & m))
    for (f in names(ind)) { wahr <- mit(d, h, ind[[f]]); v <- mit(d, m, ind[[f]]); ok <- h & !is.na(wahr) & !is.na(v) & wahr != 0; qv <- v[ok] / wahr[ok]
      zeile[[paste0(f, "_Mittel")]] <- round(mean(qv), 4); zeile[[paste0(f, "_maxrel")]] <- signif(max(abs(qv - 1)), 3); zeile[[paste0(f, "_Anteil_anders")]] <- round(mean(abs(qv - 1) > 1e-9), 4) }
    zeile$vol252_Mittel_ppyZeilen <- round(zeile$vol252_Mittel * sqrt(zeile$Zeilen_je_Jahr / 252), 4)   # Wechselwirkung: ppy = Zeilen je Jahr der Regel
    res <- rbind(res, zeile) }
  # heutiger Standard auf der ganzen Tabelle (auto)
  zeile <- data.frame(Fall = s, Regel = "heute_auto_Aufruf", Zeilen_je_Jahr = NA, echte_verworfen = NA, gefuellte_behalten = NA)
  for (f in names(ind)) { wahr <- mit(d, h, ind[[f]]); v <- q(ind[[f]](d, "auto")); ok <- h & !is.na(wahr) & !is.na(v) & wahr != 0; qv <- v[ok] / wahr[ok]
    zeile[[paste0(f, "_Mittel")]] <- round(mean(qv), 4); zeile[[paste0(f, "_maxrel")]] <- signif(max(abs(qv - 1)), 3); zeile[[paste0(f, "_Anteil_anders")]] <- round(mean(abs(qv - 1) > 1e-9), 4) }
  zeile$vol252_Mittel_ppyZeilen <- NA; res <- rbind(res, zeile) }
write.table(res, file.path(.arg[2], "r1_handelstage.tsv"), sep = "\t", quote = FALSE, row.names = FALSE)
op <- options(width = 250); print(res[, c("Fall", "Regel", "Zeilen_je_Jahr", "echte_verworfen", "gefuellte_behalten", "vol20_Mittel", "vol252_Mittel", "vol252_Mittel_ppyZeilen", "sma200_maxrel", "roc20_Anteil_anders")], row.names = FALSE)
# Spaltenabhaengigkeit von Z: Ergebnis fuer a mit und ohne Spalte b (F6)

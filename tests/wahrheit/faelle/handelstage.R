# Handelstage (GKA): Handelstagsmaske und ppy an einer Stelle. Quellen: quellen/handelstage/r1_handelstage.R (12 Fälle mit
# bekannter Wahrheit), q03_handelstage.R (zwei Spalten mit getrennten Feiertagskalendern über backcast_fit).
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
quelle <- function(skript) {                                   # Quellskript in einen eigenen Ordner neben dem Ergebnis
  o <- file.path(dirname(AUS), paste0("handelstage_", sub("\\.R$", "", basename(skript)))); dir.create(o, showWarnings = FALSE)
  rc <- system2("Rscript", c(file.path(WAHRHEIT, "quellen", "handelstage", skript), LIB, o), stdout = FALSE, stderr = FALSE)
  if (rc != 0) stop("Quelle ", skript, " mit Rückgabe ", rc); o
}
# (1) 12 Fälle: heutiger Aufruf (trading_days = "auto") gegen die wahren Handelstage
r1 <- read.delim(file.path(quelle("r1_handelstage.R"), "r1_handelstage.tsv"), check.names = FALSE)
a <- r1[r1$Regel == "heute_auto_Aufruf", ]
for (i in seq_len(nrow(a))) {
  z <- a[i, ]; anders <- max(z$vol20_Anteil_anders, z$vol252_Anteil_anders, z$sma200_Anteil_anders, z$roc20_Anteil_anders)
  melde("GKA-HANDELSTAGE-1", paste(z$Fall, "vol(252) auto / wahr"), zahl(z$vol252_Mittel), "1,000 (±0,0005)", abs(z$vol252_Mittel - 1) <= 5e-4)
  melde("GKA-HANDELSTAGE-1", paste(z$Fall, "Anteil Zeilen mit anderem Wert (vol20, vol252, sma200, roc20)"), zahl(anders), "0", anders == 0)
}
# (2) zwei Spalten mit getrennten Feiertagen: auto gleich der Rechnung mit wahrem filled
q3 <- read.delim(file.path(quelle("q03_handelstage.R"), "q03_zwei_spalten.tsv"), check.names = FALSE)
au <- q3[q3$regel == "auto", ]; wa <- q3[q3$regel == "filled_wahr", ]
melde("GKA-HANDELSTAGE-2", "Beobachtungen auto / wahr (Mittel über 20 Läufe)", paste(zahl(au$n_obs), zahl(wa$n_obs)), "gleich", au$n_obs == wa$n_obs)
melde("GKA-HANDELSTAGE-2", "Tracking Error auto (wahr 0,0823)", zahl(au$TE), "0,082 (gleich wahr ±0,0005)", abs(au$TE - wa$TE) <= 5e-4)
melde("GKA-HANDELSTAGE-2", "beta linear auto", zahl(au$beta_linear), "2,0000 (±0,00005)", abs(au$beta_linear - 2) <= 5e-5)
# (3) Einfügen einer Zeile (Wochenende, Wert wiederholt) ändert keinen anderen Wert
d0 <- mkdaten(800L, 1L, 41L); i <- which(as.POSIXlt(d0$date)$wday == 5L & seq_len(nrow(d0)) >= 400L)[1]
neu <- data.frame(date = d0$date[i] + 1, A1 = d0$A1[i])                    # Samstag nach Zeile i mit wiederholtem Kurs
stopifnot(as.POSIXlt(neu$date)$wday %in% c(0L, 6L))
d1 <- rbind(d0[1:i, ], neu, d0[(i + 1):nrow(d0), ])
f <- list(vol20 = function(D) indicator_volatility(D, n = 20, ppy = 252, columns = "A1")$A1,
          sma200 = function(D) indicator_ma(D, n = 200, columns = "A1")$A1, roc20 = function(D) indicator_roc(D, n = 20, columns = "A1")$A1)
for (nm in names(f)) {
  v0 <- q(f[[nm]](d0)); v1 <- q(f[[nm]](d1))[-(i + 1)]
  n_anders <- sum(!(is.na(v0) & is.na(v1)) & (is.na(v0) | is.na(v1) | v0 != v1))
  melde("GKA-HANDELSTAGE-3", paste(nm, "andere Werte nach Einfügen einer Wochenendzeile"), n_anders, 0, n_anders == 0)
}
# (4) ppy aus den Daten: richtige Frequenzklasse an jedem Startpunkt (je 21 Zeilen)
S <- asNamespace("SimLev"); klassen <- c(12, 52, 252, 365)
kl <- function(p) klassen[which.min(abs(log(p / klassen)))]
mk_daten <- list(
  boerse = { k <- seq(as.Date("2010-01-01"), as.Date("2014-12-31"), by = "day"); w <- as.POSIXlt(k)$wday; h <- k[!(w %in% c(0, 6))]
             set.seed(52); h[-sort(sample(seq_along(h), 45))] },                          # Mo-Fr ohne 45 Feiertage
  kalender = seq(as.Date("2010-01-01"), as.Date("2014-12-31"), by = "day"),
  woche = seq(as.Date("2010-01-01"), by = "week", length.out = 260),
  monat = seq(as.Date("2000-01-31"), by = "month", length.out = 120))
wahr <- c(boerse = 252, kalender = 365, woche = 52, monat = 12)
for (nm in names(mk_daten)) {
  dd <- mk_daten[[nm]]; fehl <- 0; n <- 0
  for (s in seq_len(length(dd) - 20L)) { p <- .Call(S$C_ueb_ppy_dates, as.double(dd[s:(s + 20L)]), 21L, 1L); n <- n + 1; if (kl(p) != wahr[[nm]]) fehl <- fehl + 1 }
  melde("GKA-HANDELSTAGE-4", paste(nm, "Startpunkte mit falscher Frequenzklasse"), sprintf("%d/%d", fehl, n), "0", fehl == 0)
}

# Gegenprobe zu b8_roll mit anderen Faellen; Alternative r2_alt (double, verschoben). Wahrheit: b8_wahr (__float128) aus b8_roll.c.
.arg <- commandArgs(TRUE); suppressMessages(library(SimLev, lib.loc = .arg[1])); q <- function(e) suppressMessages(suppressWarnings(e))
dyn.load(file.path(.arg[3], "b8_roll.so")); dyn.load(file.path(.arg[3], "r2_alt.so")); set.seed(31337)
ers <- NULL; pv <- function(x, n, s = 1L) { r <- .C("b8_roll_var", as.double(x), length(x), as.integer(n), as.integer(s), o = double(length(x)), e = integer(2), NAOK = TRUE); ers <<- r$e; r$o }
na <- NULL; av <- function(x, n, s = 1L) { r <- .C("r2_roll_var", as.double(x), length(x), as.integer(n), as.integer(s), o = double(length(x)), e = integer(1), NAOK = TRUE); na <<- r$e; r$o }
pxy <- function(x, y, n, aus) .C("b8_roll_xy", as.double(x), as.double(y), length(x), as.integer(n), as.integer(aus), o = double(length(x)), NAOK = TRUE)$o
pst <- function(y, n) .C("b8_roll_slope_t", as.double(y), length(y), as.integer(n), o = double(length(y)), NAOK = TRUE)$o
wahr <- function(x, y, n, art, s = 1L) .C("b8_wahr", as.double(x), as.double(y), length(x), as.integer(n), as.integer(art), as.integer(s), o = double(length(x)), NAOK = TRUE)$o
rel <- function(a, w, ab = 1, bis = length(w)) { i <- seq_along(w); ok <- is.finite(w) & w != 0 & i >= ab & i <= bis; if (!any(ok)) return(NA); if (any(!is.finite(a[ok]))) return(Inf); max(abs(a[ok] - w[ok]) / abs(w[ok])) }
ksd <- function(x, n) { v <- q(indicator_rolling(x, n = n, stat = "sd")); if (is.list(v)) v[[1]] else v }
L <- 25200; res <- NULL
zu <- function(fall, n, gr, blue, alt = NA, kern = NA, bem = "") res <<- rbind(res, data.frame(Fall = fall, Fenster = n, Groesse = gr, rel_b8_roll = signif(blue, 3), rel_Alternative = signif(alt, 3), rel_Kern_heute = signif(kern, 3), Bemerkung = bem))
# G1 Kurs mit Spruengen und Vol-Haeufung (anderer Prozess als in b8_roll.c), Fenster 2..5000 (auch > 4096)
sg <- 0.012 * exp(cumsum(rnorm(L, 0, 0.02))); sg <- pmin(pmax(sg, 0.003), 0.08); p <- 37.5 * exp(cumsum(rnorm(L, 0, 1) * sg + (runif(L) < 0.002) * rnorm(L, 0, 0.15)))
for (n in c(2, 5, 20, 252, 2520, 5000)) { w <- sqrt(wahr(p, p, n, 0)); zu("G1 Kurs SV+Spruenge", n, "sd", rel(sqrt(pv(p, n)), w), rel(sqrt(av(p, n)), w), if (n <= 2520) rel(ksd(p, n), w) else NA, sprintf("b8_roll Ersatz %d/%d; Alt Neuaufbau %d", ers[1], ers[2], na)) }
# G2 Renditen (klein, Mittel nahe 0)
r <- diff(log(p)); for (n in c(20, 252)) { w <- sqrt(wahr(r, r, n, 0)); zu("G2 Renditen", n, "sd", rel(sqrt(pv(r, n)), w), rel(sqrt(av(r, n)), w), rel(ksd(r, n), w), sprintf("Alt Neuaufbau %d", na)) }
# G3 Niveau 1e6 + sd 1e-3 (wie Test T2 in b8_roll.c, anderer Seed), Fenster 2520: Ersatzweg-Zeilen
x <- 1e6 + rnorm(L, 0, 1e-3); for (n in c(252, 2520)) { w <- sqrt(wahr(x, x, n, 0)); zu("G3 Niveau 1e6, sd 1e-3", n, "sd", rel(sqrt(pv(x, n)), w), rel(sqrt(av(x, n)), w), rel(ksd(x, n), w), sprintf("b8_roll Ersatz %d/%d; Alt Neuaufbau %d", ers[1], ers[2], na)) }
# G4 Ausreisser 1e12: IM Fenster (5000..5251) und danach
x <- rnorm(L); x[5000] <- 1e12; w <- sqrt(wahr(x, x, 252, 0))
zu("G4a Ausreisser 1e12, Zeilen im Fenster", 252, "sd", rel(sqrt(pv(x, 252)), w, 5000, 5251), rel(sqrt(av(x, 252)), w, 5000, 5251), rel(ksd(x, 252), w, 5000, 5251))
zu("G4b Ausreisser 1e12, Zeilen danach", 252, "sd", rel(sqrt(pv(x, 252)), w, 5252), rel(sqrt(av(x, 252)), w, 5252), rel(ksd(x, 252), w, 5252), sprintf("b8_roll Ersatz %d/%d; Alt Neuaufbau %d", ers[1], ers[2], na))
# G5 Ueberlauf des Quadrats: Ausreisser 1e160 (endlich), Zeilen danach
x <- rnorm(L); x[5000] <- 1e160; w <- sqrt(wahr(x, x, 252, 0)); a <- sqrt(pv(x, 252)); b <- sqrt(av(x, 252)); k <- ksd(x, 252); i <- 5252:L
zu("G5 Ausreisser 1e160, Zeilen danach", 252, "sd", rel(a, w, 5252), rel(b, w, 5252), rel(k, w, 5252), sprintf("b8_roll: %d Zeilen genau 0, %d NaN nach dem Fenster; Alt: %d / %d; Kern: %d / %d", sum(a[i] == 0, na.rm = TRUE), sum(is.na(a[i])), sum(b[i] == 0, na.rm = TRUE), sum(is.na(b[i])), sum(k[i] == 0, na.rm = TRUE), sum(is.na(k[i]))))
# G6 fast flach: 0.3 und 0.1*3 im Wechsel (Unterschied 1 ulp)
x <- rep(c(0.3, 0.1 * 3), L / 2)[1:5000]; w <- sqrt(wahr(x, x, 20, 0)); zu("G6 Wechsel 0.3 / 0.1*3", 20, "sd", rel(sqrt(pv(x, 20)), w), rel(sqrt(av(x, 20)), w), rel(ksd(x, 20), w))
# G7 Korrelation / Steigung ohne Waechter: zwei Kurse mit hohem Niveau und kleiner Streuung
for (nv in c(1e4, 1e6, 1e8)) { x <- nv + cumsum(rnorm(L, 0, 1e-3)); y <- nv + 0.5 * (x - nv) + cumsum(rnorm(L, 0, 1e-3)); kc <- tryCatch({ v <- q(indicator_correlation(x, y, n = 252)); if (is.list(v)) v[[1]] else v }, error = function(e) rep(NA_real_, L))
  w <- wahr(x, y, 252, 1); zu(sprintf("G7 Korrelation Niveau %g, Schritt 1e-3", nv), 252, "cor (abs.)", max(abs(pxy(x, y, 252, 0) - w), na.rm = TRUE), NA, max(abs(kc - w), na.rm = TRUE), sprintf("b8_roll NaN ausserhalb Anlauf: %d", sum(is.na(pxy(x, y, 252, 0))[252:L])))
  w <- wahr(x, y, 252, 2); zu(sprintf("G7 Steigung y auf x Niveau %g", nv), 252, "slope", rel(pxy(x, y, 252, 1), w), NA, NA) }
# G8 Steigung auf Zeit mit NA in Zeile 1000 und Niveau 1e9
y <- log(p); y[1000] <- NA; w <- wahr(y, y, 90, 3); a <- pst(y, 90); zu("G8 Steigung Zeit, NA Zeile 1000", 90, "slope", rel(a, w), NA, NA, sprintf("NA-Zeilen b8_roll %d, Wahrheit %d", sum(is.na(a)), sum(is.na(w))))
y <- 1e9 + cumsum(rnorm(L, 0, 1e-4)); w <- wahr(y, y, 2520, 3); zu("G8 Steigung Zeit, Niveau 1e9 Schritt 1e-4", 2520, "slope", rel(pst(y, 2520), w), NA, NA)
# G9 Fenster 1 und Stichprobenvarianz
x <- rnorm(50); a <- pv(x, 1); zu("G9 Fenster 1, Stichprobe (n-1 = 0)", 1, "var", NA, NA, NA, sprintf("b8_roll gibt: %s", paste(unique(a), collapse = ",")))
write.table(res, file.path(.arg[2], "r2_roll.tsv"), sep = "\t", quote = FALSE, row.names = FALSE); options(width = 250); print(res, row.names = FALSE)

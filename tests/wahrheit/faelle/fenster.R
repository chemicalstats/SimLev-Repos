# Fenster (GFE): Fensterkern. Wahrheit: b8_wahr aus quellen/gleitend/b8_roll.c (Zwei-Durchgang in __float128); Fälle wie
# quellen/gleitend/r2_roll.R (Niveaus, Ausreißer, Sprünge), geprüft an den Exporten indicator_rolling (var, sd) und
# indicator_correlation.
source(file.path(dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))), "gemein.R"))
bau <- file.path(dirname(AUS), "bau")
if (!file.exists(file.path(bau, "b8_roll.so"))) {
  rc <- system2("bash", c(file.path(WAHRHEIT, "quellen", "bau.sh"), file.path(WAHRHEIT, "..", "..", "core"), bau), stdout = FALSE, stderr = FALSE)
  if (rc != 0) stop("Bau der Gegenrechnungen mit Rückgabe ", rc)
}
dyn.load(file.path(bau, "b8_roll.so"))
wahr <- function(x, y, n, art) .C("b8_wahr", as.double(x), as.double(y), length(x), as.integer(n), as.integer(art), 1L, o = double(length(x)), NAOK = TRUE)$o
rel <- function(a, w, ab = 1L, bis = length(w)) { i <- seq_along(w); ok <- is.finite(w) & w != 0 & i >= ab & i <= bis
  if (!any(ok)) return(NA_real_); if (any(!is.finite(a[ok]))) return(Inf); max(abs(a[ok] - w[ok]) / abs(w[ok])) }
roll <- function(x, n, st) { v <- q(indicator_rolling(x, n = n, stat = st)); if (is.list(v)) v[[1]] else v }
set.seed(20261130); L <- 25200L; zellen <- NULL
zelle <- function(fall, n, f, wert) zellen <<- rbind(zellen, data.frame(fall = fall, n = n, f = f, rel = wert))
sg <- pmin(pmax(0.012 * exp(cumsum(rnorm(L, 0, 0.02))), 0.003), 0.08)
p <- 37.5 * exp(cumsum(rnorm(L) * sg + (runif(L) < 0.002) * rnorm(L, 0, 0.15)))
for (n in c(2L, 5L, 20L, 252L, 2520L)) { w <- wahr(p, p, n, 0); zelle("Kurs mit Sprüngen", n, "var", rel(roll(p, n, "var"), w)); zelle("Kurs mit Sprüngen", n, "sd", rel(roll(p, n, "sd"), sqrt(w))) }
r <- diff(log(p)); for (n in c(20L, 252L)) { w <- wahr(r, r, n, 0); zelle("Renditen", n, "sd", rel(roll(r, n, "sd"), sqrt(w))) }
for (nv in c(1e6, 1e8, 1e9)) { x <- nv + rnorm(L, 0, 1e-3); for (n in c(252L, 2520L)) { w <- wahr(x, x, n, 0); zelle(sprintf("Niveau %g, sd 1e-3", nv), n, "sd", rel(roll(x, n, "sd"), sqrt(w))) } }
x <- rnorm(L); x[5000] <- 1e12; w <- wahr(x, x, 252, 0)
zelle("Ausreißer 1e12 im Fenster", 252L, "sd", rel(roll(x, 252L, "sd"), sqrt(w), 5000L, 5251L)); zelle("Ausreißer 1e12 danach", 252L, "sd", rel(roll(x, 252L, "sd"), sqrt(w), 5252L))
x <- rnorm(L); x[5000] <- 1e160; w <- wahr(x, x, 252, 0); zelle("Ausreißer 1e160 danach", 252L, "sd", rel(roll(x, 252L, "sd"), sqrt(w), 5252L))
for (nv in c(1e4, 1e6, 1e8)) { x <- nv + cumsum(rnorm(L, 0, 1e-3)); y <- nv + 0.5 * (x - nv) + cumsum(rnorm(L, 0, 1e-3))
  k <- q(indicator_correlation(x, y, n = 252)); if (is.list(k)) k <- k[[1]]; w <- wahr(x, y, 252, 1)
  zelle(sprintf("Korrelation Niveau %g", nv), 252L, "cor (absolut)", max(abs(k - w), na.rm = TRUE)) }
for (i in seq_len(nrow(zellen))) { z <- zellen[i, ]
  melde("GFE-FENSTER-1", sprintf("%s, Fenster %d, %s: Fehler gegen 128 Bit", z$fall, z$n, z$f), zahl(z$rel), "≤ 1e-13", isTRUE(z$rel <= 1e-13)) }
# flache Fenster genau 0
for (c0 in c(0.3, 123.456, 1e9 + 0.1)) { x <- rep(c0, 600L); v <- roll(x, 20L, "sd")[20:600]
  melde("GFE-FENSTER-2", sprintf("konstant %g, Fenster 20: Zeilen ungleich 0", c0), sum(is.na(v) | v != 0), 0, all(!is.na(v) & v == 0)) }
# Fenster mit NaN oder Inf geben NA, alle anderen einen Wert
for (sw in c(NaN, Inf, -Inf)) { x <- rnorm(400L); x[200] <- sw; v <- roll(x, 20L, "sd"); im <- 200:219; aus <- setdiff(20:400, im)
  melde("GFE-FENSTER-3", sprintf("Wert %s in Zeile 200: Fenster mit dem Wert NA, übrige endlich", format(sw)), sprintf("%d/%d NA, %d/%d endlich", sum(is.na(v[im])), length(im), sum(is.finite(v[aus])), length(aus)),
        "20/20 NA, 361/361 endlich", all(is.na(v[im])) && all(is.finite(v[aus]))) }

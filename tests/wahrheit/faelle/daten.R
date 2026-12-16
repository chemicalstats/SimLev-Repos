# Simulierte Kurse, in R und Python bitgleich erzeugt (daten.py): Park-Miller-Generator (16807 x mod 2^31 - 1, exakt in
# double), gleichverteilte Tagesrenditen mit Mittel mu und Standardabweichung sd, Kurs = start * exp(kumulierte Summe)
# (glibc-exp in beiden Sprachen), Handelstage Mo-Fr ab 1925-01-05.
pm_folge <- function(n, seed) {                                # Start aus dem Startwert, die ersten 20 Werte verworfen
  x <- (as.double(seed) * 7919 + 1) %% 2147483647; u <- numeric(n)
  for (i in seq_len(20)) x <- (16807 * x) %% 2147483647
  for (i in seq_len(n)) { x <- (16807 * x) %% 2147483647; u[i] <- x / 2147483647 }
  u
}
werktage <- function(n, ab = as.Date("1925-01-05")) {
  alle <- seq(ab, by = "day", length.out = ceiling(n * 7 / 5) + 10)
  alle[!(as.POSIXlt(alle)$wday %in% c(0L, 6L))][seq_len(n)]
}
kurse <- function(n, seed, mu = 3e-4, sd = 0.01, start = 100) {
  u <- pm_folge(n, seed); r <- mu + sd * sqrt(12) * (u - 0.5)
  s <- 0; p <- numeric(n)
  for (i in seq_len(n)) { s <- s + r[i]; p[i] <- start * exp(s) }
  p
}
mkdaten <- function(n, k, seed = 1, mu = 3e-4, sd = 0.01) {
  df <- data.frame(date = werktage(n))
  for (j in seq_len(k)) df[[paste0("A", j)]] <- kurse(n, seed * 1000 + j, mu, sd)
  df
}

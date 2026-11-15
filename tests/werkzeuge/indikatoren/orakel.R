# tests/werkzeuge/indikatoren/orakel.R – Teil des Orakelvergleichs der Indikatorbibliothek (seit 1.6.6; Aufruf
# über orakel.py). Nur Entwicklung: TTR ist keine Abhängigkeit von SimLev (GPL; nur aufgerufen, nichts übernommen).
#
#   Rscript orakel.R eingaben <ordner>            Eingabereihen (fester Startwert) als Hex nach <ordner>/eingaben.txt
#   Rscript orakel.R simlev <ordner>              SimLev-Ausdrücke aus faelle.tsv -> <ordner>/simlev.txt (R_LIBS mit SimLev)
#   Rscript orakel.R ttr <ordner> <ttr-bibliothek> TTR-Ausdrücke aus faelle.tsv -> <ordner>/ttr.txt
args <- commandArgs(TRUE)
modus <- args[1]; dir <- args[2]
hier <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])))
hx <- function(v) paste(vapply(as.numeric(v), function(z) paste(writeBin(z, raw(), size = 8, endian = "big"), collapse = ""), ""), collapse = " ")
unhx <- function(s) { if (!nzchar(s)) return(numeric(0)); t <- strsplit(s, " ")[[1]]
  vapply(t, function(h) readBin(as.raw(strtoi(substring(h, seq(1, 15, 2), seq(2, 16, 2)), 16L)), "double", size = 8, endian = "big"), 0, USE.NAMES = FALSE) }
if (modus == "eingaben") {
  set.seed(20261111)
  m <- 2000
  V <- list(p = round(100 * cumprod(1 + rnorm(m, 2e-4, 0.012)), 2),
            h = 1e4 + round(cumsum(rnorm(m, 0, 1e-3)), 6),
            r = rnorm(m, 1e-4, 0.01))
  V$l <- c(rep(NA_real_, 10), V$p[1:(m - 10)])
  # seit 1.6.6: Vergleichsreihe y (q, mit p korreliert; nach den übrigen Reihen erzeugt, deren Bits bleiben gleich)
  V$q <- round(50 * cumprod(1 + 0.5 * c(0, diff(V$p) / V$p[-m]) + rnorm(m, 0, 0.009)), 2)
  writeLines(vapply(names(V), function(k) paste0(k, "\t", hx(V[[k]])), ""), file.path(dir, "eingaben.txt"))
  quit(save = "no")
}
V <- list()
for (l in readLines(file.path(dir, "eingaben.txt"))) { p <- strsplit(l, "\t", fixed = TRUE)[[1]]; V[[p[1]]] <- unhx(p[2]) }
F <- read.delim(file.path(hier, "faelle.tsv"), comment.char = "#", colClasses = "character", quote = "")
# seit 1.6.6: y = Vergleichsreihe q; fenster(x, n, f) = f je Fenster der letzten n Werte, davor NA (zweite Rechnung in Basis-R
# für Größen ohne TTR-Gegenstück)
y <- V$q
fenster <- function(x, n, f) c(rep(NA_real_, n - 1), vapply(n:length(x), function(i) f(x[(i - n + 1):i]), 0))
fenster2 <- function(x, y, n, f) c(rep(NA_real_, n - 1), vapply(n:length(x), function(i) f(x[(i - n + 1):i], y[(i - n + 1):i]), 0))
source(file.path(hier, "orakel_i3c.R"))   # seit 1.6.6: zweite Rechnungen (Persistenz, Varianzquotient, Turbulenz)
if (modus == "ttr") { .libPaths(c(args[3], .libPaths())); suppressMessages(library(TTR)) } else suppressMessages(library(SimLev))
spalte <- if (modus == "ttr") "ttr" else "simlev"
out <- character(0)
for (i in seq_len(nrow(F))) {
  e <- F[[spalte]][i]
  if (e == "-") next
  x <- V[[F$reihe[i]]]
  r <- tryCatch(suppressMessages(suppressWarnings(eval(parse(text = e)))), error = function(err) paste("FEHLER:", conditionMessage(err)))
  out <- c(out, paste0(F$id[i], "\t", if (is.character(r)) r else hx(as.numeric(r))))
}
writeLines(out, file.path(dir, paste0(modus, ".txt")))

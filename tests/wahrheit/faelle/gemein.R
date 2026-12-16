# Gemeinsame Hilfen der Wahrheitsfälle (R). Aufruf jedes Falls: Rscript <fall>.R <R-Bibliothek mit SimLev> <ergebnis.tsv>
# Jede Zeile des Ergebnisses: id, sprache, groesse, ist, soll, urteil (erfuellt | verfehlt).
.arg <- commandArgs(TRUE)
LIB <- .arg[1]; AUS <- .arg[2]
.libPaths(c(LIB, .libPaths()))
suppressMessages(library(SimLev, lib.loc = LIB))
stopifnot(startsWith(normalizePath(find.package("SimLev")), normalizePath(LIB)))
HIER <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])))
WAHRHEIT <- normalizePath(file.path(HIER, ".."))
q <- function(e) suppressMessages(suppressWarnings(e))
source(file.path(HIER, "daten.R"))

melde <- function(id, groesse, ist, soll, ok) {
  z <- paste(id, "R", groesse, ist, soll, if (isTRUE(ok)) "erfuellt" else "verfehlt", sep = "\t")
  cat(z, "\n", sep = "", file = AUS, append = TRUE)
}
zahl <- function(x) if (length(x) != 1 || is.na(x)) "NA" else sprintf("%.17g", x)

# Fingerabdruck: kanonischer Text aller Blätter (Zahlen als Hexadezimal-Gleitkomma), daraus MD5
.blatt <- function(x) {
  if (inherits(x, "Date")) x <- unclass(x)
  if (is.factor(x)) x <- as.character(x)
  if (is.double(x)) return(ifelse(is.na(x), ifelse(is.nan(x), "NaN", "NA"), sprintf("%a", x)))
  if (is.integer(x) || is.logical(x)) return(ifelse(is.na(x), "NA", as.character(as.integer(x))))
  if (is.character(x)) return(ifelse(is.na(x), "NA", x))
  if (is.null(x)) return("NULL")
  if (is.function(x) || is.environment(x) || is.language(x)) return(paste0("<", typeof(x), ">"))
  as.character(x)
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
.satz <- function(x) {                       # Liste gleich gebauter Einträge (Buchungen) spaltenweise: gleicher Inhalt, schneller
  if (!is.list(x) || is.data.frame(x) || length(x) < 2 || !is.list(x[[1]])) return(NULL)
  n <- names(x[[1]]); if (is.null(n)) return(NULL)
  if (!all(vapply(x, function(e) is.list(e) && identical(names(e), n), NA))) return(NULL)
  sp <- list()
  for (f in n) { v <- lapply(x, `[[`, f); nul <- lengths(v) == 0L; v[nul] <- list(NA)
                 if (any(lengths(v) != 1L) || any(vapply(v, is.list, NA))) return(NULL)
                 k <- class(v[[which(!nul)[1L]]] %||% NA); u <- unlist(v, use.names = FALSE); if ("Date" %in% k) u <- unclass(u)
                 sp[[f]] <- u; if (any(nul)) sp[[paste0(f, "#NULL")]] <- which(nul) }
  sp
}
kanon <- function(x, pfad = "") {
  s <- .satz(x); if (!is.null(s)) return(c(paste0(pfad, "{", length(x), "}"), kanon(s, pfad)))
  if (is.list(x)) {
    n <- names(x); if (is.null(n)) n <- as.character(seq_along(x))
    unlist(lapply(seq_along(x), function(i) kanon(x[[i]], paste0(pfad, "/", n[i]))), use.names = FALSE)
  } else {
    d <- dim(x); kopf <- paste0(pfad, if (!is.null(d)) paste0("[", paste(d, collapse = "x"), "]") else "", "=")
    paste0(kopf, paste(.blatt(as.vector(x)), collapse = ","))
  }
}
fingerabdruck <- function(x) {
  f <- tempfile(tmpdir = dirname(AUS)); writeLines(kanon(x), f, useBytes = TRUE)
  h <- unname(tools::md5sum(f)); unlink(f); h
}
lies_soll <- function(datei) read.delim(file.path(WAHRHEIT, "soll", datei), colClasses = "character", check.names = FALSE)

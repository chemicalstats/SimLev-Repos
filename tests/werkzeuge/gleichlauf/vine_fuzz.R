# tests/werkzeuge/gleichlauf/vine_fuzz.R – Zufallsfamilie vine (seit 1.6.6): Vine-Copulas im Kern
# (core/slc_abh_vine.cpp), copula_vine_fit und scenario_copula (neuer Weg); Werte als Hex (ref_tools.R), Meldungen
# zeichengleich (Skizze CO §8.4).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/vine_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle als Modul vine_fuzz:
#   50 % a…  copula_vine_fit auf zufälligen Daten (d 2 bis 7, n 25 bis 500, Bindungen, Faktor- und t-Abhängigkeit,
#            negative Abhängigkeit) mit zufälliger Struktur, Kürzung, Kriterium, Test, Familienliste und Reihenfolge
#   35 % s…  scenario_copula (neuer Weg) mit zufälliger Stress-Menge (0 bis 3 Reihen, Bänder auch am Rand) und
#            Ziehreihenfolge im Kern
#   15 % o…  Ziehreihenfolgen (sl_vine_order) für alle Teilmengen bis zu vier Stress-Reihen einer angepassten Vine
# Eigenschaften (billig, im Generator gezählt, Zeile "eigenschaften"): Log-Likelihood = Summe der Kanten, Matrix passt
# zur Kantenliste (je Spalte die Kanten der Bäume), Kürzung K: alle Paare ab Baum K + 1 independence, C-Vine Stern,
# D-Vine Pfad, Szenarien in den Bändern und endlich, Stress-Reihe mit dem schmalsten Band vorn in der Ziehreihenfolge.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): mit dem aktuellen R als Orakel, Python und Julia mit
# vergleich.py/vergleich.jl.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261127)
ref_bereich("vine_fuzz", alle = TRUE); ref_init("vine_fuzz")

num <- function(v) sprintf("%.17g", v)
q3 <- function(x) list(r = sprintf("c(%s)", paste0("'", x, "'", collapse = ", ")), py = sprintf("[%s]", paste0("'", x, "'", collapse = ", ")),
                       jl = sprintf("[%s]", paste0("\"", x, "\"", collapse = ", ")))
asym <- c("clayton", "gumbel", "joe", "galambos", "tawn1", "tawn2")
daten <- function(d, n) {
  f <- rnorm(n); g <- rt(n, 3)
  X <- sapply(seq_len(d), function(j) {
    a <- runif(1, -1, 1); b <- runif(1, 0, 0.8)
    switch(pick(1:4), a * f + rnorm(n), a * f + b * g + rt(n, 5), exp(a * f) + rnorm(n, 0, 0.5), -abs(a) * g + rnorm(n))
  })
  if (coin(0.25)) { j <- pick(seq_len(d)); X[, j] <- round(X[, j], 1) }
  X <- matrix(X, n, d); colnames(X) <- paste0("v", seq_len(d)); as.data.frame(X)
}
fam_liste <- function() {
  if (coin(0.25)) return(NULL)
  if (coin(0.1)) return("all")
  b <- unique(vapply(seq_len(pick(1:3)), function(i) pick(c("gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2")), ""))
  vapply(b, function(x) if (x %in% asym && coin(0.3)) paste0(x, "_", pick(c("0", "90", "180", "270"))) else x, "", USE.NAMES = FALSE)
}
# Argumente als Code (R, Python, Julia)
arg <- function(nm, val) {
  if (is.null(val)) return(NULL)
  if (is.character(val)) { q <- q3(val); if (length(val) == 1 && !nm %in% c("families", "order")) q <- list(r = sprintf("'%s'", val), py = sprintf("'%s'", val), jl = sprintf("\"%s\"", val)); return(list(nm, q$r, q$py, q$jl)) }
  list(nm, num(val), num(val), num(val))
}
fmt_args <- function(L) {
  L <- Filter(Negate(is.null), L)
  if (!length(L)) return(list(r = "", py = "", jl = ""))
  list(r = paste0(", ", paste(vapply(L, function(a) sprintf("%s = %s", a[[1]], a[[2]]), ""), collapse = ", ")),
       py = paste0(", ", paste(vapply(L, function(a) sprintf("%s=%s", a[[1]], a[[3]]), ""), collapse = ", ")),
       jl = paste0("; ", paste(vapply(L, function(a) sprintf("%s = %s", a[[1]], a[[4]]), ""), collapse = ", ")))
}
stress_code <- function(s) {
  if (!length(s)) return(NULL)
  list("stress", sprintf("list(%s)", paste(sprintf("%s = c(%s, %s)", names(s), num(vapply(s, `[`, 0, 1)), num(vapply(s, `[`, 0, 2))), collapse = ", ")),
       sprintf("{%s}", paste(sprintf("'%s': [%s, %s]", names(s), num(vapply(s, `[`, 0, 1)), num(vapply(s, `[`, 0, 2))), collapse = ", ")),
       sprintf("[%s]", paste(sprintf("\"%s\" => [%s, %s]", names(s), num(vapply(s, `[`, 0, 1)), num(vapply(s, `[`, 0, 2))), collapse = ", ")))
}
band <- function() { w <- pick(c(0.02, 0.1, 0.3, 0.6)); a <- if (coin(0.3)) pick(c(0, 1 - w)) else runif(1, 0, 1 - w); c(a, a + w) }
PY <- "import io, contextlib\nimport simlev\nfrom simlev import _pz_abh as V\n"
wrap <- function(id, r, py, jl, inputs) {
  fuzz_case(id,
    r = sprintf("m <- character(0)\nr <- withCallingHandlers(tryCatch(%s, error = function(e) paste('FEHLER:', conditionMessage(e))), message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\nlist(r, m)", r),
    py = sprintf("%sbuf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    try:\n        r = %s\n    except Exception as e:\n        r = 'FEHLER: ' + str(e)\nresult = [r, buf.getvalue().splitlines()]", PY, py),
    jl = sprintf("VN = SL.Vine\nm = mktemp() do path, io\n    global r = redirect_stderr(io) do\n        try\n            %s\n        catch e\n            \"FEHLER: \" * (e isa ErrorException ? e.msg : sprint(showerror, e))\n        end\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = Any[r, m]", jl),
    inputs = inputs)
}
# Aufruf für die Eigenschaftsprüfung ohne Meldungen; der Hinweis "experimentell" (einmal je Sitzung) bleibt für den
# Fall selbst offen, sonst fehlte er im Bezug von R, während Python und Julia ihn zeigen
ohne_hinweis <- function(expr) {
  st <- SimLev:::.sl_state; alt <- st$experimentell; on.exit(st$experimentell <- alt)
  suppressMessages(expr)
}
# Eigenschaften einer Anpassung (R)
eig <- function(v, trunc, structure) {
  ok <- isTRUE(all.equal(v$loglik, sum(v$pairs$loglik), tolerance = 0))
  M <- v$matrix; d <- nrow(M)
  for (i in seq_len(d - 1)) for (k in (i + 1):d) {
    tr <- d - k + 1; a <- v$assets[M[i, i]]; b <- v$assets[M[k, i]]
    g <- if (k < d) sort(v$assets[M[(k + 1):d, i]]) else character(0)
    r <- v$pairs[v$pairs$tree == tr & ((v$pairs$var1 == a & v$pairs$var2 == b) | (v$pairs$var1 == b & v$pairs$var2 == a)), ]
    if (nrow(r) != 1 || !identical(sort(strsplit(r$given, ", ")[[1]]), g) && !(r$given == "" && !length(g))) ok <- FALSE
  }
  if (!is.null(trunc) && any(v$pairs$family[v$pairs$tree > trunc] != "independence")) ok <- FALSE
  t1 <- v$pairs[v$pairs$tree == 1, ]; deg <- table(c(t1$var1, t1$var2))
  if (structure == "cvine" && d > 2 && max(deg) != d - 1) ok <- FALSE
  if (structure == "dvine" && max(deg) > 2) ok <- FALSE
  ok
}
ne_ok <- 0; ne <- 0
for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("a", "a", "a", "a", "a", "a", "a", "a", "a", "a", "s", "s", "s", "s", "s", "s", "s", "o", "o", "o")[kk %% 20 + 1]
  id <- sprintf("%s%05d", art, kk)
  d <- pick(c(2, 3, 3, 4, 4, 5, 6, 7)); n <- pick(c(25, 60, 150, 300, 500)); x <- daten(d, n)
  structure <- pick(c("rvine", "rvine", "cvine", "dvine")); trunc <- if (d > 2 && coin(0.3)) pick(seq_len(d - 1)) else NULL
  crit <- if (coin(0.3)) "bic" else NULL; lev <- if (coin(0.25)) pick(c(0.01, 0.05, 0.2)) else NULL
  fl <- fam_liste(); ord <- if (structure != "rvine" && coin(0.4)) sample(names(x)) else NULL
  base <- list(arg("families", fl), arg("structure", if (structure == "rvine" && coin(0.5)) NULL else structure),
               arg("truncation", trunc), arg("criterion", crit), arg("independence", lev))
  if (art == "a") {
    a <- fmt_args(c(base, list(arg("order", ord))))
    v <- tryCatch(ohne_hinweis(eval(parse(text = sprintf("copula_vine_fit(x%s)", a$r)))), error = function(e) NULL)
    if (!is.null(v)) { ne <- ne + 1; if (eig(v, trunc, structure)) ne_ok <- ne_ok + 1 else cat("eigenschaft:", id, "\n") }
    wrap(id, sprintf("copula_vine_fit(x%s)", a$r), sprintf("simlev.copula_vine_fit(x%s)", a$py), sprintf("SL.copula_vine_fit(x%s)", a$jl), list(x = x))
  } else if (art == "s") {
    ns <- if (d == 2) pick(0:1) else pick(0:3)
    s <- if (ns) setNames(lapply(seq_len(ns), function(i) band()), sample(names(x), ns)) else NULL
    a <- fmt_args(c(list(arg("n", pick(c(50, 120, 300))), arg("seed", pick(1:1000)), stress_code(s)), base,
                    if (is.null(fl) && is.null(base[[2]])) list(arg("families", "all")) else NULL))
    sc <- tryCatch(ohne_hinweis(eval(parse(text = sprintf("scenario_copula(x, %s%s)", q3(names(x))$r, a$r)))), error = function(e) NULL)
    if (!is.null(sc)) {
      ne <- ne + 1; okk <- all(is.finite(as.matrix(sc$scenarios)))
      # Toleranz: größte Sprunghöhe der ecdf (bei Bindungen mehr als 1/n; ohne Bindungen 1/n wie bisher)
      for (k in names(s)) { q <- stats::ecdf(x[[k]]); u <- q(sc$scenarios[[k]]); tol <- max(tabulate(match(x[[k]], unique(x[[k]])))) / n
        okk <- okk && all(u >= s[[k]][1] - tol - 1e-12 & u <= s[[k]][2] + tol + 1e-12) }
      if (okk) ne_ok <- ne_ok + 1 else cat("eigenschaft:", id, "\n")
    }
    wrap(id, sprintf("scenario_copula(x, %s%s)", q3(names(x))$r, a$r), sprintf("simlev.scenario_copula(x, %s%s)", q3(names(x))$py, a$py),
         sprintf("SL.scenario_copula(x, %s%s)", q3(names(x))$jl, a$jl), list(x = x))
  } else {
    a <- fmt_args(c(list(arg("families", c("gaussian", "frank"))), base[-1]))
    sets <- unlist(lapply(1:min(4, d), function(m) combn(names(x), m, simplify = FALSE)), recursive = FALSE)
    if (length(sets) > 20) sets <- sets[sort(sample.int(length(sets), 20))]
    bands <- lapply(sets, function(st) setNames(lapply(st, function(i) band()), st))
    lr <- paste(vapply(bands, function(s) stress_code(s)[[2]], ""), collapse = ", ")
    lp <- paste(vapply(bands, function(s) stress_code(s)[[3]], ""), collapse = ", ")
    lj <- paste(vapply(bands, function(s) stress_code(s)[[4]], ""), collapse = ", ")
    v <- tryCatch(ohne_hinweis(eval(parse(text = sprintf("copula_vine_fit(x%s)", a$r)))), error = function(e) NULL)
    if (!is.null(v)) {
      ne <- ne + 1; okk <- TRUE
      for (s in bands) { o <- SimLev:::.vine_order_core(v, s); w <- vapply(s, function(b) b[2] - b[1], 0)
        if (o[1] != names(s)[which.min(w)]) okk <- FALSE }
      if (okk) ne_ok <- ne_ok + 1 else cat("eigenschaft:", id, "\n")
    }
    wrap(id, sprintf("{ v <- copula_vine_fit(x%s); lapply(list(%s), function(s) SimLev:::.vine_order_core(v, s)) }", a$r, lr),
         sprintf("(lambda v: [V._vine_order_core(v, s) for s in [%s]])(simlev.copula_vine_fit(x%s))", lp, a$py),
         sprintf("(v -> Any[VN._vine_order_core(v, s) for s in Any[%s]])(SL.copula_vine_fit(x%s))", lj, a$jl), list(x = x))
  }
}
cat(sprintf("eigenschaften: %d von %d Fällen erfüllt\n", ne_ok, ne))
if (ne_ok < ne) stop(sprintf("vine_fuzz: %d Fälle verletzen eine Eigenschaft (Zeilen eigenschaft: oben)", ne - ne_ok))
ref_done(); ref_schreiben()

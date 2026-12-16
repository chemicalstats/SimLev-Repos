# tests/werkzeuge/gleichlauf/tac_fuzz.R – Fuzz der Taktik (seit 1.7.0 im gemeinsamen Kern core/slc_tak_tac.cpp: Gewichte,
# Regelauswahl, Rotation, Risiko des Portfolios, Exposure der Ziel- und der bedingten Volatilität, Mischung, Glidepath,
# Gewichte und Termine von tactical_simulation; bis 1.6.6 je Sprache eine Fassung).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/tac_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul tac_fuzz:
#   w  .as_weights direkt (NA, NaN, ±Inf, negativ, -0, Zeilensumme 0, eine Spalte),
#   u  tactical_rules (Bedingungen 0/1 mit NA, Text mit Sammelfunktion, Funktion),
#   r  tactical_rotation gleich gewichtet (top, safe auch in assets, absolute, canary, breadth, lookbacks, type, every,
#      späte Starts, konstante Kurse = Gleichstand, ohne Termin),
#   t  tactical_target_volatility mit allen Optionen und .risk_vol direkt (Gewichte als Vektor mit Anteil von safe, aus
#      einem Glidepath mit Zeilensumme 0 im Risikoteil, mit einer NaN-Zelle; ohne Gewichte nur mit safe: dort meldet Julia
#      schon in 1.6.6 einen anderen Text),
#   c  tactical_conditional_volatility (lower, target, min_history, scaling, every; ohne Termin),
#   g  tactical_glidepath (Datumsvektor, start = end, Ende vor den Daten, eine Anlage) und tactical_blend (1-3 Tabellen),
#   s  tactical_simulation (lag 0-5, Attribut filled ganz/teils/ohne, kürzere und später beginnende Gewichte, rebalance,
#      tolerance, Sparplan); ohne NA in filled (dort wichen die Sprachen schon in 1.6.6 ab).
# Kalendertage mit Wochenend-Vorwert oder Werktage, Jahre 1960 bis 2060. Warnungen, Hinweise und Fehler mit ihren
# Aufrufen (r_calls, r_conds) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261148)
ref_bereich("tac_fuzz", alle = TRUE); ref_init("tac_fuzz")

PY <- "import simlev\nfrom namensraum import namensraum\nT = namensraum('_tak_tactical', '_pz_tak')\n"
JL <- "T = SL.Tactical\n"
num <- function(x) format(x, digits = 17)
`%||%` <- function(a, b) if (is.null(a)) b else a
vek <- function(x) structure(x, class = "vek")   # Zahlenvektor auch mit einem Element als Vektor schreiben
qr <- function(x) sprintf("c(%s)", paste0("'", x, "'", collapse = ", "))
qp <- function(x) sprintf("[%s]", paste0("'", x, "'", collapse = ", "))
qj <- function(x) sprintf("[%s]", paste0("\"", x, "\"", collapse = ", "))

# R-Wert als Text je Sprache (Zahl, Zahlenvektor, Text, Textvektor, logisch, NULL)
v3 <- function(v) {
  if (is.null(v)) return(list(r = "NULL", py = "None", jl = "nothing"))
  if (is.logical(v)) return(list(r = if (v) "TRUE" else "FALSE", py = if (v) "True" else "False", jl = if (v) "true" else "false"))
  if (is.character(v)) {
    if (length(v) == 1L) return(list(r = sprintf("'%s'", v), py = sprintf("'%s'", v), jl = sprintf("\"%s\"", v)))
    return(list(r = qr(v), py = qp(v), jl = qj(v)))
  }
  s <- vapply(unclass(v), num, "")
  if (length(v) == 1L && !inherits(v, "vek")) list(r = s, py = s, jl = s)
  else list(r = sprintf("c(%s)", paste(s, collapse = ", ")), py = sprintf("[%s]", paste(s, collapse = ", ")),
            jl = sprintf("[%s]", paste(s, collapse = ", ")))
}
# benannte Argumentliste (Python lambda_, Julia end_)
kw3 <- function(a) {
  if (!length(a)) return(list(r = "", py = "", jl = ""))
  nm <- names(a); vs <- lapply(a, v3)
  pyn <- ifelse(nm == "lambda", "lambda_", nm); jln <- ifelse(nm == "end", "end_", nm)
  g <- function(k) vapply(vs, function(z) z[[k]], "")
  list(r = paste0(", ", paste(sprintf("%s = %s", nm, g("r")), collapse = ", ")),
       py = paste0(", ", paste(sprintf("%s=%s", pyn, g("py")), collapse = ", ")),
       jl = paste0("; ", paste(sprintf("%s = %s", jln, g("jl")), collapse = ", ")))
}
# benannter Gewichtsvektor
w3 <- function(x) {
  s <- vapply(x, num, "")
  list(r = sprintf("c(%s)", paste(sprintf("%s = %s", names(x), s), collapse = ", ")),
       py = sprintf("{%s}", paste(sprintf("'%s': %s", names(x), s), collapse = ", ")),
       jl = sprintf("SL.named(%s)", paste(sprintf("\"%s\" => %s", names(x), s), collapse = ", ")))
}

# Kurse > 0 (NA, NaN, führende NA, konstante Abschnitte, ganz konstant)
kurse <- function(n) {
  x <- round(runif(1, 5, 300) * cumprod(1 + rnorm(n, 2e-4, pick(c(1e-6, 0.004, 0.012, 0.03)))), pick(c(2, 4, 8)))
  if (coin(0.15) && n > 2) { a <- sample.int(n, 1); b <- min(n, a + sample.int(40, 1)); x[a:b] <- x[a] }
  if (coin(0.04)) x[] <- x[1]
  if (n > 3 && coin(0.4)) {
    if (coin(0.4)) x[sample.int(n, max(1, n %/% 20))] <- NA
    if (coin(0.25)) x[seq_len(sample.int(n %/% 2 + 1, 1))] <- NA
    if (coin(0.08)) x[sample.int(n, 1)] <- NaN
  }
  x
}
tage <- function(n) {
  z0 <- as.numeric(as.Date("1960-01-04")) + sample(0:36000, 1)
  if (coin(0.6)) return(z0 + seq_len(n) - 1)
  z <- z0 + seq_len(2 * n + 10) - 1
  z[(z + 4) %% 7 >= 1 & (z + 4) %% 7 <= 5][seq_len(n)]
}
# Tabelle mit den Spalten nm; am Wochenende der Vorwert; Attribut filled für einen Teil der Spalten oder NULL
tabelle <- function(n, nm, gen = function(a) kurse(n), na_fl = FALSE) {
  z <- tage(n)
  d <- data.frame(date = as.Date(z, origin = "1970-01-01"))
  w <- (z + 4) %% 7; wied <- w == 0 | w == 6
  for (a in nm) { x <- gen(a); for (i in which(wied)) if (i > 1) x[i] <- x[i - 1]; d[[a]] <- x }
  fl <- NULL
  if (coin(0.5)) {
    wahl <- nm[runif(length(nm)) < 0.7]; if (!length(wahl)) wahl <- nm[1]
    fl <- vapply(wahl, function(a) if (coin(0.8)) wied else runif(n) < 0.2, logical(n))
    fl <- matrix(fl, n, length(wahl), dimnames = list(NULL, wahl))
  }
  list(d = d, fl = fl)
}
attr_r <- function(t) if (is.null(t$fl)) "" else "attr(d, 'filled') <- as.matrix(fl); "
attr_py <- function(t) if (is.null(t$fl)) "" else "d.attrs['filled'] = fl\n"
attr_jl <- function(t) if (is.null(t$fl)) "" else "SL.attrs(d)[\"filled\"] = fl\n"
eing <- function(t) if (is.null(t$fl)) list(d = t$d) else list(d = t$d, fl = as.data.frame(t$fl))
cash <- function(n) 100 * cumprod(rep(1 + runif(1, 0, 3e-4), n))
gen_mit_cash <- function(n) function(a) if (a == "CASH") cash(n) else kurse(n)
# Ergebnis einer Gewichtsfunktion mit Attributen
erg <- function(at) list(
  r = sprintf("list(w%s)", paste0(", attr(w, '", at, "')", collapse = "")),
  py = sprintf("result = [w%s]", paste0(", w.attrs.get('", at, "')", collapse = "")),
  jl = sprintf("result = Any[w%s]", paste0(", get(SL.attrs(w), \"", at, "\", nothing)", collapse = "")))
fall <- function(id, t, r, py, jl, inp = eing(t))
  fuzz_case(id, r = paste0(attr_r(t), r), py = paste0(PY, attr_py(t), py), jl = paste0(JL, attr_jl(t), jl),
            inputs = inp, conds = TRUE)
# Gewichte als Aufruf je Sprache: benannter Vektor, Glidepath (Risikoteil anfangs 0 möglich), mit NaN-Zelle
gewichte <- function(n, risky) {
  art <- pick(c("v", "v", "g", "g", "nan"))
  if (art == "v") {
    x <- round(runif(length(risky), 0.05, 1), 3); names(x) <- risky
    if (coin(0.3)) x <- c(x, CASH = round(runif(1, 0.1, 0.6), 3))
    w <- w3(x); return(list(r = sprintf("w <- %s; ", w$r), py = sprintf("w = %s\n", w$py), jl = sprintf("w = %s\n", w$jl)))
  }
  von <- if (coin(0.4)) c(CASH = 1) else { x <- round(runif(length(risky), 0, 1), 2); names(x) <- risky; x }
  bis <- { x <- round(runif(length(risky), 0.1, 1), 2); names(x) <- risky; x }
  ev <- pick(c("month", "quarter", "year"))
  f <- w3(von); t <- w3(bis)
  s <- list(r = sprintf("w <- tactical_glidepath(d, %s, %s, every = '%s'); ", f$r, t$r, ev),
            py = sprintf("w = T.tactical_glidepath(d, %s, %s, every='%s')\n", f$py, t$py, ev),
            jl = sprintf("w = T.tactical_glidepath(d, %s, %s; every = \"%s\")\n", f$jl, t$jl, ev))
  if (art == "nan") {
    k <- sample.int(n, 1); a <- pick(risky)
    s$r <- paste0(s$r, sprintf("w$%s[%d] <- NaN; ", a, k))
    s$py <- paste0(s$py, sprintf("w.loc[%d, '%s'] = np.nan\n", k - 1L, a))
    s$jl <- paste0(s$jl, sprintf("w[\"%s\"][%d] = NaN\n", a, k))
  }
  s
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  typ <- pick(c("w", "u", "u", "r", "r", "r", "t", "t", "t", "t", "c", "c", "c", "g", "g", "s", "s", "s", "s"))
  if (typ == "w") {
    nr <- pick(c(1, 2, 5, 12)); nc <- pick(c(1, 2, 3))
    W <- matrix(round(runif(nr * nc, -0.2, 1), 3), nr)
    if (coin(0.6)) W[sample.int(nr * nc, 1)] <- pick(list(NA, NaN, Inf, -Inf, -0, -1))
    if (coin(0.15)) W[sample.int(nr, 1), ] <- 0
    d <- data.frame(date = as.Date(tage(nr), origin = "1970-01-01")); cn <- c("A", "B", "C")[seq_len(nc)]
    fuzz_case(sprintf("w%05d", kk),
      r = sprintf("SimLev:::.as_weights(d$date, matrix(wv, %d, dimnames = list(NULL, %s)))", nr, qr(cn)),
      py = paste0(PY, sprintf("import numpy as np, pandas as pd\nresult = T._as_weights(d['date'], pd.DataFrame(np.asarray(wv, dtype=float).reshape(%d, -1, order='F'), columns=%s))", nr, qp(cn))),
      jl = paste0(JL, sprintf("result = T._as_weights(d.date, SL.NamedMat(reshape(Float64.(vcat(wv)), %d, :); colnames = %s))", nr, qj(cn))),
      inputs = list(d = d, wv = as.vector(W)), conds = TRUE)
  } else if (typ == "u") {
    n <- pick(c(5, 40, 300)); t <- tabelle(n, c("A", "B", "CASH"), gen_mit_cash(n))
    t$d$z <- round(rnorm(n), 2)
    if (coin(0.2)) t$d$z[sample.int(n, max(1, n %/% 10))] <- NA
    nreg <- pick(0:3)
    texte <- c("A > mean(A)", "z > 0", "z > 0 & B > median(B)", "B > cummax(B) * 0.97", "A > 100")
    reg <- lapply(seq_len(nreg), function(j) {
      wt <- if (coin(0.5)) c(CASH = 1) else { x <- round(runif(2, 0, 1), 2); names(x) <- c("A", "B"); x }
      art <- pick(c("v", "t", "t", "f"))
      list(art = art, w = w3(wt), txt = pick(texte), v = { v <- as.numeric(runif(n) < 0.4); if (coin(0.3)) v[sample.int(n, 1)] <- NA; v })
    })
    inp <- eing(t)
    rr <- character(0); rp <- character(0); rj <- character(0)
    for (j in seq_along(reg)) {
      g <- reg[[j]]; vn <- sprintf("v%d", j)
      if (g$art == "v") { inp[[vn]] <- g$v; cr <- vn; cp <- sprintf("np.asarray(%s, dtype=float)", vn); cj <- sprintf("Float64.(%s)", vn) }
      else if (g$art == "t") { cr <- sprintf("'%s'", g$txt); cp <- cr; cj <- sprintf("\"%s\"", g$txt) }
      else { cr <- "function(x) x$z > 0"; cp <- "lambda x: np.asarray(x['z'], dtype=float) > 0"; cj <- "x -> x[\"z\"] .> 0" }
      rr <- c(rr, sprintf("list(when = %s, weights = %s)", cr, g$w$r))
      rp <- c(rp, sprintf("{'when': %s, 'weights': %s}", cp, g$w$py))
      rj <- c(rj, sprintf("SL.RList(\"when\" => %s, \"weights\" => %s)", cj, g$w$jl))
    }
    def <- w3(if (coin(0.5)) c(A = 1) else c(A = 0.5, CASH = 0.5))
    pre_r <- ""; pre_p <- "import numpy as np\n"; pre_j <- ""
    e <- erg("regime")
    fall(sprintf("u%05d", kk), t,
      r = sprintf("%sw <- tactical_rules(d, list(%s), default = %s); %s", pre_r, paste(rr, collapse = ", "), def$r, e$r),
      py = sprintf("%sw = T.tactical_rules(d, [%s], %s)\n%s", pre_p, paste(rp, collapse = ", "), def$py, e$py),
      jl = sprintf("%sw = T.tactical_rules(d, Any[%s], %s)\n%s", pre_j, paste(rj, collapse = ", "), def$jl, e$jl), inp = inp)
  } else if (typ == "r") {
    n <- pick(c(40, 200, 500, 900)); na <- pick(2:4); nm <- c("A", "B", "C", "E")[seq_len(na)]
    t <- tabelle(n, c(nm, "G", "CASH"), gen_mit_cash(n))
    if (coin(0.15)) for (a in nm[-1]) t$d[[a]] <- t$d[[nm[1]]]           # Gleichstand der Scores
    safe <- if (coin(0.85)) pick(list("CASH", c("CASH", "G"), c("G", nm[1])))
    absolute <- !is.null(safe) && coin(0.6)
    canary <- if (!is.null(safe) && coin(0.4)) pick(list("G", nm[1], c("G", nm[na])))
    a <- list(top = pick(seq_len(na)), safe = safe, absolute = absolute, canary = canary)
    if (!is.null(canary) && coin(0.5)) a$breadth <- pick(1:3)
    if (coin(0.6)) a$lookbacks <- vek(pick(list(c(1, 3), c(1, 3, 6, 12), 2, 12)))
    if (coin(0.4)) a$type <- pick(c("average", "13612w"))
    if (coin(0.6)) a$every <- pick(c("month", "week", "quarter"))
    if (is.null(a$safe)) a$safe <- NULL
    k <- kw3(a[!vapply(a, is.null, TRUE)]); e <- erg("decision_rows")
    fall(sprintf("r%05d", kk), t,
      r = sprintf("w <- tactical_rotation(d, %s%s); %s", qr(nm), k$r, e$r),
      py = sprintf("w = T.tactical_rotation(d, %s%s)\n%s", qp(nm), k$py, e$py),
      jl = sprintf("w = T.tactical_rotation(d, %s%s)\n%s", qj(nm), k$jl, e$jl))
  } else if (typ == "t") {
    n <- pick(c(30, 150, 400, 900)); risky <- c("A", "B")[seq_len(pick(1:2))]
    t <- tabelle(n, c(risky, "CASH"), gen_mit_cash(n))
    gw <- gewichte(n, risky)
    a <- list()
    if (coin(0.5)) a$window <- pick(c(2, 5, 21, 63, 120))
    if (coin(0.3)) a$target <- pick(c(0.5, 5, 10, 20))
    if (coin(0.3)) a$max_exposure <- pick(c(0.5, 1))
    if (coin(0.4)) a$every <- pick(c("month", "week", "day", "quarter"))
    if (coin(0.3)) a$ppy <- pick(list(252, 365.25, "rolling"))
    if (coin(0.4)) a$risk <- pick(c("sd", "downside", "es", "var", "lpm"))
    if (coin(0.3)) a$estimator <- pick(c("window", "ewma"))
    if (coin(0.15)) a$alpha <- pick(c(0.01, 0.1))
    if (identical(a$risk, "lpm") && coin(0.6)) a$lpm_order <- pick(c(1, 2, 3, 1.5))
    if (identical(a$estimator, "ewma") && coin(0.5)) a$lambda <- pick(c(0.8, 0.97))
    if (coin(0.25)) a$exponent <- pick(c(0.5, 2, 1.7, 0))
    if (coin(0.2)) a$min_exposure <- pick(c(0.1, 0.4))
    if (coin(0.2)) a$risk_floor <- pick(c(0.5, 0.75))
    if (coin(0.2)) a$reference <- pick(c("fixed", "median"))
    if (coin(0.2)) { a$cushion <- pick(c(10, 30)); if (coin(0.5)) a$cushion_window <- pick(c(5, 60)) }
    if (!is.null(a$min_exposure) && !is.null(a$max_exposure) && a$min_exposure > a$max_exposure) a$min_exposure <- NULL
    k <- kw3(a)
    if (coin(0.25)) {   # .risk_vol direkt
      win <- a$window %||% 63; pp <- v3(if (is.null(a$ppy) || identical(a$ppy, "rolling")) NULL else a$ppy)
      fall(sprintf("v%05d", kk), t,
        r = sprintf("%srv <- SimLev:::.risk_vol(d, w, 'CASH', %d, %s); list(rv$vol, rv$vol_move, rv$ppy, rv$rs, rv$pr, sum(rv$move, na.rm = TRUE))", gw$r, win, pp$r),
        py = sprintf("import numpy as np\n%srv = T._risk_vol(d, w, 'CASH', %d, %s)\nresult = [rv['vol'], rv['vol_move'], rv['ppy'], rv['rs'], rv['pr'], int(np.sum(rv['move']))]", gw$py, win, pp$py),
        jl = sprintf("%srv = T._risk_vol(d, w, \"CASH\", %d, %s)\nresult = Any[rv.vol, rv.vol_move, rv.ppy, rv.rs, rv.pr, count(isequal(true), rv.move)]", gw$jl, win, pp$jl))
    } else {
      e <- erg(c("exposure", "volatility", "reference", "cushion"))
      fall(sprintf("t%05d", kk), t,
        r = sprintf("%sw <- tactical_target_volatility(d, w, safe = 'CASH'%s); %s", gw$r, k$r, e$r),
        py = sprintf("import numpy as np\n%sw = T.tactical_target_volatility(d, w, 'CASH'%s)\n%s", gw$py, k$py, e$py),
        jl = sprintf("%sw = T.tactical_target_volatility(d, w, \"CASH\"%s)\n%s", gw$jl, k$jl, e$jl))
    }
  } else if (typ == "c") {
    n <- pick(c(60, 400, 900, 1500)); risky <- c("A", "B")[seq_len(pick(1:2))]
    t <- tabelle(n, c(risky, "CASH"), gen_mit_cash(n))
    gw <- gewichte(n, risky)
    a <- list()
    base <- pick(c(1, 0.8, 0.5)); a$base <- base
    if (coin(0.4)) a$upper <- pick(c(0.6, 0.9))
    lw <- pick(list(0.2, 0.1, NULL)); a["lower"] <- list(lw)
    if (coin(0.3)) a$target <- pick(c(5, 10, 0.5))
    if (coin(0.4)) a$window <- pick(c(5, 21, 63))
    a$min_history <- pick(c(0, 0.25, 0.5, 1, 3, 10))
    if (coin(0.3)) a$min_exposure <- pick(c(0, 0.2))
    if (!is.null(a$min_exposure) && a$min_exposure > base) a$min_exposure <- NULL
    if (coin(0.3)) {
      a$scaling <- "fixed"; a$high_exposure <- round(base * pick(c(0.3, 0.7)), 2)
      if (!is.null(lw)) a$low_exposure <- min(1, round(base + 0.1, 2))
    }
    if (coin(0.4)) a$every <- pick(c("month", "week", "day", "quarter"))
    if (coin(0.2)) a$ppy <- pick(c(252, 365.25))
    k <- kw3(a[!vapply(a, is.null, TRUE) | names(a) == "lower"])
    e <- erg(c("exposure", "volatility", "state", "thresholds"))
    fall(sprintf("c%05d", kk), t,
      r = sprintf("%sw <- tactical_conditional_volatility(d, w, safe = 'CASH'%s); %s", gw$r, k$r, e$r),
      py = sprintf("import numpy as np\n%sw = T.tactical_conditional_volatility(d, w, 'CASH'%s)\n%s", gw$py, k$py, e$py),
      jl = sprintf("%sw = T.tactical_conditional_volatility(d, w, \"CASH\"%s)\n%s", gw$jl, k$jl, e$jl))
  } else if (typ == "g") {
    n <- pick(c(1, 3, 40, 400, 1200)); t <- tabelle(n, c("A", "B", "C", "CASH"), gen_mit_cash(n)); t$fl <- NULL
    if (coin(0.6)) {
      von <- pick(list(c(A = 0.9, B = 0.1), c(A = 1), c(CASH = 1), c(A = 0.3, C = 0.7)))
      bis <- pick(list(c(A = 0.4, B = 0.6), c(A = 1), c(B = 0.5, CASH = 0.5)))
      a <- list()
      if (coin(0.6)) a$every <- pick(c("year", "quarter", "month"))
      if (coin(0.4)) a$start <- format(t$d$date[1] + pick(c(-30, 0, 100, 400)))
      if (coin(0.4)) a$end <- if (!is.null(a$start) && coin(0.2)) a$start else format(t$d$date[n] + pick(c(-200, 0, 50, -10000)))
      f <- w3(von); g <- w3(bis); k <- kw3(a)
      alsvek <- coin(0.3)
      dr <- if (alsvek) "d$date" else "d"; dp <- if (alsvek) "d['date']" else "d"; dj <- if (alsvek) "d.date" else "d"
      fall(sprintf("g%05d", kk), t,
        r = sprintf("tactical_glidepath(%s, %s, %s%s)", dr, f$r, g$r, k$r),
        py = sprintf("result = T.tactical_glidepath(%s, %s, %s%s)", dp, f$py, g$py, k$py),
        jl = sprintf("result = T.tactical_glidepath(%s, %s, %s%s)", dj, f$jl, g$jl, k$jl))
    } else {
      m <- pick(1:3)
      teile <- lapply(seq_len(m), function(j) {
        x <- pick(list(c(A = 0.6, B = 0.4), c(C = 1), c(A = 0.2, CASH = 0.8), c(B = 1, C = 1)))
        y <- pick(list(c(A = 0.4, B = 0.6), c(CASH = 1), c(C = 0.5, A = 0.5)))
        list(f = w3(x), t = w3(y), ev = pick(c("year", "quarter", "month")))
      })
      sh <- if (coin(0.6)) round(runif(m, 0, 1), 2)
      if (!is.null(sh) && coin(0.1)) sh[1] <- 0
      g <- function(k, fmt) paste(vapply(teile, function(z) sprintf(fmt, z$f[[k]], z$t[[k]], z$ev), ""), collapse = ", ")
      shs <- v3(sh)
      fall(sprintf("b%05d", kk), t,
        r = sprintf("tactical_blend(%s%s)", g("r", "tactical_glidepath(d, %s, %s, every = '%s')"),
                    if (is.null(sh)) "" else sprintf(", shares = %s", if (m == 1) sprintf("c(%s)", shs$r) else shs$r)),
        py = sprintf("result = T.tactical_blend(%s%s)", g("py", "T.tactical_glidepath(d, %s, %s, every='%s')"),
                     if (is.null(sh)) "" else sprintf(", shares=%s", if (m == 1) sprintf("[%s]", shs$py) else shs$py)),
        jl = sprintf("result = T.tactical_blend(%s%s)", g("jl", "T.tactical_glidepath(d, %s, %s; every = \"%s\")"),
                     if (is.null(sh)) "" else sprintf("; shares = %s", if (m == 1) sprintf("[%s]", shs$jl) else shs$jl)))
    }
  } else {
    n <- pick(c(20, 120, 300)); t <- tabelle(n, c("A", "B", "CASH"), function(a) if (a == "CASH") cash(n) else {
      x <- kurse(n); x[is.na(x)] <- 100; x })
    q <- pick(c("g", "g", "r", "u"))
    lo <- if (coin(0.3)) sample.int(max(1, n %/% 2), 1) else 1L
    hi <- if (coin(0.3)) max(lo, n - sample.int(max(1, n %/% 3), 1)) else n
    ds <- list(r = sprintf("d[%d:%d, ]", lo, hi), py = sprintf("d.iloc[%d:%d]", lo - 1L, hi), jl = sprintf("SL.rows(d, %d:%d)", lo, hi))
    gw <- switch(q,
      g = { ev <- pick(c("month", "quarter")); list(
        r = sprintf("w <- tactical_glidepath(%s, c(A = 0.8, B = 0.2), c(B = 0.3, CASH = 0.7), every = '%s'); ", ds$r, ev),
        py = sprintf("w = T.tactical_glidepath(%s, {'A': 0.8, 'B': 0.2}, {'B': 0.3, 'CASH': 0.7}, every='%s')\n", ds$py, ev),
        jl = sprintf("w = T.tactical_glidepath(%s, SL.named(\"A\" => 0.8, \"B\" => 0.2), SL.named(\"B\" => 0.3, \"CASH\" => 0.7); every = \"%s\")\n", ds$jl, ev)) },
      r = list(r = "w <- tactical_rotation(d, c('A', 'B'), safe = 'CASH', lookbacks = 1); ",
               py = "w = T.tactical_rotation(d, ['A', 'B'], safe='CASH', lookbacks=[1])\n",
               jl = "w = T.tactical_rotation(d, [\"A\", \"B\"]; safe = \"CASH\", lookbacks = [1])\n"),
      u = list(r = "w <- tactical_rules(d, list(list(when = 'A > B', weights = c(A = 1))), default = c(CASH = 1)); ",
               py = "w = T.tactical_rules(d, [{'when': 'A > B', 'weights': {'A': 1}}], {'CASH': 1})\n",
               jl = "w = T.tactical_rules(d, Any[SL.RList(\"when\" => \"A > B\", \"weights\" => SL.named(\"A\" => 1))], SL.named(\"CASH\" => 1))\n"))
    a <- list(lag = pick(c(0, 1, 1, 2, 5, n + 3)))
    if (coin(0.4)) a$rebalance <- pick(c("switch", "month", "quarter", "year"))
    if (coin(0.25)) { a$tolerance <- pick(c(2, 5)); if (coin(0.5)) a$tolerance_type <- pick(c("absolute", "relative")) }
    k <- kw3(a)
    dca <- coin(0.15)
    dr <- if (dca) ", dca = dca_plan(100, 1, unit = 'month')" else ""
    dp <- if (dca) ", dca=simlev.dca_plan(100, 1, unit='month')" else ""
    dj <- if (dca) "dca = SL.dca_plan(100, 1; unit = \"month\")" else ""
    kj <- if (dca) (if (nzchar(k$jl)) paste0(k$jl, ", ", dj) else paste0("; ", dj)) else k$jl
    fall(sprintf("s%05d", kk), t,
      r = sprintf("%sres <- tactical_simulation(d, w%s%s); list(res$tactical, res$worth[length(res$worth)])", gw$r, k$r, dr),
      py = sprintf("import numpy as np\n%sres = T.tactical_simulation(d, w%s%s)\nresult = [res['tactical'], np.asarray(res['worth'])[-1]]", gw$py, k$py, dp),
      jl = sprintf("%sres = T.tactical_simulation(d, w%s)\nresult = Any[res[\"tactical\"], res[\"worth\"][end]]", gw$jl, kj))
  }
}
ref_done(); ref_schreiben()

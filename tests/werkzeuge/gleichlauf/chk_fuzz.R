# tests/werkzeuge/gleichlauf/chk_fuzz.R – Fuzz der Auslöser und der Datenprüfung (seit 1.7.0 im Kern: core/slc_kon_chk.cpp, core/slc_sim_chk.cpp;
# bis 1.6.6 rechneten die Sprachen rebalance_trigger und series_check je für sich).
#
#   LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek> SIMLEV_FAELLE_DIR=<ordner> Rscript tests/werkzeuge/gleichlauf/chk_fuzz.R <n> <seed>
#
# Erzeugt <n> Fälle im Format der Referenzfälle (tests/gleichlauf/erzeugen/ref_tools.R) als Modul chk_fuzz; der erste
# Buchstabe der Kennung nennt die Art:
#   t  einfache Auslöser (abs_leverage, rel_leverage, vol_band): n 1 bis 2000, Werte mit NA/NaN/0/−0/negativ, Plateaus,
#      Abweichungen genau auf der Schwelle, führende NA, nur NA (auch logisch), Schwellen 0 bis 25;
#   c  combined: ein bis vier Teile, or/and, verschachtelt (or in or, and in or), Teile mit eigenem df, Standardwerte;
#   e  Meldungen von combined: unbekanntes Feld, fehlender Typ, combined in and, andere Zeilenzahl, fehlende Spalte, Inf,
#      leere Liste, falsche Schwelle, auch tief im Baum;
#   s  series_check: n 0 bis 3000, eine bis vier Spalten mit Spikes, Splits, stehenden Folgen (±0, ±Inf, mehr als 20),
#      Werten <= 0, NA/NaN/±Inf, Unterlauf des Quotienten; Daten mit NA, Dubletten, unsortiert, Lücken (Tag, Woche,
#      Monat); filled; jump, stale, revert gestreut (auch revert = 0); columns NULL, Auswahl, leer; Druck.
# Warnungen und Fehler mit ihren Aufrufen (r_calls) wie sim_fuzz.R.
#
# Prüfung (tests/werkzeuge/gleichlauf/run.py, Schritt 5): abgelegte Referenz (R 1.6.6, run.py --ref-erzeugen 166), R neu
# mit tests/werkzeuge/gleichlauf/sim_fuzz_cmp.py, Python und Julia mit vergleich.py/vergleich.jl gegen die Referenz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
args <- commandArgs(TRUE)
N <- as.integer(args[1]); seed0 <- as.integer(if (length(args) >= 2) args[2] else 20261138)
ref_bereich("chk_fuzz", alle = TRUE); ref_init("chk_fuzz")

num <- function(v) sprintf("%.17g", v)
PY <- "import io, contextlib\nimport numpy as np, pandas as pd\nimport simlev\nfrom simlev import _kon_data_prep as DP\n"
JL <- "const DP = SL.DataPrep\n"
TYPEN <- c("abs_leverage", "rel_leverage", "vol_band")

# Hebel- bzw. Volatilitätsspalte
spalte <- function(n) {
  x <- switch(pick(1:6),
    2 + cumsum(rnorm(n, 0, 0.05)),
    abs(0.15 + cumsum(rnorm(n, 0, 0.01))),
    round(1 + cumsum(rnorm(n, 0, 0.1)), 1),
    rep_len(c(2, 2.1, 2, 2.2, 2.1, 0, 0, 2.31, 2.1, -0, 1.9), n),
    sample(c(0, -0, 1, 1.1, -1, 2, 0.9), n, TRUE),
    round(abs(cumsum(rnorm(n, 0, 0.02))), 2))
  if (coin(0.4)) x[sample.int(n, max(1, n %/% 6))] <- pick(list(NA, NaN, 0, -0))
  if (coin(0.15)) x[seq_len(max(1, n %/% 2))] <- NA
  if (coin(0.05)) x[] <- NA
  x
}
tabelle <- function(n) {
  d <- data.frame(target_leverage = spalte(n), sigma_ewma = spalte(n), lev = spalte(n), vol = spalte(n))
  if (coin(0.2)) d$leer <- NA
  d
}
# Teil eines Auslösers als Liste von Feldern; Werte: Text, Zahl, Liste von Teilen (triggers) oder Name einer Tabelle (df)
blatt <- function() {
  ty <- pick(TYPEN); f <- list(type = ty)
  if (coin(0.7)) f$threshold <- pick(c(0, 1e-10, 1, 3, 5, 10, 25))
  if (coin(0.35)) { if (ty == "vol_band") f$vol_col <- pick(c("vol", "sigma_ewma")) else f$lev_col <- pick(c("lev", "target_leverage", "leer")) }
  f
}
baum <- function(tiefe, dfs) {
  if (tiefe <= 0 || coin(0.6)) { f <- blatt(); if (length(dfs) && coin(0.2)) f$df <- structure(pick(dfs), class = "dfname"); return(f) }
  und <- coin(0.4)
  k <- pick(1:3)
  f <- list(type = "combined", triggers = lapply(seq_len(k), function(i) if (und) blatt() else baum(tiefe - 1, dfs)))
  if (und || coin(0.3)) f$combine <- if (und) "and" else "or"
  f
}
wert <- function(v, L) {
  if (inherits(v, "dfname")) return(unclass(v))
  if (is.list(v)) return(liste(v, L))
  if (is.character(v)) return(if (L == "jl") sprintf("\"%s\"", v) else sprintf("'%s'", v))
  num(v)
}
feld <- function(f, L) {
  nm <- names(f); vs <- vapply(f, wert, "", L = L)
  switch(L, r = sprintf("list(%s)", paste(sprintf("%s = %s", nm, vs), collapse = ", ")),
         py = sprintf("{%s}", paste(sprintf("'%s': %s", nm, vs), collapse = ", ")),
         jl = sprintf("Dict{String,Any}(%s)", paste(sprintf("\"%s\" => %s", nm, vs), collapse = ", ")))
}
liste <- function(x, L) {
  e <- vapply(x, feld, "", L = L)
  switch(L, r = sprintf("list(%s)", paste(e, collapse = ", ")), py = sprintf("[%s]", paste(e, collapse = ", ")),
         jl = sprintf("Any[%s]", paste(e, collapse = ", ")))
}
# Aufruf rebalance_trigger(d, ...) in drei Schreibweisen; a: benannte Argumente (Werte wie in feld)
aufruf <- function(a) {
  r <- paste(c("d", sprintf("%s = %s", names(a), vapply(a, wert, "", L = "r"))), collapse = ", ")
  py <- paste(c("d", sprintf("%s=%s", names(a), vapply(a, wert, "", L = "py"))), collapse = ", ")
  jl0 <- vapply(a, wert, "", L = "jl")
  jl <- paste0("d, ", jl0[["type"]], if (length(a) > 1) paste0("; ", paste(sprintf("%s = %s", names(a)[-1], jl0[-1]), collapse = ", ")) else "")
  list(r = sprintf("rebalance_trigger(%s)", r), py = sprintf("%sresult = simlev.rebalance_trigger(%s)", PY, py),
       jl = sprintf("result = SL.rebalance_trigger(%s)", jl))
}

# Kursspalte für series_check
kurs <- function(n) {
  if (n == 0) return(numeric(0))
  x <- 100 * cumprod(1 + rnorm(n, 0, pick(c(0.003, 0.01, 0.03))))
  if (coin(0.5)) x <- round(x, pick(c(0, 1, 2)))
  for (i in seq_len(pick(0:3))) { k <- sample.int(n, 1); x[k] <- x[k] * pick(c(1.5, 0.5, 3, 0.3, 1.25)) }        # Spikes
  for (i in seq_len(pick(c(0, 0, 1, 2)))) { k <- sample.int(n, 1); x[k:n] <- x[k:n] / pick(c(2, 3, 1 / 3, 10, 0.1, 2.02, 1.97, 4.5)) }
  for (i in seq_len(pick(c(0, 1, 3, 25)))) {                                                                         # stehend
    a <- sample.int(n, 1); L <- pick(2:30); x[a:min(n, a + L)] <- x[a]
  }
  if (coin(0.25)) x[sample.int(n, max(1, n %/% pick(c(5, 40))))] <- pick(list(0, -0, -1, -5))
  if (coin(0.3)) x[sample.int(n, max(1, n %/% 20))] <- pick(list(NA, NaN, NA))
  if (coin(0.15)) { k <- sample.int(n, max(1, n %/% 100)); x[k] <- pick(list(Inf, -Inf, Inf)) }
  if (coin(0.1)) { k <- sample.int(n, 1); x[k] <- pick(c(1e300, 1e-300)); if (k < n) x[k + 1] <- pick(c(1e-30, 1e30)) }
  if (coin(0.05)) x[] <- pick(list(NA, 7, Inf))
  if (coin(0.05) && n > 4) x[seq_len(n %/% 3)] <- NA
  x
}
daten <- function(n) {
  by <- pick(c("day", "day", "day", "week", "month"))
  d <- seq.Date(as.Date("2001-01-01") + sample.int(5000, 1), by = by, length.out = n + 40)
  if (coin(0.4) && n > 10) d <- d[-sample.int(length(d), pick(c(1, 3, 10)))]
  d <- d[seq_len(n)]
  if (coin(0.15) && n > 3) { k <- sample.int(n, pick(1:3)); d[k] <- d[pmax(1, k - 1)] }      # Dubletten
  if (coin(0.15) && n > 3) { k <- sample.int(n - 1, 1); d[c(k, k + 1)] <- d[c(k + 1, k)] }   # unsortiert
  d
}

for (kk in seq_len(N)) {
  set.seed(seed0 + kk)
  art <- c("t", "t", "t", "c", "c", "e", "s", "s", "s", "s")[kk %% 10 + 1]
  id <- sprintf("%s%05d", art, kk)
  if (art == "t") {
    n <- pick(c(1, 2, 5, 60, 400, 2000)); d <- tabelle(n)
    a <- list(type = pick(TYPEN))
    if (coin(0.8)) a$threshold <- pick(c(0, 1e-10, 1, 5, 10, 25, 10.000000000000002))
    if (coin(0.6)) a$lev_col <- pick(c("lev", "target_leverage", if (!is.null(d$leer)) "leer"))
    if (coin(0.6)) a$vol_col <- pick(c("vol", "sigma_ewma", if (!is.null(d$leer)) "leer"))
    if (coin(0.2)) a$out_col <- "t"
    ca <- aufruf(a)
    fuzz_case(id, r = ca$r, py = ca$py, jl = ca$jl, inputs = list(d = d))
  } else if (art == "c") {
    n <- pick(c(1, 3, 40, 300, 1500)); d <- tabelle(n); d2 <- tabelle(n)
    sp <- baum(pick(1:3), "d2")
    if (sp$type != "combined") sp <- list(type = "combined", triggers = list(sp))
    a <- c(sp, list(out_col = "t"))
    if (coin(0.3)) a$threshold <- 50
    if (coin(0.3)) a$lev_col <- "lev"
    ca <- aufruf(a)
    fuzz_case(id, r = ca$r, py = ca$py, jl = ca$jl, inputs = list(d = d, d2 = d2))
  } else if (art == "e") {
    n <- pick(c(2, 30)); d <- tabelle(n); d2 <- tabelle(n + pick(c(0, 1))); d3 <- d; d3$lev[2] <- Inf
    sp <- baum(2, c("d2", "d3"))
    if (sp$type != "combined") sp <- list(type = "combined", triggers = list(sp))
    fehler <- pick(1:8)
    tr <- sp$triggers
    j <- sample.int(length(tr), 1)
    tr[[j]] <- switch(fehler,
      c(tr[[j]], list(x = 1)),
      tr[[j]][setdiff(names(tr[[j]]), "type")],
      list(type = "combined", triggers = list(blatt())),
      c(blatt(), list(df = structure("d2", class = "dfname"))),
      list(type = "abs_leverage", lev_col = "fehlt"),
      local({ f <- blatt(); f$df <- structure("d3", class = "dfname"); f$lev_col <- "lev"; f$vol_col <- "lev"; f }),
      list(type = "rel_leverage", threshold = -1),
      list(type = "combined", triggers = list(c(blatt(), list(combine = "xor")))))
    if (!length(tr[[j]])) tr[[j]] <- list(threshold = 5)
    sp$triggers <- tr
    if (fehler == 3) sp$combine <- "and"
    if (coin(0.1)) sp$triggers <- list()
    ca <- aufruf(sp)
    fuzz_case(id, r = ca$r, py = ca$py, jl = ca$jl, inputs = list(d = d, d2 = d2, d3 = d3))
  } else {
    n <- pick(c(0, 1, 2, 3, 10, 50, 300, 1500, 3000))
    k <- pick(1:4)
    d <- data.frame(date = daten(n))
    for (j in seq_len(k)) d[[c("A", "B", "C", "D")[j]]] <- kurs(n)
    if (coin(0.15) && n > 2) {   # Datum fehlt oder ist nicht lesbar (Text)
      dt <- format(d$date); dt[sample.int(n, min(n, pick(c(1, 3, 25))))] <- pick(c("", "x"))
      d$date <- dt
    }
    a <- character(0); ap <- character(0); aj <- character(0)
    if (coin(0.3)) {
      cs <- if (coin(0.15)) character(0) else sample(names(d)[-1], pick(seq_len(k)))
      a <- c(a, sprintf("columns = %s", if (length(cs)) sprintf("c(%s)", paste(sprintf("'%s'", cs), collapse = ", ")) else "character(0)"))
      ap <- c(ap, sprintf("columns=[%s]", paste(sprintf("'%s'", cs), collapse = ", ")))
      aj <- c(aj, sprintf("columns = %s", if (length(cs)) sprintf("[%s]", paste(sprintf("\"%s\"", cs), collapse = ", ")) else "String[]"))
    }
    for (p in c("jump", "stale", "revert")) if (coin(0.4)) {
      v <- switch(p, jump = pick(c(0, 1, 5, 20, 50, 150)), stale = pick(c(1, 2, 3, 10, 40)), revert = pick(c(0, 0.5, 0.8, 1, 2)))
      a <- c(a, sprintf("%s = %s", p, num(v))); ap <- c(ap, sprintf("%s=%s", p, num(v))); aj <- c(aj, sprintf("%s = %s", p, num(v)))
    }
    fl <- NULL
    if (coin(0.25) && n > 0) {
      fc <- sample(names(d)[-1], pick(seq_len(k)))
      if (coin(0.2)) fc <- c(fc, "Z")
      fl <- matrix(FALSE, n, length(fc), dimnames = list(NULL, fc))
      for (j in seq_along(fc)) fl[sample.int(n, max(1, n %/% pick(c(3, 10)))), j] <- TRUE
    }
    druck <- coin(0.15)
    mi <- pick(c(0, 3, 25))
    r0 <- sprintf("series_check(dd%s)", if (length(a)) paste0(", ", paste(a, collapse = ", ")) else "")
    py0 <- sprintf("DP.series_check(dd%s)", if (length(ap)) paste0(", ", paste(ap, collapse = ", ")) else "")
    jl0 <- sprintf("DP.series_check(dd%s)", if (length(aj)) paste0("; ", paste(aj, collapse = ", ")) else "")
    rv <- paste0("dd <- d", if (!is.null(fl)) "; attr(dd, 'filled') <- fl", "\n",
                 if (druck) sprintf("capture.output(print(%s, max_issues = %d))", r0, mi) else r0)
    pv <- paste0(PY, "dd = d.copy()\n", if (!is.null(fl)) sprintf("dd.attrs['filled'] = pd.DataFrame(np.asarray(fl, dtype=bool).reshape(%d, %d, order='F'), columns=[%s])\n",
                                                               nrow(fl), ncol(fl), paste(sprintf("'%s'", colnames(fl)), collapse = ", ")),
                 if (druck) sprintf("b = io.StringIO()\nwith contextlib.redirect_stdout(b):\n    %s.print(max_issues=%d)\nresult = b.getvalue().rstrip('\\n').split('\\n')", py0, mi)
                 else sprintf("result = %s", py0))
    jv <- paste0(JL, "dd = deepcopy(d)\n", if (!is.null(fl)) sprintf("SL.attrs(dd)[\"filled\"] = SL.RFrame(%s)\n",
                                                             paste(sprintf("\"%s\" => Bool.(fl[:, %d])", colnames(fl), seq_len(ncol(fl))), collapse = ", ")),
                 if (druck) sprintf("result = split(DP.format_SimLevDataCheck(%s; max_issues = %d), \"\\n\")", jl0, mi) else sprintf("result = %s", jl0))
    fuzz_case(id, r = rv, py = pv, jl = jv, inputs = if (is.null(fl)) list(d = d) else list(d = d, fl = fl))
  }
}
ref_done(); ref_schreiben()

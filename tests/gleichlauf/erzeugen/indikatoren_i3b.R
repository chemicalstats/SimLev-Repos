# tests/gleichlauf/erzeugen/indikatoren_i3b.R – Bereich indikatoren_i3b (seit 1.6.6): Indikatorbibliothek,
# adaptive Mittel (indicator_adaptive_ma: kama, frama, mama, ehlers), Ehlers-Filter und Kalman (indicator_filter),
# Hilbert-Trendmodus (indicator_trend_mode) und Center of Gravity (indicator_cog) mit Eingabeformen (Vektor, Tabelle mit
# date und columns, Attribut filled), Abschnitten nach nicht endlichen Werten, Grenzfällen der Sonderfallliste
# (p166/I0/sonderfaelle.md §3.6–§3.9) und den Meldungen (Gruppe fehler). Eigener Bereich mit
# eigener Datei; Hilfen (C3, kase) wie tests/gleichlauf/erzeugen/indikatoren.R.
#   Modul ind3b: je Fall ein Aufruf (Kennungen in erzeugen/auswahl.txt), Fehler und Hinweise als Meldungen; Ergebnis bei
#   Tabellen list(Tabelle, Attribut filled als Tabelle, Hinweise).
# Herkunft der Erwartung: R. Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript
# tests/gleichlauf/erzeugen/indikatoren_i3b.R; Ausgabe tests/{gleichlauf,fehler}/faelle/indikatoren_i3b.jsonl.gz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
ref_bereich("indikatoren_i3b")
Sys.setenv(SIMLEV_GEN_SUBSET = "1")   # klein: immer alle Fälle
ref_init("ind3b")

# ── Daten ───────────────────────────────────────────────────────────────────
set.seed(1607)
x <- round(100 * cumprod(1 + rnorm(160, 3e-4, 0.012)), 2)
x[c(30, 31)] <- NA; x[70] <- NaN; x[100] <- Inf; x[101] <- -Inf
xr <- rnorm(60, 0, 0.01)                                     # Renditen (negative Werte, Nenner nahe 0)
xz <- c(-0, 0, -0, 1, -0, 0, 0, -0, -1, -0, 1, -1, 0, 0)     # Summe 0 im Fenster und Vorzeichen der Null
xk <- rep(100, 90)
xt <- c(1, 5, 3, 5, 5, 5, 5, 5, 2, 1, 1, 1, 1, 1, 4, 4, 2, 6, 6, 6)   # flache Fenster (KAMA ER = 1, FRAMA Spanne 0)
xs <- round(100 + 0.03 * seq_len(400) + 4 * sin(2 * pi * seq_len(400) / 21) + cumsum(rnorm(400, 0, 0.3)), 4)
xs[250] <- NA                                                # Neustart des Hilbert-Kerns
xi <- c(rep(0, 10), 1, rep(0, 40))                           # Impuls
d0 <- as.Date("2024-01-05"); nk <- 120; dk <- d0 + 0:(nk - 1); wd <- as.integer(format(dk, "%u"))
p <- round(50 * cumprod(1 + rnorm(nk, 2e-4, 0.01)), 2)
for (i in 2:nk) if (wd[i] >= 6) p[i] <- p[i - 1]
d <- data.frame(date = dk, spx = p, dax = round(p * 3.1 + seq_len(nk) / 7, 2))
d$dax[c(20, 21)] <- NA
fl <- wd >= 6
I <- list(x = x, xr = xr, xz = xz, xk = xk, xt = xt, xs = xs, xi = xi, d = d, fl = fl)

# ── Code je Sprache ─────────────────────────────────────────────────────────
# C3(r, py, jl): Code je Sprache (Eingabe oder Argumentwert)
C3 <- function(r, py = r, jl = r) structure(list(r = r, py = py, jl = jl), class = "c3")
lit <- function(v, L) {
  if (inherits(v, "c3")) return(v[[L]])
  if (is.logical(v)) return(switch(L, r = if (v) "TRUE" else "FALSE", py = if (v) "True" else "False", jl = if (v) "true" else "false"))
  if (is.character(v)) return(if (L == "jl") sprintf("\"%s\"", v) else sprintf("'%s'", v))
  as.character(v)
}
argtxt <- function(a, L) {
  if (!length(a)) return("")
  nm <- names(a); if (L == "py") nm[nm == "lambda"] <- "lambda_"
  paste(sprintf(switch(L, r = "%s = %s", py = "%s=%s", jl = "%s = %s"), nm, vapply(a, lit, "", L = L)), collapse = ", ")
}
# Aufruf fn(ein, args); ein ist ein Eingabename; tabelle = TRUE: Ergebnis list(r, filled, Hinweise); filled = TRUE: d
# erhält vorher das Attribut filled (Spalte spx aus fl)
kase <- function(id, fn, ein, args = list(), tabelle = FALSE, filled = FALSE, pos = NULL) {
  e3 <- if (inherits(ein, "c3")) ein else C3(ein)
  pr <- if (filled) "attr(d, 'filled') <- matrix(fl, ncol = 1, dimnames = list(NULL, 'spx'))\n" else ""
  pp <- paste0("import io, contextlib\nimport numpy as np\nimport pandas as pd\n",
               if (filled) "d = d.copy()\nd.attrs['filled'] = pd.DataFrame({'spx': np.asarray(fl, dtype=bool)})\n" else "")
  pj <- if (filled) "d = deepcopy(d)\nSL.attrs(d)[\"filled\"] = SL.RFrame(\"spx\" => Bool.(fl))\n" else ""
  cr <- sprintf("%s(%s%s%s)", fn, e3$r, if (!is.null(pos)) paste0(", '", pos, "'") else "", if (length(args)) paste0(", ", argtxt(args, "r")) else "")
  cp <- sprintf("simlev.%s(%s%s%s)", fn, e3$py, if (!is.null(pos)) paste0(", '", pos, "'") else "", if (length(args)) paste0(", ", argtxt(args, "py")) else "")
  cj <- sprintf("SL.%s(%s%s%s)", fn, e3$jl, if (!is.null(pos)) paste0(", \"", pos, "\"") else "", if (length(args)) paste0("; ", argtxt(args, "jl")) else "")
  rr <- sprintf("m <- character(0)\nr <- withCallingHandlers(%s, message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\n%s",
                cr, if (tabelle) "list(r, as.data.frame(attr(r, 'filled')), m)" else "list(r, m)")
  rp <- sprintf("buf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    r = %s\nresult = %s", cp,
                if (tabelle) "[r, r.attrs['filled'], buf.getvalue().splitlines()]" else "[r, buf.getvalue().splitlines()]")
  rj <- sprintf("m = mktemp() do path, io\n    global r = redirect_stderr(io) do\n        %s\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = %s",
                cj, if (tabelle) "Any[r, SL.attrs(r)[\"filled\"], m]" else "Any[r, m]")
  ref_case(id, r = paste0(pr, rr), py = paste0(pp, rp), jl = paste0(pj, rj), inputs = I[intersect(names(I), c(if (filled) "fl", all.vars(parse(text = cr))))])
}

# ── indicator_adaptive_ma ───────────────────────────────────────────────────
kase("kama_def", "indicator_adaptive_ma", "x")
kase("kama_par", "indicator_adaptive_ma", "x", list(n = 5, fast = 3, slow = 20))
kase("kama_gleich", "indicator_adaptive_ma", "x", list(n = 4, fast = 7, slow = 7))
kase("kama_flach", "indicator_adaptive_ma", "xt", list(n = 3))
kase("kama_n1", "indicator_adaptive_ma", "xr", list(n = 1))
kase("kama_konstant", "indicator_adaptive_ma", "xk")
kase("kama_kurz", "indicator_adaptive_ma", "xt", list(n = 25))
kase("frama_def", "indicator_adaptive_ma", "x", list(method = "frama"))
kase("frama_n4", "indicator_adaptive_ma", "x", list(n = 4, method = "frama"))
kase("frama_n2", "indicator_adaptive_ma", "xr", list(n = 2, method = "frama"))
kase("frama_flach", "indicator_adaptive_ma", "xt", list(n = 4, method = "frama"))
kase("frama_konstant", "indicator_adaptive_ma", "xk", list(method = "frama"))
kase("mama_def", "indicator_adaptive_ma", "xs", list(method = "mama"))
kase("mama_par", "indicator_adaptive_ma", "xs", list(method = "mama", fast_limit = 0.25, slow_limit = 0.0625))
kase("mama_limit_gleich", "indicator_adaptive_ma", "xs", list(method = "mama", fast_limit = 0.5, slow_limit = 0.5))
kase("mama_konstant", "indicator_adaptive_ma", "xk", list(method = "mama"))
kase("mama_kurz", "indicator_adaptive_ma", "xr", list(method = "mama"))
kase("ehlers_def", "indicator_adaptive_ma", "xs", list(method = "ehlers"))
kase("ehlers_konstant", "indicator_adaptive_ma", "xk", list(method = "ehlers"))
kase("ehlers_neg", "indicator_adaptive_ma", C3("c(xs, -xs)", "np.concatenate([xs, -xs])", "[xs; -xs]"), list(method = "ehlers"))
kase("ama_tab", "indicator_adaptive_ma", "d", list(n = 5, columns = C3("c('spx', 'dax')", "['spx', 'dax']", "[\"spx\", \"dax\"]")), tabelle = TRUE, filled = TRUE)
kase("ama_tab_mama", "indicator_adaptive_ma", "d", list(method = "mama", columns = "spx"), tabelle = TRUE)
kase("ama_tab_auto", "indicator_adaptive_ma", "d", list(method = "frama", n = 6, columns = "spx"), tabelle = TRUE)
kase("ama_trading", "indicator_adaptive_ma", "xs", list(method = "ehlers", trading = C3("rep(c(TRUE, TRUE, FALSE), length.out = 400)", "np.resize([True, True, False], 400)", "repeat([true, true, false], 134)[1:400]")))
# ── indicator_filter ────────────────────────────────────────────────────────
for (ty in c("supersmoother", "butterworth", "gauss", "highpass", "bandpass", "laguerre", "roofing", "decycler", "ultimate"))
  kase(paste0("flt_", ty), "indicator_filter", "x", list(type = ty))
kase("flt_kalman", "indicator_filter", "x", list(type = "kalman", q = 0.1))
kase("flt_kalman_klein", "indicator_filter", "x", list(type = "kalman", q = 1e-8))
kase("flt_kalman_gross", "indicator_filter", "xr", list(type = "kalman", q = 1e8))
kase("flt_ss_p2", "indicator_filter", "xs", list(type = "supersmoother", period = 2))
kase("flt_ss_p250", "indicator_filter", "xs", list(type = "supersmoother", period = 250))
kase("flt_butter3", "indicator_filter", "xs", list(type = "butterworth", period = 30, poles = 3))
kase("flt_gauss1", "indicator_filter", "xs", list(type = "gauss", period = 10, poles = 1))
kase("flt_gauss3", "indicator_filter", "xs", list(type = "gauss", period = 10, poles = 3))
kase("flt_gauss4", "indicator_filter", "xs", list(type = "gauss", period = 250, poles = 4))
kase("flt_hp_p500", "indicator_filter", "xs", list(type = "highpass", period = 500))
kase("flt_bp_par", "indicator_filter", "xs", list(type = "bandpass", period = 21, bandwidth = 0.3))
kase("flt_bp_grenze", "indicator_filter", "xs", list(type = "bandpass", period = 9, bandwidth = 0.875))
kase("flt_lag_0", "indicator_filter", "x", list(type = "laguerre", gamma = 0))
kase("flt_lag_099", "indicator_filter", "xs", list(type = "laguerre", gamma = 0.99))
kase("flt_roof_par", "indicator_filter", "xs", list(type = "roofing", period = 20, period2 = 4))
kase("flt_decy_par", "indicator_filter", "xs", list(type = "decycler", period = 30))
kase("flt_ult_neg", "indicator_filter", "xr", list(type = "ultimate", period = 5))
kase("flt_impuls_ss", "indicator_filter", "xi", list(type = "supersmoother", period = 10))
kase("flt_impuls_bp", "indicator_filter", "xi", list(type = "bandpass", period = 10))
kase("flt_impuls_gauss", "indicator_filter", "xi", list(type = "gauss", period = 10, poles = 4))
kase("flt_konstant_tp", "indicator_filter", "xk", list(type = "butterworth", poles = 3))
kase("flt_konstant_hp", "indicator_filter", "xk", list(type = "roofing"))
kase("flt_kurz", "indicator_filter", C3("c(5, 6)", "[5.0, 6.0]", "[5.0, 6.0]"), list(type = "highpass"))
kase("flt_leer", "indicator_filter", C3("numeric(0)", "[]", "Float64[]"), list(type = "ultimate"))
kase("flt_tab", "indicator_filter", "d", list(type = "ultimate", period = 10, columns = C3("c('spx', 'dax')", "['spx', 'dax']", "[\"spx\", \"dax\"]")), tabelle = TRUE, filled = TRUE)
kase("flt_tab_kalman", "indicator_filter", "d", list(type = "kalman", q = 0.5, columns = "spx", trading_days = "all"), tabelle = TRUE)
# ── indicator_trend_mode ────────────────────────────────────────────────────
kase("tm_def", "indicator_trend_mode", "xs")
kase("tm_x", "indicator_trend_mode", "x")
kase("tm_konstant", "indicator_trend_mode", "xk")
kase("tm_kurz", "indicator_trend_mode", "xr")
kase("tm_tab", "indicator_trend_mode", "d", list(columns = "spx"), tabelle = TRUE, filled = TRUE)
# ── indicator_cog ───────────────────────────────────────────────────────────
kase("cog_def", "indicator_cog", "x")
kase("cog_n1", "indicator_cog", "x", list(n = 1))
kase("cog_n3", "indicator_cog", "xr", list(n = 3))
kase("cog_null", "indicator_cog", "xz", list(n = 2))
kase("cog_konstant", "indicator_cog", "xk")
kase("cog_tab", "indicator_cog", "d", list(n = 5, columns = "dax"), tabelle = TRUE)
# ── Meldungen (Gruppe fehler) ───────────────────────────────────────────────
kase("f_ama_method", "indicator_adaptive_ma", "x", list(method = "t3"))
kase("f_ama_fast_slow", "indicator_adaptive_ma", "x", list(fast = 40))
kase("f_ama_fast_slow2", "indicator_adaptive_ma", "x", list(fast = 5, slow = 4))
kase("f_ama_frama_ungerade", "indicator_adaptive_ma", "x", list(method = "frama", n = 7))
kase("f_ama_frama_fast", "indicator_adaptive_ma", "x", list(method = "frama", fast = 2))
kase("f_ama_mama_n", "indicator_adaptive_ma", "x", list(method = "mama", n = 10))
kase("f_ama_mama_limit", "indicator_adaptive_ma", "x", list(method = "mama", slow_limit = 0.75))
kase("f_ama_mama_limit0", "indicator_adaptive_ma", "x", list(method = "mama", fast_limit = 0))
kase("f_ama_ehlers_limit", "indicator_adaptive_ma", "x", list(method = "ehlers", fast_limit = 0.5))
kase("f_ama_n0", "indicator_adaptive_ma", "x", list(n = 0))
kase("f_ama_frama_n1", "indicator_adaptive_ma", "x", list(method = "frama", n = 1))
kase("f_flt_type", "indicator_filter", "x")
kase("f_flt_type_falsch", "indicator_filter", "x", list(type = "ehlers"))
kase("f_flt_kalman_q", "indicator_filter", "x", list(type = "kalman"))
kase("f_flt_kalman_q0", "indicator_filter", "x", list(type = "kalman", q = 0))
kase("f_flt_kalman_period", "indicator_filter", "x", list(type = "kalman", q = 1, period = 10))
kase("f_flt_bandbreite", "indicator_filter", "x", list(type = "bandpass", period = 7, bandwidth = 0.875))
kase("f_flt_bandbreite_std", "indicator_filter", "x", list(type = "bandpass", period = 2, bandwidth = 0.25))
kase("f_flt_poles_gauss", "indicator_filter", "x", list(type = "gauss", poles = 5))
kase("f_flt_poles_butter", "indicator_filter", "x", list(type = "butterworth", poles = 1))
kase("f_flt_poles_ss", "indicator_filter", "x", list(type = "supersmoother", poles = 2))
kase("f_flt_period1", "indicator_filter", "x", list(type = "ultimate", period = 1))
kase("f_flt_period2", "indicator_filter", "x", list(type = "highpass", period2 = 10))
kase("f_flt_gamma1", "indicator_filter", "x", list(type = "laguerre", gamma = 1))
kase("f_flt_lag_period", "indicator_filter", "x", list(type = "laguerre", period = 10))
kase("f_flt_bw", "indicator_filter", "x", list(type = "bandpass", bandwidth = 0))
kase("f_tm_x", "indicator_trend_mode", C3("TRUE", "True", "true"))
kase("f_flt_poles_txt", "indicator_filter", "x", list(type = "gauss", poles = "2"))
kase("f_cog_n0", "indicator_cog", "x", list(n = 0))
kase("f_cog_x", "indicator_cog", C3("'a'", "'a'", "\"a\""))
ref_done(); ref_schreiben()

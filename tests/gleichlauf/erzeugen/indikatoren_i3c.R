# tests/gleichlauf/erzeugen/indikatoren_i3c.R – Bereich indikatoren_i3c (seit 1.6.6): indicator_persistence
# (hurst, peng), indicator_variance_ratio (ratio, z, z_homo) und indicator_turbulence (mehrere Spalten, gemeinsame
# Handelstage) mit Eingabeformen (Vektor, Tabelle mit date und columns), Handelstagen (Attribut filled, Kalender),
# Abschnitten nach nicht endlichen Werten, Grenzfällen der Sonderfallliste (p166/I0/sonderfaelle.md §3.29–§3.31) und den
# Meldungen (Gruppe fehler). Eigener Bereich neben indikatoren.R.
#   Modul ind_i3c: je Fall ein Aufruf (Kennungen in erzeugen/auswahl.txt), Fehler und Hinweise als Meldungen; Ergebnis bei
#   Tabellen list(Tabelle, Attribut filled als Tabelle, Hinweise).
# Herkunft der Erwartung: R. Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript
# tests/gleichlauf/erzeugen/indikatoren_i3c.R; Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/indikatoren_i3c.jsonl.gz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
ref_bereich("indikatoren_i3c")
Sys.setenv(SIMLEV_GEN_SUBSET = "1")   # klein: immer alle Fälle
ref_init("ind_i3c")

# ── Daten ───────────────────────────────────────────────────────────────────
set.seed(1663)
pl <- round(100 * cumprod(1 + rnorm(620, 2e-4, 0.012)), 2)        # lang genug für die Standardfenster 504 und 252
pn <- round(40 * cumprod(1 + rnorm(260, 0, 0.015)), 3)             # mit Lücken: Abschnitte laufen neu an
pn[c(90, 91)] <- NA; pn[150] <- NaN
xk <- rep(100, 120)                                                # konstant
xw <- 100 * 1.001^(0:119)                                          # konstante Rendite (Rundungsrauschen)
xs <- c(pl[1:80], rep(pl[80], 40), pl[81:160])                     # 40 gleiche Kurse mitten in der Reihe (seit 231)
xr <- rnorm(30, 0, 0.01)                                           # negative Werte (Fehler)
d0 <- as.Date("2024-01-05"); nk <- 90; dk <- d0 + 0:(nk - 1); wd <- as.integer(format(dk, "%u"))
p <- round(50 * cumprod(1 + rnorm(nk, 2e-4, 0.01)), 2)
for (i in 2:nk) if (wd[i] >= 6 || dk[i] == as.Date("2024-01-15")) p[i] <- p[i - 1]
q <- round(80 * cumprod(1 + rnorm(nk, 0, 0.013)), 2)
for (i in 2:nk) if (wd[i] >= 6) q[i] <- q[i - 1]
g <- round(20 * cumprod(1 + 0.4 * c(0, diff(p) / p[-nk]) + rnorm(nk, 0, 0.008)), 3)
for (i in 2:nk) if (wd[i] >= 6) g[i] <- g[i - 1]
dkal <- data.frame(date = dk, spx = p, dax = q, gld = g)
dkal$dax[c(40, 41)] <- NA
dkal$kopie <- dkal$spx                                             # gleichlaufende Spalte: Kovarianz singulär
dkal$fest <- 100                                                   # Spalte ohne Schwankung
fl <- wd >= 6 | dk == as.Date("2024-01-15")
dleer <- dkal[0, ]
dneg <- dkal; dneg$gld[30] <- -1
I <- list(pl = pl, pn = pn, xk = xk, xw = xw, xs = xs, xr = xr, d = dkal, fl = fl, d0 = dleer, dn = dneg)

# ── Code je Sprache (wie indikatoren.R) ─────────────────────────────────────
C3 <- function(r, py = r, jl = r) structure(list(r = r, py = py, jl = jl), class = "c3")
lit <- function(v, L) {
  if (inherits(v, "c3")) return(v[[L]])
  if (is.logical(v)) return(switch(L, r = if (v) "TRUE" else "FALSE", py = if (v) "True" else "False", jl = if (v) "true" else "false"))
  if (is.character(v)) return(if (L == "jl") sprintf("\"%s\"", v) else sprintf("'%s'", v))
  as.character(v)
}
argtxt <- function(a, L) {
  if (!length(a)) return("")
  nm <- names(a)
  paste(sprintf(switch(L, r = "%s = %s", py = "%s=%s", jl = "%s = %s"), nm, vapply(a, lit, "", L = L)), collapse = ", ")
}
cols <- function(...) {
  v <- c(...)
  C3(sprintf("c(%s)", paste0("'", v, "'", collapse = ", ")), sprintf("[%s]", paste0("'", v, "'", collapse = ", ")),
     sprintf("[%s]", paste0("\"", v, "\"", collapse = ", ")))
}
# Aufruf fn(ein, args); tabelle = TRUE: Ergebnis list(r, filled, Hinweise); filled = TRUE: d erhält vorher das Attribut
# filled (Spalte spx aus fl)
kase <- function(id, fn, ein, args = list(), tabelle = FALSE, filled = FALSE) {
  e3 <- if (inherits(ein, "c3")) ein else C3(ein)
  pr <- if (filled) "attr(d, 'filled') <- matrix(fl, ncol = 1, dimnames = list(NULL, 'spx'))\n" else ""
  pp <- paste0("import io, contextlib\nimport numpy as np\nimport pandas as pd\n",
               if (filled) "d = d.copy()\nd.attrs['filled'] = pd.DataFrame({'spx': np.asarray(fl, dtype=bool)})\n" else "")
  pj <- if (filled) "d = deepcopy(d)\nSL.attrs(d)[\"filled\"] = SL.RFrame(\"spx\" => Bool.(fl))\n" else ""
  cr <- sprintf("%s(%s%s)", fn, e3$r, if (length(args)) paste0(", ", argtxt(args, "r")) else "")
  cp <- sprintf("simlev.%s(%s%s)", fn, e3$py, if (length(args)) paste0(", ", argtxt(args, "py")) else "")
  cj <- sprintf("SL.%s(%s%s)", fn, e3$jl, if (length(args)) paste0("; ", argtxt(args, "jl")) else "")
  rr <- sprintf("m <- character(0)\nr <- withCallingHandlers(%s, message = function(e) { m <<- c(m, sub('\\n$', '', conditionMessage(e))); invokeRestart('muffleMessage') })\n%s",
                cr, if (tabelle) "list(r, as.data.frame(attr(r, 'filled')), m)" else "list(r, m)")
  rp <- sprintf("buf = io.StringIO()\nwith contextlib.redirect_stderr(buf):\n    r = %s\nresult = %s", cp,
                if (tabelle) "[r, r.attrs['filled'], buf.getvalue().splitlines()]" else "[r, buf.getvalue().splitlines()]")
  rj <- sprintf("m = mktemp() do path, io\n    global r = redirect_stderr(io) do\n        %s\n    end\n    flush(io)\n    s = read(path, String)\n    isempty(s) ? String[] : String.(split(chomp(s), \"\\n\"))\nend\nresult = %s",
                cj, if (tabelle) "Any[r, SL.attrs(r)[\"filled\"], m]" else "Any[r, m]")
  ref_case(id, r = paste0(pr, rr), py = paste0(pp, rp), jl = paste0(pj, rj), inputs = I[intersect(names(I), c(if (filled) "fl", all.vars(parse(text = cr))))])
}

# ── indicator_persistence ───────────────────────────────────────────────────
kase("pers_hurst_def", "indicator_persistence", "pl")
kase("pers_hurst_n100", "indicator_persistence", "pn", list(n = 100, scales = 10))
kase("pers_hurst_lstern", "indicator_persistence", "pn", list(n = 101, scales = 10))   # L* = 100 (letzte 100 Renditen)
kase("pers_hurst_konstant", "indicator_persistence", "xk", list(n = 50, scales = 5))
kase("pers_hurst_geom", "indicator_persistence", "xw", list(n = 50, scales = 5))
kase("pers_peng_def", "indicator_persistence", "pl", list(method = "peng"))
kase("pers_peng_n60", "indicator_persistence", "pn", list(n = 60, method = "peng"))
kase("pers_peng_o2", "indicator_persistence", "pn", list(n = 80, method = "peng", order = 2))
kase("pers_peng_s7_o3", "indicator_persistence", "pn", list(n = 80, method = "peng", scales = 7, order = 3))
kase("pers_peng_konstant", "indicator_persistence", "xk", list(n = 40, method = "peng"))
kase("pers_peng_geom", "indicator_persistence", "xw", list(n = 40, method = "peng"))
kase("pers_zulang", "indicator_persistence", "pn", list(n = 300, scales = 10))
kase("pers_leer", "indicator_persistence", C3("numeric(0)", "[]", "Float64[]"), list(n = 20, scales = 4))
kase("pers_tab", "indicator_persistence", "d", list(n = 16, scales = 2, columns = cols("spx", "dax")), tabelle = TRUE, filled = TRUE)
kase("pers_tab_peng", "indicator_persistence", "d", list(n = 24, method = "peng", columns = "gld"), tabelle = TRUE)
# ── indicator_variance_ratio ────────────────────────────────────────────────
kase("vr_def", "indicator_variance_ratio", "pl")
kase("vr_z_def", "indicator_variance_ratio", "pl", list(output = "z"))
kase("vr_z_homo", "indicator_variance_ratio", "pn", list(n = 40, q = 4, output = "z_homo"))
kase("vr_z_q5", "indicator_variance_ratio", "pn", list(n = 30, q = 5, output = "z"))
kase("vr_ratio_q2_n3", "indicator_variance_ratio", "pn", list(n = 3))
kase("vr_konstant", "indicator_variance_ratio", "xk", list(n = 20))
kase("vr_geom", "indicator_variance_ratio", "xw", list(n = 20, output = "z"))
kase("vr_tab", "indicator_variance_ratio", "d", list(n = 10, q = 3, columns = cols("spx", "gld")), tabelle = TRUE, filled = TRUE)
# ── indicator_turbulence ────────────────────────────────────────────────────
kase("turb_vektor", "indicator_turbulence", "pn", list(n = 20))
kase("turb_def", "indicator_turbulence", "pl")
kase("turb_zwei", "indicator_turbulence", "d", list(n = 12, columns = cols("spx", "dax")), tabelle = TRUE, filled = TRUE)
kase("turb_drei", "indicator_turbulence", "d", list(n = 15, columns = cols("spx", "dax", "gld")), tabelle = TRUE)
kase("turb_drei_je", "indicator_turbulence", "d", list(n = 15, per_asset = TRUE, columns = cols("gld", "spx", "dax")), tabelle = TRUE)
kase("turb_all", "indicator_turbulence", "d", list(n = 20, columns = cols("spx", "gld"), trading_days = "all"), tabelle = TRUE)
kase("turb_singulaer", "indicator_turbulence", "d", list(n = 10, columns = cols("spx", "kopie")), tabelle = TRUE)
kase("turb_fest", "indicator_turbulence", "d", list(n = 10, columns = cols("gld", "fest")), tabelle = TRUE)
kase("turb_zulang", "indicator_turbulence", "d", list(n = 80, columns = cols("spx", "gld")), tabelle = TRUE)
kase("turb_leer", "indicator_turbulence", "d0", list(n = 3, columns = cols("spx", "gld")), tabelle = TRUE)
# ── Fenster ohne Schwankung: NA mit Hinweis samt Zahl der Zeilen (Text je Funktion; Tabellen mit
#    trading_days = "all", sonst zählen die unveränderten Kurse der Spalte fest nicht als Handelstage) ──
kase("pers_hurst_teilflach", "indicator_persistence", "xs", list(n = 50, scales = 5))
kase("pers_peng_teilflach", "indicator_persistence", "xs", list(n = 40, method = "peng"))
kase("pers_tab_flach", "indicator_persistence", "d", list(n = 16, scales = 2, columns = cols("spx", "fest"), trading_days = "all"), tabelle = TRUE)
kase("pers_tab_peng_flach", "indicator_persistence", "d", list(n = 24, method = "peng", columns = cols("fest", "gld"), trading_days = "all"), tabelle = TRUE)
kase("vr_teilflach", "indicator_variance_ratio", "xs", list(n = 20, output = "z"))
kase("vr_tab_flach", "indicator_variance_ratio", "d", list(n = 10, q = 3, columns = cols("gld", "fest"), trading_days = "all"), tabelle = TRUE)
kase("turb_vektor_teilflach", "indicator_turbulence", "xs", list(n = 20))
kase("turb_drei_flach", "indicator_turbulence", "d", list(n = 12, columns = cols("spx", "dax", "fest"), trading_days = "all"), tabelle = TRUE)
# ── Meldungen (Gruppe fehler) ───────────────────────────────────────────────
kase("f_pers_skalen", "indicator_persistence", "pl", list(n = 60))
kase("f_pers_skalen_peng", "indicator_persistence", "pl", list(n = 20, method = "peng", scales = 6))
kase("f_pers_scales_order", "indicator_persistence", "pl", list(method = "peng", scales = 3, order = 2))
kase("f_pers_scales_bereich", "indicator_persistence", "pl", list(scales = 1))
kase("f_pers_order_hurst", "indicator_persistence", "pl", list(order = 2))
kase("f_pers_method", "indicator_persistence", "pl", list(method = "dfa"))
kase("f_pers_neg", "indicator_persistence", "xr", list(n = 10, scales = 2))
kase("f_pers_n_bereich", "indicator_persistence", "pl", list(n = 7))
kase("f_vr_qn", "indicator_variance_ratio", "pl", list(n = 10, q = 10))
kase("f_vr_q_std", "indicator_variance_ratio", "pl", list(n = 3, q = 3))
kase("f_vr_q1", "indicator_variance_ratio", "pl", list(q = 1))
kase("f_vr_output", "indicator_variance_ratio", "pl", list(output = "zstar"))
kase("f_vr_neg", "indicator_variance_ratio", "xr", list(n = 5))
kase("f_turb_spalten", "indicator_turbulence", "d", list(n = 3, columns = cols("spx", "dax", "gld")))
kase("f_turb_neg", "indicator_turbulence", "dn", list(n = 10, columns = cols("spx", "gld")))
kase("f_turb_per_asset", "indicator_turbulence", "d", list(n = 10, per_asset = "ja", columns = cols("spx", "gld")))
kase("f_turb_columns", "indicator_turbulence", "d", list(n = 10))
kase("f_turb_filled", "indicator_turbulence", "d", list(n = 10, columns = cols("spx", "gld"), trading_days = "filled"))
ref_done(); ref_schreiben()

# tests/gleichlauf/erzeugen/tarif.R – Bereich tarif (seit 1.6.6): Steuertarife 2000 bis 2026 und ihre Anzeige:
# tax_tariff(year = ) je Veranlagungsjahr (Ergebnis und Druck mit Formeln und
# Beispielwerten), Dateien mit Tarifwährung (waehrung) und Tabellenstufen (rundung), tax_tariff_compare(), der
# Tarifkern mit DM- und Stufentarifen in simulation() und withdrawal_simulation() sowie die Meldungen.
#   gleichlauf  Tabellen tax_tariff (je Jahr, Standard, Kopie steuertarif.csv, eigene Dateien), tax_tariff_compare,
#               tarifkern (simulation, withdrawal_simulation)
#   fehler      Tabelle tax_tariff_meldungen (Fehler und Warnungen)
#   ausgabe     Tabelle tax_tariff_druck (print mit eigenen Beispielwerten)
# Pfade der Tarifdateien unterscheiden sich je Sprache; im Ergebnis und in Meldungen steht dafür 'F'.
# Herkunft der Erwartung: R. Aufruf (Repo-Wurzel): LC_ALL=C.UTF-8 R_LIBS=<R-Bibliothek mit SimLev> Rscript
# tests/gleichlauf/erzeugen/tarif.R; Ausgabe tests/{gleichlauf,fehler,ausgabe}/faelle/tarif.jsonl.gz.
source("tests/gleichlauf/erzeugen/ref_tools.R")
ref_bereich("tarif")
Sys.setenv(SIMLEV_GEN_SUBSET = "1")   # klein: immer alle Fälle

# Zeile mit Code je Sprache (py/jl ohne "result = ")
Z <- function(z, r, py, jl, inputs = list(), print = NA)
  list(z = z, r = r, py = paste0("result = ", py), jl = paste0("result = ", jl), inputs = inputs, print = print)
TAB <- function(id, prueft, zeilen) {
  inp <- list()
  for (z in zeilen) for (k in names(z$inputs)) inp[[k]] <- z$inputs[[k]]
  ref_tabelle(id, lapply(zeilen, function(z) { z$inputs <- NULL; z }), inputs = inp, note = paste("prüft:", prueft))
}
# Tarif eines Jahres mit Pfad 'F' (Ergebnis und Druck)
ZJ <- function(z, y)
  list(z = z, r = sprintf("x <- tax_tariff(year = %s)\nx$file <- 'F'\nx", y),
       py = sprintf("x = simlev.tax_tariff(year=%s)\nx.file = 'F'\nresult = x", y),
       jl = sprintf("x = SL.tax_tariff(; year = %s)\nx[\"file\"] = \"F\"\nresult = x", y))
# Tarifdatei aus Zeilen der Eingabe `var` in eine temporäre Datei `f` schreiben, tax_tariff(f) mit Pfad 'F' in Ergebnis
# und Meldung (wie engine.R)
PRE_TT <- list(
  r = "f <- tempfile(fileext = '.csv'); writeLines(L, f)",
  py = "import os, tempfile\nimport numpy as np\nfd, f = tempfile.mkstemp(suffix='.csv'); os.close(fd)\nwith open(f, 'w', encoding='utf-8') as fh:\n    fh.write('\\n'.join(np.atleast_1d(L)) + '\\n')",
  jl = 'f = tempname() * ".csv"; write(f, join(L isa AbstractString ? [L] : L, "\\n") * "\\n")')
ZT <- function(z, lines, var) {
  pre <- lapply(PRE_TT, function(x) gsub("\\bL\\b", var, x))
  list(z = z, inputs = setNames(list(lines), var),
    r = paste0(pre$r, "\nx <- tryCatch(tax_tariff(f), error = function(e) stop(gsub(f, 'F', conditionMessage(e), fixed = TRUE), call. = FALSE))\nx$file <- 'F'\nx"),
    py = paste0(pre$py, "\ntry:\n    x = simlev.tax_tariff(file=f)\nexcept Exception as e:\n    raise ValueError(str(e).replace(f, 'F')) from None\nx.file = 'F'\nresult = x"),
    jl = paste0(pre$jl, '\nx = try\n    SL.tax_tariff(f)\ncatch e\n    error(replace(e isa ErrorException ? e.msg : sprint(showerror, e), f => "F"))\nend\nx["file"] = "F"\nresult = x'))
}
# Vergleich mit Pfad 'F' in beiden Tarifen (Ergebnis und Druck); a: Argumente je Sprache
ZV <- function(z, r, py, jl)
  list(z = z, r = paste0("v <- ", r, "\nv$x$file <- 'F'; v$y$file <- 'F'\nv"),
       py = paste0("v = ", py, "\nv['x'].file = 'F'\nv['y'].file = 'F'\nresult = v"),
       jl = paste0("v = ", jl, "\nv[\"x\"][\"file\"] = \"F\"; v[\"y\"][\"file\"] = \"F\"\nresult = v"))

# Kopf und Zonen für eigene Dateien
H <- c("# Geltung: Testtarif", "art,ab,bezug,teiler,a,b,c")
Z0 <- "zone,0,0,1,0,0,0"
# DM-Tarif 2000 (Zeilen wie die mitgelieferte Datei) und Stufentarif 2002
T00 <- c(H, Z0, "zone,13500,13446,10000,262.76,2290,0", "zone,17496,17442,10000,133.74,2500,957",
         "zone,114696,0,1,0,0.51,-20575", "soli,1836,,,5.5,20,", "waehrung,1.95583,,,,,", "rundung,54,0,,3,,")
T02 <- c(H, Z0, "zone,7236,7200,10000,768.85,1990,0", "zone,9252,9216,10000,278.65,2300,432",
         "zone,55008,0,1,0,0.485,-9872", "soli,972,,,5.5,20,", "rundung,36,18,,3,,")

# ══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
# gleichlauf
# ══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
ref_init("tax_tariff", gruppe = "gleichlauf")
TAB("tax_tariff", "tax_tariff(year = ) für VZ 2000 bis 2026 (Zonen, Soli, Tarifwährung, Tabellenstufen; Druck mit Formeln und Beispielwerten), ohne Argument die neueste Datei, die Kopie steuertarif.csv und eigene Dateien mit waehrung bzw. rundung", c(
  lapply(2000:2026, function(y) ZJ(paste0("vz_", y), y)),
  list(ZJ("vz_als_zahl", "2013.0"),
       list(z = "standard", r = "x <- tax_tariff()\nx$file <- 'F'\nx", py = "x = simlev.tax_tariff()\nx.file = 'F'\nresult = x",
            jl = "x = SL.tax_tariff()\nx[\"file\"] = \"F\"\nresult = x"),
       list(z = "kopie_steuertarif_csv",
            r = "x <- tax_tariff(system.file('extdata', 'steuertarif.csv', package = 'SimLev'))\nx$file <- 'F'\nx",
            py = "import os\nx = simlev.tax_tariff(file=os.path.join(os.path.dirname(simlev.__file__), 'data', 'steuertarif.csv'))\nx.file = 'F'\nresult = x",
            jl = "x = SL.tax_tariff(joinpath(dirname(pathof(SL)), \"..\", \"data\", \"steuertarif.csv\"))\nx[\"file\"] = \"F\"\nresult = x"),
       ZT("datei_dm_2000", T00, "L01"),
       ZT("datei_stufen_2002", T02, "L02"),
       ZT("nur_waehrung", c(H, Z0, "zone,10001,10000,1,0,0.2,0", "soli,2000,,,5.5,20,", "waehrung,2,,,,,"), "L03"),
       ZT("stufen_ohne_horner", c(H, Z0, "zone,7236,7200,10000,768.85,1990,0", "zone,9252,9216,10000,278.65,2300,432",
                                  "zone,55008,0,1,0,0.485,-9872", "soli,972,,,5.5,20,", "rundung,36,18,,,,"), "L04"),
       ZT("stufe_1_mit_horner", c(H, Z0, "zone,8131,8130,10000,933.70,1400,0", "zone,13470,13469,10000,228.74,2397,1014",
                                  "zone,52882,0,1,0,0.42,-8196", "soli,972,,,5.5,20,", "rundung,1,0,,2,,"), "L05"),
       ZT("art_gross_geschrieben", c(H, Z0, "zone,10001,10000,1,0,0.2,0", "soli,2000,,,5.5,20,", "WAEHRUNG,1.95583,,,,,",
                                     "Rundung,1,0,,,,"), "L06"))))
TAB("tax_tariff_compare", "tax_tariff_compare(): Jahre, Objekt und Datei, eigene Einkommen (auch 0, gebrochene Euro, DM-Grenzen), ohne Beispielwerte", list(
  ZV("vz_2025_2026", "tax_tariff_compare(2025, 2026)", "simlev.tax_tariff_compare(2025, 2026)", "SL.tax_tariff_compare(2025, 2026)"),
  ZV("dm_gegen_eur", "tax_tariff_compare(2000, 2002, income = c(0, 6000, 13500 / 1.95583, 20000, 60000.5, 120000, 250000))",
     "simlev.tax_tariff_compare(2000, 2002, income=[0, 6000, 13500 / 1.95583, 20000, 60000.5, 120000, 250000])",
     "SL.tax_tariff_compare(2000, 2002; income = [0, 6000, 13500 / 1.95583, 20000, 60000.5, 120000, 250000])"),
  ZV("objekt_und_jahr", "tax_tariff_compare(tax_tariff(year = 2001), 2003, income = c(7235, 7236, 9252, 55008))",
     "simlev.tax_tariff_compare(simlev.tax_tariff(year=2001), 2003, income=[7235, 7236, 9252, 55008])",
     "SL.tax_tariff_compare(SL.tax_tariff(; year = 2001), 2003; income = [7235, 7236, 9252, 55008])"),
  ZV("ohne_beispiele", "tax_tariff_compare(2009, 2026, income = NULL)", "simlev.tax_tariff_compare(2009, 2026, income=None)",
     "SL.tax_tariff_compare(2009, 2026; income = nothing)"),
  ZV("einzelner_wert", "tax_tariff_compare(2024, 2024, income = 277826)", "simlev.tax_tariff_compare(2024, 2024, income=277826)",
     "SL.tax_tariff_compare(2024, 2024; income = 277826)")))
# Tarifkern: simulation() mit Günstigerprüfung (Kapitalerträge aus Vorabpauschale und Verkauf am Ende) und
# withdrawal_simulation() je Planjahr, mit DM-, Stufen- und EUR-Tarif
SIM <- function(z, y, zve) {
  list(z = z, inputs = list(dsim = dsim),
    r = sprintf("e <- simulation(dsim, create_strategy(ETF = asset_config('etf', 'bnh')), start_value = 2e5, liquidate = TRUE, tax = tax_profile(church_tax = 9, base_rate = 2, guenstigerpruefung = TRUE, income = income_tariff(%s, tariff = tax_tariff(year = %s))))\ne$tax_report", zve, y),
    py = sprintf("e = simlev.simulation(dsim, simlev.create_strategy(ETF=simlev.asset_config(asset_class='etf', trading='bnh')), start_value=2e5, liquidate=True, tax=simlev.tax_profile(church_tax=9, base_rate=2, guenstigerpruefung=True, income=simlev.income_tariff(%s, tariff=simlev.tax_tariff(year=%s))))\nresult = e['tax_report']", zve, y),
    jl = sprintf("e = SL.simulation(dsim, SL.create_strategy(ETF = SL.asset_config(\"etf\", \"bnh\")); start_value = 2e5, liquidate = true, tax = SL.tax_profile(; church_tax = 9, base_rate = 2, guenstigerpruefung = true, income = SL.income_tariff(%s; tariff = SL.tax_tariff(; year = %s))))\nresult = e[\"tax_report\"]", zve, y),
    print = FALSE)
}
WS <- function(z, y, zve) {
  list(z = z, inputs = list(Rw = Rw),
    r = sprintf("w <- withdrawal_simulation(Rw, withdrawal_rule('percent', rate = 6), start_value = 4e5, base_rate = 3, cost_basis = 30, tax = tax_profile(church_tax = 9, guenstigerpruefung = TRUE, income = income_tariff(%s, tariff = tax_tariff(year = %s))))\nw[c('spending', 'tariff_years')]", zve, y),
    py = sprintf("w = simlev.withdrawal_simulation(Rw, rule=simlev.withdrawal_rule(type='percent', rate=6), start_value=4e5, base_rate=3, cost_basis=30, tax=simlev.tax_profile(church_tax=9, guenstigerpruefung=True, income=simlev.income_tariff(%s, tariff=simlev.tax_tariff(year=%s))))\nresult = {'spending': w['spending'], 'tariff_years': w['tariff_years']}", zve, y),
    jl = sprintf("w = SL.withdrawal_simulation(Rw, SL.withdrawal_rule(\"percent\"; rate = 6); start_value = 4e5, base_rate = 3, cost_basis = 30, tax = SL.tax_profile(; church_tax = 9, guenstigerpruefung = true, income = SL.income_tariff(%s; tariff = SL.tax_tariff(; year = %s))))\nresult = (spending = w[\"spending\"], tariff_years = w[\"tariff_years\"])", zve, y),
    print = FALSE)
}
dsim <- data.frame(date = as.Date("2019-12-20") + 0:800, ETF = round(100 * 1.0005^(0:800), 4))
set.seed(166); Rw <- matrix(exp(rnorm(6 * 3, 0.05, 0.15)), 6)
TAB("tarifkern", "Tarifkern (core/tariff_core_impl.h) mit Tarifwährung DM, Tabellenstufen und Horner-Zwischenrundung in simulation() (Günstigerprüfung, Kirchensteuer) und withdrawal_simulation(); EUR-Tarif zum Vergleich", list(
  SIM("simulation_vz_2000", 2000, "0"), SIM("simulation_vz_2001", 2001, "9000"), SIM("simulation_vz_2002", 2002, "5000"),
  SIM("simulation_vz_2026", 2026, "15000"),
  WS("entnahme_vz_2000", 2000, "8000"), WS("entnahme_vz_2003", 2003, "20000"), WS("entnahme_vz_2026", 2026, "20000")))
ref_done()

# ══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
# fehler: Meldungen
# ══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
ref_init("tax_tariff", gruppe = "fehler")
ZC <- function(z, r, py, jl) list(z = z, r = r, py = paste0("result = ", py), jl = paste0("result = ", jl))
ZOK <- c("zone,7236,7200,10000,768.85,1990,0", "soli,972,,,5.5,20,")
TAB("tax_tariff_meldungen", "Meldungen von tax_tariff() zu year und den Zeilen waehrung und rundung, Sprungprüfung bei Stufen- und DM-Tarifen, tax_tariff_compare() und print(income = )", list(
  ZC("file_und_year", "tax_tariff('x.csv', year = 2020)", "simlev.tax_tariff(file='x.csv', year=2020)", 'SL.tax_tariff("x.csv"; year = 2020)'),
  ZC("year_1999", "tax_tariff(year = 1999)", "simlev.tax_tariff(year=1999)", "SL.tax_tariff(; year = 1999)"),
  ZC("year_2027", "tax_tariff(year = 2027)", "simlev.tax_tariff(year=2027)", "SL.tax_tariff(; year = 2027)"),
  ZC("year_bruch", "tax_tariff(year = 2020.5)", "simlev.tax_tariff(year=2020.5)", "SL.tax_tariff(; year = 2020.5)"),
  ZC("year_text", "tax_tariff(year = '2020')", "simlev.tax_tariff(year='2020')", 'SL.tax_tariff(; year = "2020")'),
  ZC("year_na", "tax_tariff(year = NA_real_)", "simlev.tax_tariff(year=float('nan'))", "SL.tax_tariff(; year = NaN)"),
  ZT("art_unbekannt", c(H, Z0, ZOK, "kurs,1.95583,,,,,"), "M01"),
  ZT("waehrung_doppelt", c(H, Z0, ZOK, "waehrung,1.95583,,,,,", "waehrung,1.95583,,,,,"), "M02"),
  ZT("kurs_0", c(H, Z0, ZOK, "waehrung,0,,,,,"), "M03"),
  ZT("kurs_text", c(H, Z0, ZOK, "waehrung,DM,,,,,"), "M04"),
  ZT("rundung_doppelt", c(H, Z0, ZOK, "rundung,36,18,,3,,", "rundung,36,18,,3,,"), "M05"),
  ZT("stufe_0", c(H, Z0, ZOK, "rundung,0,0,,3,,"), "M06"),
  ZT("stufe_bruch", c(H, Z0, ZOK, "rundung,36.5,0,,3,,"), "M07"),
  ZT("zuschlag_gleich_stufe", c(H, Z0, ZOK, "rundung,36,36,,3,,"), "M08"),
  ZT("zuschlag_negativ", c(H, Z0, ZOK, "rundung,36,-1,,3,,"), "M09"),
  ZT("zuschlag_leer", c(H, Z0, ZOK, "rundung,36,,,3,,"), "M10"),
  ZT("stellen_7", c(H, Z0, ZOK, "rundung,36,18,,7,,"), "M11"),
  ZT("stellen_text", c(H, Z0, ZOK, "rundung,36,18,,drei,,"), "M12"),
  ZT("stellen_bruch", c(H, Z0, ZOK, "rundung,36,18,,2.5,,"), "M13"),
  ZT("zone_kein_vielfaches", c(H, Z0, "zone,7235,7200,10000,768.85,1990,0", "soli,972,,,5.5,20,", "rundung,36,18,,3,,"), "M14"),
  ZT("sprung_ueber_stufe", c(H, Z0, "zone,7236,7000,10000,768.85,1990,0", "zone,9252,0,1,0,0.3,-2288.5", "soli,972,,,5.5,20,",
                             "rundung,36,18,,3,,"), "M15"),
  ZT("sprung_dm_ohne_stufe", c(H, Z0, "zone,10001,0,1,0,0.2,0", "soli,2000,,,5.5,20,", "waehrung,1.95583,,,,,"), "M16"),
  ZT("grenzsteuersatz_dm", c(H, Z0, "zone,10001,0,1,0,42,-420042", "soli,2000,,,5.5,20,", "waehrung,1.95583,,,,,"), "M17"),
  ZT("steuer_ueber_einkommen_dm", c(H, Z0, "zone,10001,0,1,0,0.2,50000", "soli,2000,,,5.5,20,", "waehrung,1.95583,,,,,"), "M18"),
  ZT("semikolon", gsub(",", ";", c(H, Z0, ZOK)), "M19"),
  ZT("soli_satz_dm", c(H, Z0, "zone,10001,10000,1,0,0.2,0", "soli,2000,,,155,20,", "waehrung,1.95583,,,,,"), "M20"),
  ZC("compare_x_logisch", "tax_tariff_compare(TRUE, 2026)", "simlev.tax_tariff_compare(True, 2026)", "SL.tax_tariff_compare(true, 2026)"),
  ZC("compare_y_liste", "tax_tariff_compare(2026, list())", "simlev.tax_tariff_compare(2026, [])", "SL.tax_tariff_compare(2026, Any[])"),
  ZC("compare_jahr_1990", "tax_tariff_compare(1990, 2026)", "simlev.tax_tariff_compare(1990, 2026)", "SL.tax_tariff_compare(1990, 2026)"),
  ZC("compare_income_negativ", "tax_tariff_compare(2025, 2026, income = c(1000, -1))",
     "simlev.tax_tariff_compare(2025, 2026, income=[1000, -1])", "SL.tax_tariff_compare(2025, 2026; income = [1000, -1])"),
  ZC("compare_income_na", "tax_tariff_compare(2025, 2026, income = c(1000, NA))",
     "simlev.tax_tariff_compare(2025, 2026, income=[1000, float('nan')])", "SL.tax_tariff_compare(2025, 2026; income = [1000, NaN])"),
  ZC("print_income_text", "print(tax_tariff(), income = 'a')", "simlev.tax_tariff().format(income='a')",
     'SL.format_SimLevTaxTariff(SL.tax_tariff(); income = "a")')))
ref_done()

# ══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
# ausgabe: Druck mit eigenen Beispielwerten
# ══════════════════════════════════════════════════════════════════════════════════════════════════════════════════
ref_init("tax_tariff", gruppe = "ausgabe")
ZD <- function(z, y, inc_r, inc_py, inc_jl)
  list(z = z, print = FALSE,
       r = sprintf("x <- tax_tariff(year = %s)\nx$file <- 'F'\ncapture.output(print(x, income = %s))", y, inc_r),
       py = sprintf("x = simlev.tax_tariff(year=%s)\nx.file = 'F'\nresult = x.format(income=%s).split('\\n')", y, inc_py),
       jl = sprintf("x = SL.tax_tariff(; year = %s)\nx[\"file\"] = \"F\"\nresult = String.(split(SL.format_SimLevTaxTariff(x; income = %s), \"\\n\"))", y, inc_jl))
TAB("tax_tariff_druck", "print(tax_tariff(year = ), income = ): Formeln, Grundfreibetrag, Spitzensteuersatz, Soli in Worten und eigene Beispielwerte (0, gebrochene Euro, Zonengrenzen, große Einkommen), ohne Beispielwerte", list(
  ZD("vz_2000_grenzen", 2000, "c(0, 13499 / 1.95583, 13500 / 1.95583, 13554 / 1.95583, 114642 / 1.95583, 1e6)",
     "[0, 13499 / 1.95583, 13500 / 1.95583, 13554 / 1.95583, 114642 / 1.95583, 1e6]",
     "[0, 13499 / 1.95583, 13500 / 1.95583, 13554 / 1.95583, 114642 / 1.95583, 1e6]"),
  ZD("vz_2001_gebrochen", 2001, "c(7205.5, 14093 / 1.95583, 30000.25)", "[7205.5, 14093 / 1.95583, 30000.25]", "[7205.5, 14093 / 1.95583, 30000.25]"),
  ZD("vz_2015_zahl", 2015, "45000", "45000", "45000"),
  ZD("vz_2026_ohne", 2026, "NULL", "None", "nothing"),
  ZD("vz_2026_leer", 2026, "numeric(0)", "[]", "Float64[]")))
ref_done()
# seit 1.6.7: Einkommensteuer und Grenzsteuersatz direkt an Zonengrenzen, mit Tarifwährung (DM) und Rundungsstufe
# (Erwartung mit dem Stand vor dem Umzug der Tarifrechnung in den gemeinsamen Kern erzeugt)
ref_init("tarif", gruppe = "gleichlauf")
ZK <- function(z, y, zve)
  list(z = z, r = sprintf("t <- tax_tariff(year = %s); zz <- %s; list(vapply(zz, function(v) SimLev:::.tariff_income_tax(t, v), 0), vapply(zz, function(v) SimLev:::.tariff_marginal(t, v), 0))", y, zve[1]),
       py = sprintf("result = None\nfrom simlev import _tax_tariff as TT\nt = simlev.tax_tariff(year=%s); zz = %s\nresult = [np.array([TT._tariff_income_tax(t, v) for v in zz]), np.array([TT._tariff_marginal(t, v) for v in zz])]", y, zve[2]),
       jl = sprintf("result = nothing\nt = SL.tax_tariff(; year = %s); zz = %s\nresult = Any[[SL._tariff_income_tax(t, v) for v in zz], [SL._tariff_marginal(t, v) for v in zz]]", y, zve[3]))
GR00 <- "c(0, 13499 / 1.95583, 13500 / 1.95583, 13553.9 / 1.95583, 13554 / 1.95583, 17495 / 1.95583, 17496 / 1.95583, 114695 / 1.95583, 114696 / 1.95583, 1e6 + 0.5)"
GR26 <- "c(0, 12347, 12348, 12349.99, 17799, 17800, 69878, 69879, 277825, 277826, 5e5 + 0.25)"
pyv <- function(x) sub("^c\\(", "[", sub("\\)$", "]", x))
TAB("tarif_kern_raender", ".tariff_income_tax und .tariff_marginal an den Zonengrenzen: DM-Tarif mit Rundungsstufe (2000, 2001) und EUR-Tarif ohne (2026)", list(
  ZK("zonen_2000", 2000, c(GR00, pyv(GR00), pyv(GR00))),
  ZK("zonen_2001", 2001, c(GR00, pyv(GR00), pyv(GR00))),
  ZK("zonen_2026", 2026, c(GR26, pyv(GR26), pyv(GR26)))))
ref_done()
# seit 1.6.7: x nach § 32a, Soli und Beispielwerte direkt mit Tarifwährung (DM), Tabellenstufen und EUR; Tarifvergleich
# DM gegen EUR (Erwartung mit dem Stand vor dem Umzug der Tarifrechnung in den gemeinsamen Kern erzeugt)
ref_init("tarif", gruppe = "gleichlauf")
ZX <- function(z, y, zve)
  list(z = z, r = sprintf("t <- tax_tariff(year = %s); zz <- %s; list(vapply(zz, function(v) SimLev:::.tariff_x(t, v), 0), vapply(zz, function(v) SimLev:::.tariff_soli(t, SimLev:::.tariff_income_tax(t, v)), 0), vapply(zz / 3, function(v) SimLev:::.tariff_soli(t, v), 0))", y, zve[1]),
       py = sprintf("result = None\nfrom simlev import _tax_tariff as TT\nt = simlev.tax_tariff(year=%s); zz = %s\nresult = [np.array([TT._tariff_x(t, v) for v in zz]), np.array([TT._tariff_soli(t, TT._tariff_income_tax(t, v)) for v in zz]), np.array([TT._tariff_soli(t, v / 3) for v in zz])]", y, zve[2]),
       jl = sprintf("result = nothing\nt = SL.tax_tariff(; year = %s); zz = %s\nresult = Any[[SL._tariff_x(t, Float64(v)) for v in zz], [SL._tariff_soli(t, SL._tariff_income_tax(t, v)) for v in zz], [SL._tariff_soli(t, v / 3) for v in zz]]", y, zve[3]))
GX <- "c(0, 7235.5, 13499 / 1.95583, 13554 / 1.95583, 40000.4, 61131, 61132, 96409, 1e5 + 0.75, 3e6)"
TAB("tarif_x_soli_raender", ".tariff_x, .tariff_soli (auf die ESt und auf gebrochene Beträge) mit DM-Tarif (2000, 2001), Tabellenstufen in EUR (2002) und EUR ohne (2013, 2026)", list(
  ZX("x_soli_2000", 2000, c(GX, pyv(GX), pyv(GX))),
  ZX("x_soli_2001", 2001, c(GX, pyv(GX), pyv(GX))),
  ZX("x_soli_2002", 2002, c(GX, pyv(GX), pyv(GX))),
  ZX("x_soli_2013", 2013, c(GX, pyv(GX), pyv(GX))),
  ZX("x_soli_2026", 2026, c(GX, pyv(GX), pyv(GX))),
  list(z = "vergleich_2000_2026", r = "tax_tariff_compare(tax_tariff(year = 2000), tax_tariff(year = 2026), income = c(0, 8000, 30000.5, 2e5))$table",
       py = "result = None\nresult = simlev.tax_tariff_compare(simlev.tax_tariff(year=2000), simlev.tax_tariff(year=2026), income=[0, 8000, 30000.5, 2e5])['table']",
       jl = "result = nothing\nresult = SL.tax_tariff_compare(SL.tax_tariff(; year = 2000), SL.tax_tariff(; year = 2026); income = [0, 8000, 30000.5, 2e5])[\"table\"]")))
ref_done()

ref_schreiben()

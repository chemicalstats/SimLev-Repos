# Sensitivity – Gegenstück zu r/R/stu_sensitivity.R und python/simlev/_stu_sensitivity.py
#
#  sensitivity_grid()         beliebige simulation()-Argumente im Raster
#  sensitivity_rebalancing()  Rebalancing-Frequenz, Versatz und Bänder
#  planning_lumpsum_vs_dca()           Einmalanlage gegen gestreckten Einstieg
#  series_leverage()         Hebelreihe aus einem Index (MSCI-Formel)
#  sensitivity_leverage()     Kennzahlen über den Hebel, optimaler Hebel

const PS = SimLev.ParamSearch

function _lev_check(fn, data, index, rate, expense, spread)
    SL.chk_df(data, fn, "data")
    index = SL.chk_name1(index, fn, "index")
    SL.chk_cols(data, ["date", index], fn)
    SL.chk_col_nofactor(data, "date", fn)   # seit 1.6.4 (bis 1.6.3 still in Text umgewandelt)
    SL.chk_col_nofactor(data, index, fn)
    SL.chk_col_type(data, index, fn, "numerisch")
    r1 = SL.chk_scalar(rate)
    if r1 isa Real && !(r1 isa Bool)
        SL.chk_num1(r1, fn, "rate")
    elseif r1 isa AbstractString && r1 in names(data)
        SL.chk_col_nofactor(data, r1, fn); SL.chk_col_type(data, r1, fn, "numerisch")
    else
        SL.chk_nofactor(rate, fn, "rate")
    end
    SL.chk_num1(expense, fn, "expense")
    SL.chk_num1(spread, fn, "spread")
    # seit 1.6.5: Datum ohne NA und aufsteigend, Index nach dem Auffüllen endlich und > 0, Zinsreihe ohne
    # Lücke (bis 1.6.4 Rohfehler bzw. still NaN, 0 oder negative Tagesabstände)
    if SL.nrow(data) > 0
        dt = OF._dates(_col(data, "date"), "data\$date")
        (any(ismissing, dt) || any(i -> dt[i] < dt[i-1], 2:length(dt))) && SL.chk_stop("e3.datum", fn)
        idx = OF._tofloat(SL.Backcast._fill_na(OF._tofloat(_col(data, String(index))), "locf"))
        bad = findfirst(z -> !(isfinite(z) && z > 0), idx)
        bad === nothing || SL.chk_stop("b2b.index_positiv", fn, String(index), bad)
        # seit 1.7.0 ohne Rückwärtsfüllen: vor dem ersten Datum bzw. Wert des Zinses kein Wert (Reihe dort NA, Hinweis);
        # danach keine Lücke (bis 1.6.6 galt davor der erste Wert)
        rt = _lev_rate(data, rate)
        k0 = findfirst(!isnan, rt)
        k0 === nothing && SL.chk_stop("a.mm_luecke", fn, "rate", SimLev.fmt_date(Int(OF._days(dt[1]))))
        miss = findnext(isnan, rt, k0)
        miss === nothing || SL.chk_stop("a.mm_luecke", fn, "rate", SimLev.fmt_date(Int(OF._days(dt[miss]))))
        k0 > 1 && SL.Dependence.message(SL.chk_msg("kal.stufe_vor", fn, "rate", SimLev.fmt_date(Int(OF._days(dt[k0]))),
                                                   SimLev.fmt_date(Int(OF._days(dt[1])))))
    end
    return index
end

# Zins als Einzelwert wie R `c(rate)`: ein benannter Vektor der Länge 1 (Datum => Zins) bleibt benannt und gilt erst
# ab diesem Datum (davor NA, wie in R und Python)
_lev_scalar(rate) = rate isa SL.RVector && rate.names !== nothing ? rate : SL.chk_scalar(rate)

# Zins je Zeile ohne Rückwärtsfüllen (seit 1.7.0) und erste Zeile mit Zins (davor rechnet die Hebelreihe nicht)
function _lev_rate(data, rate)
    rt = OF._tofloat(PS._vec(SL.Backcast._resolve_series(_lev_scalar(rate), data, "rate"; vorher = false)))
    return length(rt) == 1 && SL.nrow(data) != 1 ? fill(rt[1], SL.nrow(data)) : rt
end

# ═════════════════════════════════════════════════════════════════════════════
# Hebel
# ═════════════════════════════════════════════════════════════════════════════

_col(data, k) = data isa SL.RFrame ? data[k] : OF._lget(data, k)

"""
    series_leverage(data, index; leverage = 2, rate = 0, expense = 0, spread = 0, start = 100)

Gehebelte Reihe aus einem Index erzeugen (täglich zurückgesetzt, MSCI-Formel plus Kosten).

Bildet eine täglich zurückgesetzte Hebelreihe (Niveau) nach der MSCI-Formel plus Fondskosten (wie die
Ticker-Parameter L, E, SP und FR bei testfol.io): r = L x + (1 - L) i T/360 - TER· T/365 - s· m(L) T/360 mit
Indexrendite x, Kalendertagen T seit der Vorzeile, m(L) = max(L-1, 0) + max(-L, 0) und i, TER, s als Anteil
(Prozentangabe / 100); der Zins gilt für den Tag der Rendite. Das Ergebnis kann als Kursspalte in
`simulation()` dienen; für die Anpassung an ein echtes Produkt siehe `backcast_fit()`.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` und der Indexspalte.
  Seit 1.6.4 mindestens eine Datenzeile (vorher ergab R bei 0 Zeilen still 100).
  Seit 1.6.5 muss `date` aufsteigend und ohne NA sein.
- `index`: Spaltenname des Index (Niveau, nicht Rendite; Lücken werden mit dem letzten Wert gefüllt).
  Seit 1.7.0 rechnet die Reihe nur an den Handelstagen des Index (Attribut filled der Spalte bzw. Regel auto der
  Indikatoren): an Tagen ohne Handel steht der Vorwert, Zins und Kosten laufen über die Kalendertage seit dem letzten
  Handelstag. `sensitivity_leverage()` übergibt diese Handelstage als filled an `simulation()`; ein Knock-out ändert
  den Kalender nicht.
  Seit 1.6.4 geprüft: Zahlenspalte in data (kein Faktor). Seit 1.6.5 nach dem Auffüllen endlich und > 0 (sonst
  Fehler mit Zeile).
- `leverage`: Hebel L als Zahl (Standard 2; negativ für Short).
- `rate`: Finanzierungszins in Prozent p. a. (Standard 0): Skalar, Spaltenname, Vektor der Länge `nrow(data)`,
  `data.frame(date, value)` oder benannter Vektor mit Datumsnamen.
  Seit 1.6.5 ohne fehlende Werte (Lücke ist ein Fehler).
  Seit 1.7.0 gilt der Zins erst ab seinem ersten Datum bzw. Wert (kein Rückwärtsfüllen, Hinweis): davor ist
  die Reihe NA, der Startwert steht in der ersten Zeile mit Zins; bis 1.6.6 galt davor der erste Wert.
- `expense`: TER in Prozent p. a. (Standard 0).
- `spread`: Spread auf den finanzierten bzw. leerverkauften Anteil m(L) in Prozent p. a. (Standard 0).
- `start`: Startwert der Reihe in der ersten Zeile (Standard 100).
  Seit 1.6.4 eine Zahl > 0.

# Rückgabe
Numerischer Vektor (Niveau, Länge `nrow(data)`); fällt eine Tagesrendite auf -100 Prozent oder darunter,
bleibt die Reihe ab dort bei 0.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1500
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["idx"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["zins"] = fill(2.0, n)
d["l2"] = series_leverage(d, "idx"; leverage = 2, rate = "zins", expense = 0.6, spread = 0.3)
println(d["l2"][end])
```
"""
function series_leverage(data, index; leverage = 2, rate = 0, expense = 0, spread = 0, start = 100)
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    data, _o = SimLev.DataPrep._sl_sort_rows(data, "series_leverage")
    _o === nothing || return SimLev.DataPrep._sl_zurueck(series_leverage(data, index; leverage = leverage, rate = rate, expense = expense, spread = spread, start = start), _o)
    index = _lev_check("series_leverage", data, index, rate, expense, spread)   # seit 1.6.4
    SL.nrow(data) == 0 && SL.chk_stop("zeilen_keine", "series_leverage", "data")   # seit 1.6.4 (bis 1.6.3 R 100)
    leverage = SL.chk_num1(leverage, "series_leverage", "leverage")
    start = SL.chk_num1(start, "series_leverage", "start"; lo = 0, lo_open = true)
    rate, expense, spread = _lev_scalar(rate), SL.chk_scalar(expense), SL.chk_scalar(spread)
    dts = Float64[OF._days(v) for v in OF._dates(_col(data, "date"), "data\$date")]
    return _lev_reihe(data, index, leverage, rate, expense, spread, start, _lev_handel("series_leverage", data, index))
end

"Handelstage des Index (seit 1.7.0): Attribut filled der Spalte bzw. Regel auto der Indikatoren (Hinweise wie dort); R `.lev_handel`."
function _lev_handel(fn, data, index)
    dts = Float64[OF._days(v) for v in OF._dates(_col(data, "date"), "data\$date")]
    mask, _, _ = SL.Indicators._spalte_maske(fn, String(index), OF._tofloat(_col(data, String(index))), data, dts, "auto")
    return Bool[v != 0 for v in mask]
end

"""
Hebelreihe im Kern (sl_idx_leverage, core/slc_kon_idx.cpp): Lücken des Index per LOCF, Tagesrendite, Knock-out; seit 1.7.0
nur an den Handelstagen `hd` des Index (dazwischen der Vorwert, Kosten über die Kalendertage seit dem letzten); R
`.lev_reihe`.
"""
function _lev_reihe(data, index, leverage, rate, expense, spread, start, hd)
    dts = Float64[OF._days(v) for v in OF._dates(_col(data, "date"), "data\$date")]
    # seit 1.7.0 ohne Rückwärtsfüllen: Reihe erst ab der ersten Zeile mit Zins (davor NA, Startwert dort)
    rt = _lev_rate(data, rate)
    v = fill(NaN, length(dts))
    k0 = findfirst(!isnan, rt)
    k0 === nothing && return v
    z = k0:length(dts)
    x = OF._tofloat(_col(data, String(index)))
    v[z] = SL.SLib.idx_leverage(x[z], dts[z], rt[z], Int32[h ? 1 : 0 for h in hd[z]], Float64(leverage), Float64(expense),
                                Float64(spread), Float64(start))
    return v
end

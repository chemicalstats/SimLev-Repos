# Signals – Gegenstück zu r/R/signals.R und python/simlev/signals.py
#
# Jeder Baustein nimmt eine Kursreihe und liefert `RList(buy, sell)` mit
# logischen Vektoren gleicher Länge (NA → false), das Format für
# `signal = df -> ...` in bootstrap_study() und param_search(). Fenster zählen
# in Zeilen. In simulation(): Kauf nur, wenn das Asset nicht gehalten wird und
# `buy` wahr ist; Verkauf, wenn es gehalten wird und `sell` wahr ist.
module Signals

import ..SimLev
using ..SimLev: RList, RVector, NA
using Dates

export signal_sma, signal_ema, signal_crossover, signal_momentum, signal_drawdown,
       signal_volatility, signal_combine, signal_threshold, signal_cross

const DP = SimLev.DataPrep
const SC = SimLev.SignalsCore

_asint(n) = Int(trunc(Float64(n)))

using ..SimLev: chk_num1, chk_scalar, chk_stop
const _IMAX = 2147483647

"""Kursreihe prüfen (seit 1.6.4; R: .sig_x): numerischer Vektor (keine Matrix, keine
Tabelle, kein Text, keine Wahrheitswerte; leer erlaubt; nur NA (missing) zählt als Zahlenvektor)."""
function _sig_x(x, fn)
    @nospecialize
    SimLev.chk_nofactor(x, fn, "x")
    v = x isa RVector ? x.values : x
    ok = if v isa Real
        !(v isa Bool)
    elseif v isa AbstractVector && !(v isa AbstractVector{<:Pair})
        all(e -> e === missing || (e isa Real && !(e isa Bool)), v)
    else
        false
    end
    ok || chk_stop("zahlen", fn, "x")
    return nothing
end

"Fenster bzw. Verzögerung: ganze Zahl >= lo bis zur R-Ganzzahlgrenze (seit 1.6.4; bis 1.6.3 abgeschnitten)."
_sig_win(x, fn, arg; lo = 1, null_ok = false) =
    SimLev.chk_int1(chk_num1(x, fn, arg; lo = lo, hi = _IMAX, null_ok = null_ok), fn, arg; lo = lo, null_ok = null_ok)

"Rollierender Mittelwert (Fenster `n` inkl. aktueller Zeile; NA bei fehlendem Wert im Fenster)."
_roll_mean(x, n) = SC.roll_mean_core(DP._as_numeric(x), _asint(n))

"Rollierende Varianz (Populationsform, Zwei-Pass)."
_roll_var(x, n) = (v = DP._as_numeric(x); SC.roll_cov_core(v, v, _asint(n)))

"Rollierende Kovarianz (Populationsform, Zwei-Pass)."
_roll_cov(x, y, n) = SC.roll_cov_core(DP._as_numeric(x), DP._as_numeric(y), _asint(n))

"""
    _ema(x, n)

Exponentieller gleitender Durchschnitt (Glättung 2/(n+1), Start mit dem
einfachen Mittel der ersten `n` Werte); davor NA.
"""
# Hinweis bei fehlenden Kursen für den exponentiellen Durchschnitt (seit 1.6.5)
function _sig_ema_na(x, fn)
    i = findfirst(isnan, x)
    i === nothing || @warn SimLev.chk_msg("b2.ema_na", fn, i)
    nothing
end

"""
Einfacher bzw. exponentieller Durchschnitt über den Indikatorkern (`indicator_ma`, sma bzw. ema mit Start als SMA;
seit 1.6.6, R `.sig_kern_ma`).
"""
function _sig_kern_ma(x::Vector{Float64}, n, ema::Bool)
    par = Float64[Float64(n), NaN, ema ? 1.0 : NaN, NaN, NaN, NaN, NaN]
    out, _ = SimLev.Indicators._run(5, ema ? 4 : 1, x, nothing, nothing, par, 1)
    return vec(out)   # eine Ausgabe: der Puffer selbst, ohne Kopie
end

"SMA der Signale (seit 1.6.6 über den Indikatorkern; dieselben Bits wie `_roll_mean`; R `.sig_sma`)."
_sig_sma(x, n) = _sig_kern_ma(convert(Vector{Float64}, DP._as_numeric(x)), n, false)

"""
EMA der Signale (seit 1.6.6 von der ersten vorhandenen Zeile bis vor den nächsten fehlenden Wert, danach NA; mit
unendlichen Kursen wie `_ema`; seit 1.6.7 im Kern, research_vec op 62 Art 0; R `.sig_ema`).
"""
function _sig_ema(x, n)
    x = convert(Vector{Float64}, DP._as_numeric(x))
    return _tsp_rv(0, x, Float64[Float64(n), 0], length(x))
end

# seit 1.6.5: führende NA werden übersprungen (Start mit dem SMA der ersten n vorhandenen Werte); seit 1.6.7 im Kern
# (research_vec op 62 Art 0)
function _ema(x, n)
    x = DP._as_numeric(x)
    return _tsp_rv(0, x, Float64[_asint(n), 1], length(x))
end

"""Übrige Rechnungen von signals, tactical, planning und tax_tariff im Kern (seit 1.6.7, research_vec op 62; Arten in
`core/research_core_impl.h`)."""
_tsp_rv(art, x, par, nout) = SC.research_vec(62, Float64[Float64(v) for v in x], Float64[art; Float64[Float64(p) for p in par]],
                                             nout)

_lglvec(v) = v isa AbstractVector ? v : [v]

"""
    _sig_out(buy, sell, lag = 0)

Signale um `lag` Zeilen verzögern und NA durch `false` ersetzen.
"""
function _sig_out(buy, sell, lag = 0)
    # seit 1.6.4: lag >= Länge ergibt nur false; seit 1.6.7 im Kern (sl_sig_run)
    tf(v) = Bool[!(e === missing || e === nothing || (e isa AbstractFloat && isnan(e))) && Bool(e) for e in _lglvec(v)]
    b, s = SimLev.SLib.sig_run(nothing, tf(buy), tf(sell), max(_asint(lag), 0))
    return RList("buy" => b, "sell" => s)
end

"""
Eingabe der Signale (seit 1.6.6; R `.sig_in_head`): Vektor `x` oder Tabelle `data` mit Spalte
`column`. Rückgabe (Kurse, Tabelle ja/nein, Tabelle als RFrame bzw. `nothing`).
"""
function _sig_in_head(fn, x, data, column; extra = nothing)
    # seit 1.6.6 auch die Tabelle als erstes Argument (wie indicator_*): dann gilt sie als data
    if x isa SimLev.RFrame
        data === nothing || chk_stop("i1a.x_data", fn)
        data, x = x, nothing
    end
    if data === nothing
        x === nothing && chk_stop("fehlt", fn, "x")
        _sig_x(x, fn)
        column === nothing || chk_stop("m2.column_vektor", fn)
        return (x = DP._as_numeric(x), tab = false, data = nothing, zeile = nothing, data0 = nothing, folge = nothing)
    end
    x === nothing || chk_stop("i1a.x_data", fn)
    SimLev.chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    column === nothing && chk_stop("m2.column", fn)
    SimLev.chk_name1(column, fn, "column")
    column = String(chk_scalar(column))
    SimLev.chk_cols(data, ["date", column], fn)
    DP._e5_numcols(data, [column], fn)
    # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); buy/sell in der Folge von data (_sig_aus)
    data, folge = DP._sl_sort_rows(data, fn)
    xv, d1, zeile = DP._as_numeric(data[column]), data, nothing
    # seit 1.6.7 Rolle "stufe" (series_roles): Fenster und lag in Kalendertagen über das Kalenderraster des Kerns
    # (sl_kal_raster; Wert gilt bis zum nächsten, davor NA), Ergebnis an den Zeilen (_sig_aus); stehen Tage doppelt,
    # zählen die Zeilen mit dem Vorwert in Lücken (R .sig_in_head)
    if DP._rolle(data, column) == "stufe" && SimLev.nrow(data) > 0
        IN = SimLev.Indicators
        day = IN._tage(DP._e5_data_dates(data, fn, fn * ": data\$date"))
        sp = [column]
        if extra isa AbstractString && extra != column && extra in names(data) && DP._is_numeric_col(data[extra])
            push!(sp, String(extra))
        end
        rr = SimLev.SLib.kal_raster(Vector{Float64}(day), [Vector{Float64}(DP._as_numeric(data[k])) for k in sp])
        if rr !== nothing
            z, XG, tage = rr
            d1 = SimLev.RFrame(vcat(["date"], sp), AbstractVector[DP._as_dates(tage), XG...]; nrow = length(tage))
            SimLev.attrs(d1)["roles"] = RVector(["stufe"]; names = [column])
            xv, zeile = XG[1], z
        else
            xv = SimLev.SLib.kal_spalte(Vector{Float64}(xv), 2; rolle = 1)
        end
    end
    return (x = xv, tab = true, data = d1, zeile = zeile, data0 = data, folge = folge)
end

"""
Ergebnis an den Zeilen von data (Rolle "stufe": Rastertage der Zeilen) und lag in Handelstagen der Spalte `lag_column`
(seit 1.6.7; Handelstage wie die Indikatoren im Modus auto, Regel "nur mit Wert"; R `.sig_aus`).
"""
function _sig_aus(inp, res, lag = 0, lag_column = nothing)
    if inp.zeile !== nothing
        res = RList("buy" => Bool[res["buy"][z] for z in inp.zeile], "sell" => Bool[res["sell"][z] for z in inp.zeile])
    end
    fo = get(inp, :folge, nothing)
    lag_column === nothing && return DP._sl_zurueck(res, fo)
    IN = SimLev.Indicators
    d0 = inp.data0
    lc = String(chk_scalar(lag_column))
    day = IN._tage(DP._e5_data_dates(d0, "signal", "data\$date"))
    mk, _, _ = IN._mask(Vector{Float64}(DP._as_numeric(d0[lc])), IN._filled(d0, lc, day), day, IN._MASK["auto"],
                        IN._HANDEL["wert"])
    m = Bool[v != 0 for v in mk]
    b = Vector{Bool}(res["buy"]); s = Vector{Bool}(res["sell"])
    bb, ss = SimLev.SLib.sig_run(m, b[m], s[m], _asint(lag))
    return DP._sl_zurueck(RList("buy" => bb, "sell" => ss), fo)
end

"""
`lag_column` prüfen (seit 1.6.7; R `.sig_lag_pruefen`): nur mit Tabelle, Name einer Zahlenspalte von data; Rückgabe:
lag für den Kern (0, wenn lag in den Handelstagen von `lag_column` zählt). Seit 1.6.7 nach den Prüfungen ein Hinweis
bei `lag = 0` (Handel zum Schlusskurs des Signals; die Zahlen ändern sich nicht).
"""
function _sig_lag_pruefen(fn, inp, lag, lag_column)
    if lag_column !== nothing
        inp.tab || chk_stop("kal.lag_column", fn)
        SimLev.chk_name1(lag_column, fn, "lag_column")
        lc = String(chk_scalar(lag_column))
        SimLev.chk_cols(inp.data0, [lc], fn)
        DP._e5_numcols(inp.data0, [lc], fn)
    end
    lag == 0 && DP.message(SimLev.chk_msg("k.lag0", fn))
    return lag_column === nothing ? lag : 0
end

"Maske je Zeile (`nothing` = alle Zeilen) und ppy der Handelstage (NaN ohne Datum); Hinweis bei Vektoren (R `.sig_in_mask`)."
function _sig_in_mask(fn, xv, tab, trading, data, column; mit_muster::Bool = false)
    IN = SimLev.Indicators
    xv = Vector{Float64}(xv)
    if tab
        trading === nothing || chk_stop("i1a.trading_tabelle", fn)
        day = SimLev.nrow(data) > 0 ? IN._tage(DP._e5_data_dates(data, fn, fn * ": data\$date")) : Float64[]
        col = String(chk_scalar(column))
        # seit 1.6.7 Rolle "stufe": alle Tage mit Wert (Kalenderraster aus _sig_in_head), ohne Hinweise
        if DP._rolle(data, col) == "stufe"
            mask, _, ppy = IN._mask(xv, nothing, day, IN._MASK["all"], IN._HANDEL["wert"])
            mk = Bool[v != 0 for v in mask]
            return mit_muster ? (mk, ppy, nothing) : (mk, ppy)
        end
        # seit 1.6.7 ist eine Zeile ohne Kurs (NA, NaN) kein Handelstag (Regel "nur mit Wert"), mit Hinweis
        mask, cn, ppy = IN._mask(xv, IN._filled(data, col, day), day, IN._MASK["auto"], IN._HANDEL["wert"])
        # seit 1.6.6 Hinweis bei auffällig vielen Werktagen mit unverändertem Kurs (ruhige Reihe; Ergebnis unverändert)
        # seit 1.6.7 Werktage und Bedingung im Kern (research_vec op 62 Art 1); nur für eine Spalte ohne Rolle
        k = cn[3]
        h = _tsp_rv(1, day, Float64[0, k, 0, 0], 3)
        (h[1] == 1 && DP._rolle(data, col) === nothing) &&
            DP.message(SimLev.chk_msg("bs.hinweis_ruhig", fn, col, k, Int(h[2])))
        cn[6] > 0 && DP.message(SimLev.chk_msg("i1a.hinweis_ohne_kurs", fn, col, cn[6]))
        mk = Bool[v != 0 for v in mask]
        return mit_muster ? (mk, ppy, nothing) : (mk, ppy)
    end
    if trading !== nothing
        t = IN._logical(trading, length(xv))
        t === nothing && chk_stop("i1a.trading", fn)
        tt = Bool[v for v in t]
        return mit_muster ? (tt, NaN, nothing) : (tt, NaN)
    end
    _, cn, _ = IN._mask(xv, nothing, nothing, IN._MASK["vektor"])
    # seit 1.6.7 Bedingung im Kern (research_vec op 62 Art 1)
    h = _tsp_rv(1, Float64[], Float64[1, 0, cn[4], cn[5]], 3)
    h[1] == 1 && DP.message(SimLev.chk_msg("i1a.hinweis_muster", fn, cn[4], cn[5]))
    # muster: Wochenendmuster erkannt (true), sicher keins (false, ab 4 Wochen), sonst nothing
    return mit_muster ? (nothing, NaN, isnan(h[3]) ? nothing : h[3] == 1) : (nothing, NaN)
end

# Seit 1.6.7 im Kern (sl_sig_signal, core/slc_sig.cpp; R .sig_kern): Bedingungen der Art auf den Handelstagen (x, y:
# Werte der Handelstage, par: Schwellen), lag in Handelstagen, dann auf alle Zeilen fortgeschrieben (vor dem ersten
# Handelstag false). _sig_tage: Werte der Handelstage (mask nothing = alle Zeilen)
_sig_tage(x, mask) = mask === nothing ? convert(Vector{Float64}, x) : convert(Vector{Float64}, x[mask])
function _sig_kern(art, mask, lag, x, y, par)
    b, s = SimLev.SLib.sig_signal(art, mask, convert(Vector{Float64}, x), y, Float64[Float64(p) for p in par], _asint(lag))
    return RList("buy" => b, "sell" => s)
end

"""
    signal_sma(x, n = 200; band = 0, lag = 0, trading = nothing, data = nothing, column = nothing,
               lag_column = nothing)

Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen.

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `x`: Numerischer Vektor mit Kursniveaus (z. B. `df["eu"]`); seit 1.6.6 auch die Tabelle (wie `data`, Spalte über
  `column`; wie bei `indicator_*`).
  Seit 1.6.6: `trading` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA, ein Wert je
  Zeile (z. B. `series_trading_days(data, "spx")`); oder statt `x` eine Tabelle `data` mit Kursspalte `column`
  (Handelstage wie bei den Indikatoren: Attribut `filled` aus `series_align()`, ohne `filled` bei Kalendertagsdaten
  mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage). Dann zählen Fenster, `lag` und Renditen in
  Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor falsch). Ohne beides zählt jede
  Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit Hinweis).
- `n`: Fensterlänge in Zeilen (Standard: 200 bei `signal_sma` und `signal_ema`, 250 bei `signal_momentum`, 20
  bei `signal_volatility`).
- `band`: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
  `signal_momentum` und `signal_volatility` in Prozentpunkten um `threshold`.
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`. Seit 1.7.0 zählen Fenster und `lag` bei einer Spalte `column` mit der Rolle
  `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten,
  gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von
  `data`.
  Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
  kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht
  trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit `lag = 0` im Median 5,5
  Prozentpunkte über `lag = 1`. Empfohlen ist `lag = 1` (Handel am Folgetag wie in `tactical_simulation()`); seit
  1.7.0 gibt `lag = 0` einen Hinweis, die Zahlen bleiben gleich.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt (Handelstage wie bei
  den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` =
  Handelstage von `column`.
- `trading`: Seit 1.6.6: nur bei einem Vektor `x`: Handelstage als logischer Vektor ohne NA, ein Wert je Zeile (z.
  B. `series_trading_days(data, "spx")`). Gerechnet wird nur auf den Handelstagen (Fenster, `lag` und Rendite in
  Handelstagen), an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor `false`). Standard `nothing`:
  alle Zeilen.
- `data`, `column`: Seit 1.6.6: Tabelle mit Spalte `date` und der Kursspalte `column` statt `x`. Handelstage wie bei
  den Indikatoren: Attribut `filled` aus `series_align`, ohne `filled` bei Kalendertagsdaten mit Sonntagszeilen Tage
  mit unverändertem Kurs keine Handelstage, seit 1.7.0 auch Zeilen ohne Kurs (`NaN`; Hinweis mit Spalte und Zahl);
  Rechnung wie bei `trading`. Ergebnis eine Zeile je Zeile von `data`. Seit 1.7.0 zählen Fenster und `lag` bei einer
  Spalte mit der Rolle `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag
  bis zum nächsten, gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt
  an den Zeilen von `data`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`). Seit 1.7.0 ergibt ein Gleichstand
von Kurs und Mittel (relativ höchstens 1e-12 auseinander, z. B. auf einem konstanten Kurs) weder ein Kauf- noch ein
Verkaufssignal: der Zustand bleibt, auf einer von Beginn an konstanten Reihe also der Startzustand des
verwendenden Bausteins (`simulation`: ohne Bestand, das Geld wartet auf das Kaufsignal; `signal_state`: `initial`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1000
d = RFrame("date" => Date(2018, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(rng, n))
s = signal_sma(d["A"], 200; band = 1, lag = 1)
d["buy"] = s["buy"]; d["sell"] = s["sell"]
res = simulation(d, create_strategy(A = asset_config("etf", "signal"; signal_buy = "buy", signal_sell = "sell")))
println(res["buys"], " ", res["sells"])
```
"""
function signal_sma(x = nothing, n_ = nothing; n = 200, band = 0, lag = 0, trading = nothing, data = nothing,
                    column = nothing, lag_column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_sma"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    n = _sig_win(n, fn, "n"); band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    return _sig_aus(inp, _sig_kern("band", mask, lk, x, _sig_sma(x, n), (band,)), lag, lag_column)
end

"""
    signal_ema(x, n_ = nothing; n = 200, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing,
               lag_column = nothing)

Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2/(n+1)).

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `x`: Numerischer Vektor mit Kursniveaus (z. B. `df["eu"]`); seit 1.6.6 auch die Tabelle (wie `data`, Spalte über
  `column`; wie bei `indicator_*`).
  Seit 1.6.6: `trading` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA, ein Wert je
  Zeile (z. B. `series_trading_days(data, "spx")`); oder statt `x` eine Tabelle `data` mit Kursspalte `column`
  (Handelstage wie bei den Indikatoren: Attribut `filled` aus `series_align()`, ohne `filled` bei Kalendertagsdaten
  mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage). Dann zählen Fenster, `lag` und Renditen in
  Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor falsch). Ohne beides zählt jede
  Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit Hinweis).
- `n`: Fensterlänge in Zeilen (Standard: 200 bei `signal_sma` und `signal_ema`, 250 bei `signal_momentum`, 20
  bei `signal_volatility`).
- `band`: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
  `signal_momentum` und `signal_volatility` in Prozentpunkten um `threshold`.
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`. Seit 1.7.0 zählen Fenster und `lag` bei einer Spalte `column` mit der Rolle
  `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten,
  gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von
  `data`.
  Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
  kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht
  trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit `lag = 0` im Median 5,5
  Prozentpunkte über `lag = 1`. Empfohlen ist `lag = 1` (Handel am Folgetag wie in `tactical_simulation()`); seit
  1.7.0 gibt `lag = 0` einen Hinweis, die Zahlen bleiben gleich.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt (Handelstage wie bei
  den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` =
  Handelstage von `column`.
- `trading`, `data`, `column`: Eingabeform und Handelstage wie bei `signal_sma`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`). Seit 1.7.0 ergibt ein Gleichstand
von Kurs und Mittel (relativ höchstens 1e-12 auseinander, z. B. auf einem konstanten Kurs) weder ein Kauf- noch ein
Verkaufssignal: der Zustand bleibt, auf einer von Beginn an konstanten Reihe also der Startzustand des
verwendenden Bausteins (`simulation`: ohne Bestand, das Geld wartet auf das Kaufsignal; `signal_state`: `initial`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Random
x = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(MersenneTwister(1), 1000))
println(sum(signal_ema(x; n = 200, band = 1)["buy"]))
```
"""
function signal_ema(x = nothing, n_ = nothing; n = 200, band = 0, lag = 0, trading = nothing, data = nothing,
                    column = nothing, lag_column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_ema"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    n = _sig_win(n, fn, "n"); band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    _sig_ema_na(x, fn)
    return _sig_aus(inp, _sig_kern("band", mask, lk, x, _sig_ema(x, n), (band,)), lag, lag_column)
end

"""
    signal_crossover(x, fast = 50, slow = 200; type = "sma", band = 0, lag = 0, trading = nothing, data = nothing,
                     column = nothing, lag_column = nothing)

Schneller über langsamem Durchschnitt.

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `x`: Numerischer Vektor mit Kursniveaus (z. B. `df["eu"]`); seit 1.6.6 auch die Tabelle (wie `data`, Spalte über
  `column`; wie bei `indicator_*`).
  Seit 1.6.6: `trading` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA, ein Wert je
  Zeile (z. B. `series_trading_days(data, "spx")`); oder statt `x` eine Tabelle `data` mit Kursspalte `column`
  (Handelstage wie bei den Indikatoren: Attribut `filled` aus `series_align()`, ohne `filled` bei Kalendertagsdaten
  mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage). Dann zählen Fenster, `lag` und Renditen in
  Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor falsch). Ohne beides zählt jede
  Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit Hinweis).
- `fast`, `slow`: Fensterlängen in Zeilen für den schnellen und den langsamen Durchschnitt (Standard 50 und
  200; `fast < slow`).
- `type`: Art der Durchschnitte bei `signal_crossover`: `"sma"` (Standard) oder `"ema"`.
- `band`: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
  `signal_momentum` und `signal_volatility` in Prozentpunkten um `threshold`.
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`. Seit 1.7.0 zählen Fenster und `lag` bei einer Spalte `column` mit der Rolle
  `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten,
  gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von
  `data`.
  Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
  kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht
  trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit `lag = 0` im Median 5,5
  Prozentpunkte über `lag = 1`. Empfohlen ist `lag = 1` (Handel am Folgetag wie in `tactical_simulation()`); seit
  1.7.0 gibt `lag = 0` einen Hinweis, die Zahlen bleiben gleich.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt (Handelstage wie bei
  den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` =
  Handelstage von `column`.
- `trading`, `data`, `column`: Eingabeform und Handelstage wie bei `signal_sma`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`). Seit 1.7.0 ergibt ein Gleichstand
von Kurs und Mittel (relativ höchstens 1e-12 auseinander, z. B. auf einem konstanten Kurs) weder ein Kauf- noch ein
Verkaufssignal: der Zustand bleibt, auf einer von Beginn an konstanten Reihe also der Startzustand des
verwendenden Bausteins (`simulation`: ohne Bestand, das Geld wartet auf das Kaufsignal; `signal_state`: `initial`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Random
x = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(MersenneTwister(1), 1000))
println(sum(signal_crossover(x, 50, 200)["buy"]))
```
"""
function signal_crossover(x = nothing, fast_ = nothing, slow_ = nothing; fast = 50, slow = 200, type = ("sma", "ema"),
                          band = 0, lag = 0, trading = nothing, data = nothing, column = nothing, lag_column = nothing)
    fast_ === nothing || (fast = fast_)
    slow_ === nothing || (slow = slow_)
    fn = "signal_crossover"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    fast = _sig_win(fast, fn, "fast"); slow = _sig_win(slow, fn, "slow")
    type_ = DP._match_arg(chk_scalar(type), ("sma", "ema"); fn = "signal_crossover", arg = "type")
    fast >= slow && chk_stop("b2b.m_signal_crossover")
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    type_ == "ema" && _sig_ema_na(x, fn)
    ma = type_ == "sma" ? _sig_sma : _sig_ema
    return _sig_aus(inp, _sig_kern("band", mask, lk, ma(x, fast), ma(x, slow), (band,)), lag, lag_column)
end

"""
    signal_momentum(x, n = 250; threshold = 0, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing,
                    lag_column = nothing)

Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold - band`.

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `x`: Numerischer Vektor mit Kursniveaus (z. B. `df["eu"]`); seit 1.6.6 auch die Tabelle (wie `data`, Spalte über
  `column`; wie bei `indicator_*`).
  Seit 1.6.6: `trading` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA, ein Wert je
  Zeile (z. B. `series_trading_days(data, "spx")`); oder statt `x` eine Tabelle `data` mit Kursspalte `column`
  (Handelstage wie bei den Indikatoren: Attribut `filled` aus `series_align()`, ohne `filled` bei Kalendertagsdaten
  mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage). Dann zählen Fenster, `lag` und Renditen in
  Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor falsch). Ohne beides zählt jede
  Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit Hinweis).
- `n`: Fensterlänge in Zeilen (Standard: 200 bei `signal_sma` und `signal_ema`, 250 bei `signal_momentum`, 20
  bei `signal_volatility`).
- `threshold`: Schwelle in Prozent: bei `signal_momentum` für die Rendite über `n` Zeilen (Standard 0), bei
  `signal_volatility` für die Volatilität in Prozent p. a. (Standard 25).
- `band`: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
  `signal_momentum` und `signal_volatility` in Prozentpunkten um `threshold`.
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`. Seit 1.7.0 zählen Fenster und `lag` bei einer Spalte `column` mit der Rolle
  `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten,
  gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von
  `data`.
  Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
  kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht
  trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit `lag = 0` im Median 5,5
  Prozentpunkte über `lag = 1`. Empfohlen ist `lag = 1` (Handel am Folgetag wie in `tactical_simulation()`); seit
  1.7.0 gibt `lag = 0` einen Hinweis, die Zahlen bleiben gleich.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt (Handelstage wie bei
  den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` =
  Handelstage von `column`.
- `trading`, `data`, `column`: Eingabeform und Handelstage wie bei `signal_sma`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Random
x = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(MersenneTwister(1), 1000))
println(sum(signal_momentum(x, 250)["buy"]))
```
"""
function signal_momentum(x = nothing, n_ = nothing; n = 250, threshold = 0, band = 0, lag = 0, trading = nothing,
                         data = nothing, column = nothing, lag_column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_momentum"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    n = _sig_win(n, fn, "n"); threshold = chk_num1(threshold, fn, "threshold")
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_aus(inp, _sig_kern("momentum", mask, lk, _sig_tage(xv, mask), nothing, (n, threshold, band)), lag,
                    lag_column)
end

"""
    signal_drawdown(x, sell_dd = 20, buy_dd = 10; window = nothing, lag = 0, trading = nothing, data = nothing,
                    column = nothing, lag_column = nothing)

Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf unter `buy_dd` Prozent.

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `x`: Numerischer Vektor mit Kursniveaus (z. B. `df["eu"]`); seit 1.6.6 auch die Tabelle (wie `data`, Spalte über
  `column`; wie bei `indicator_*`).
  Seit 1.6.6: `trading` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA, ein Wert je
  Zeile (z. B. `series_trading_days(data, "spx")`); oder statt `x` eine Tabelle `data` mit Kursspalte `column`
  (Handelstage wie bei den Indikatoren: Attribut `filled` aus `series_align()`, ohne `filled` bei Kalendertagsdaten
  mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage). Dann zählen Fenster, `lag` und Renditen in
  Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor falsch). Ohne beides zählt jede
  Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit Hinweis).
- `sell_dd`, `buy_dd`: Abstand zum Hoch in Prozent (positiv, 20 = 20 % unter dem Hoch); `buy_dd` darf nicht
  größer als `sell_dd` sein (Standard 20 und 10).
- `window`: Fenster in Zeilen für das rollierende Hoch (Standard `nothing` = laufendes Hoch seit Beginn).
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`. Seit 1.7.0 zählen Fenster und `lag` bei einer Spalte `column` mit der Rolle
  `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten,
  gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von
  `data`.
  Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
  kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht
  trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit `lag = 0` im Median 5,5
  Prozentpunkte über `lag = 1`. Empfohlen ist `lag = 1` (Handel am Folgetag wie in `tactical_simulation()`); seit
  1.7.0 gibt `lag = 0` einen Hinweis, die Zahlen bleiben gleich.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt (Handelstage wie bei
  den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` =
  Handelstage von `column`.
- `trading`, `data`, `column`: Eingabeform und Handelstage wie bei `signal_sma`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Random
x = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(MersenneTwister(1), 1000))
println(sum(signal_drawdown(x, 20, 10)["sell"]))
```
"""
function signal_drawdown(x = nothing, sell_dd_ = nothing, buy_dd_ = nothing; sell_dd = 20, buy_dd = 10, window = nothing,
                         lag = 0, trading = nothing, data = nothing, column = nothing, lag_column = nothing)
    sell_dd_ === nothing || (sell_dd = sell_dd_)
    buy_dd_ === nothing || (buy_dd = buy_dd_)
    fn = "signal_drawdown"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    sell_dd = chk_num1(sell_dd, fn, "sell_dd"; lo = 0, lo_open = true, hi = 100)
    buy_dd = chk_num1(buy_dd, fn, "buy_dd"; lo = 0, lo_open = true, hi = 100)
    window = _sig_win(window, fn, "window"; null_ok = true); lag = _sig_win(lag, fn, "lag"; lo = 0)
    buy_dd > sell_dd && chk_stop("b2b.m_signal_drawdown")
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    x = _sig_tage(xv, mask)
    # NA unterbricht das Hoch nicht (nur die eigene Zeile ohne Signal); laufendes Hoch seit 1.6.7 im Signal-Kern, mit
    # window seit 1.6.3 gleitendes Maximum im Kern (O(m); gleiche Werte gewinnt das erste wie R max())
    peak = window === nothing ? nothing : SC.roll_max_core(Float64[isnan(v) ? -Inf : v for v in x], _asint(window))
    return _sig_aus(inp, _sig_kern("drawdown", mask, lk, x, peak, (sell_dd, buy_dd)), lag, lag_column)
end

"""
    signal_volatility(x, n = 20; threshold = 25, band = 0, ppy = nothing, lag = 0, trading = nothing, data = nothing,
                      column = nothing, lag_column = nothing)

Realisierte Volatilität der Log-Renditen über `n` Zeilen in Prozent p. a.

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `x`: Numerischer Vektor mit Kursniveaus (z. B. `df["eu"]`); seit 1.6.6 auch die Tabelle (wie `data`, Spalte über
  `column`; wie bei `indicator_*`).
  Seit 1.6.6: `trading` (nur bei einem Vektor): Handelstage als Wahrheitswerte ohne NA, ein Wert je
  Zeile (z. B. `series_trading_days(data, "spx")`); oder statt `x` eine Tabelle `data` mit Kursspalte `column`
  (Handelstage wie bei den Indikatoren: Attribut `filled` aus `series_align()`, ohne `filled` bei Kalendertagsdaten
  mit Sonntagszeilen Tage mit unverändertem Kurs keine Handelstage). Dann zählen Fenster, `lag` und Renditen in
  Handelstagen, an den übrigen Zeilen gilt das Signal des vorigen Handelstags (davor falsch). Ohne beides zählt jede
  Zeile (bei einem Vektor, der nach Kalendertagsdaten aussieht, mit Hinweis).
- `n`: Fensterlänge in Zeilen (Standard: 200 bei `signal_sma` und `signal_ema`, 250 bei `signal_momentum`, 20
  bei `signal_volatility`).
- `threshold`: Schwelle in Prozent: bei `signal_momentum` für die Rendite über `n` Zeilen (Standard 0), bei
  `signal_volatility` für die Volatilität in Prozent p. a. (Standard 25).
- `band`: Hysterese-Band (Standard 0 = keins): bei Durchschnitten in Prozent des Durchschnitts (1 = 1 %), bei
  `signal_momentum` und `signal_volatility` in Prozentpunkten um `threshold`.
- `ppy`: Zeilen je Jahr für die Annualisierung der Volatilität (Standard 365.25 für Kalendertagsdaten; bei
  Handelstagsdaten z. B. 252). Wird nicht aus den Daten ermittelt.
  Standard `nothing`: mit `data` die Handelstage je Jahr aus den ganzen Daten (frühe Werte ändern sich also, wenn
  Daten angehängt werden; für Werte ohne Vorgriff `ppy` fest angeben); bei einem Vektor seit 1.7.0 der gemeinsame
  Standard der Vektorform 252 mit Hinweis (bis 1.6.6 365.25, mit `trading` Pflicht).
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`. Seit 1.7.0 zählen Fenster und `lag` bei einer Spalte `column` mit der Rolle
  `"stufe"` (`series_roles`, z. B. ein Zins) Kalendertage: der Wert gilt an jedem Kalendertag bis zum nächsten,
  gerechnet wird auf allen Kalendertagen von der ersten bis zur letzten Zeile, das Ergebnis gilt an den Zeilen von
  `data`.
  Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal berechnet wird; diesen Kurs
  kennt man erst nach Börsenschluss, im Backtest ist das ein Blick in die Zukunft. In einer Probe mit leicht
  trendenden Tagesrenditen (Autokorrelation 0,10) lag die CAGR eines 20-Tage-SMA-Filters mit `lag = 0` im Median 5,5
  Prozentpunkte über `lag = 1`. Empfohlen ist `lag = 1` (Handel am Folgetag wie in `tactical_simulation()`); seit
  1.7.0 gibt `lag = 0` einen Hinweis, die Zahlen bleiben gleich.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt (Handelstage wie bei
  den Indikatoren); an den übrigen Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` =
  Handelstage von `column`.
- `trading`, `data`, `column`: Eingabeform und Handelstage wie bei `signal_sma`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Random
x = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(MersenneTwister(1), 1000))
println(sum(signal_volatility(x, 20; threshold = 25)["buy"]))
```
"""
function signal_volatility(x = nothing, n_ = nothing; n = 20, threshold = 25, band = 0, ppy = nothing, lag = 0,
                           trading = nothing, data = nothing, column = nothing, lag_column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_volatility"
    inp = _sig_in_head(fn, x, data, column)
    x, tab, data = inp
    # seit 1.6.5: n >= 2, Kurse > 0
    n = _sig_win(n, fn, "n"; lo = 2); threshold = chk_num1(threshold, fn, "threshold"; lo = 0)
    band = chk_num1(band, fn, "band"; lo = 0); ppy = chk_num1(ppy, fn, "ppy"; lo = 0, lo_open = true, null_ok = true)
    lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    any(v -> v <= 0, x) && chk_stop("b2.kurs_positiv", fn)
    mask, ppy_t, muster = _sig_in_mask(fn, x, tab, trading, data, column; mit_muster = true)
    # ppy: nothing bei einer Tabelle aus den Handelstagen; seit 1.6.7 bei einem Vektor (mit und ohne trading) der
    # gemeinsame Standard der Vektorform 252 mit Hinweis (bis 1.6.6 365.25, mit trading Pflicht)
    if ppy === nothing
        if tab
            (!isempty(x) && !isfinite(ppy_t)) && chk_stop("i1a.ppy_unbestimmt", fn, String(chk_scalar(column)))
            ppy = ppy_t
        else
            ppy = 252.0
            DP.message(SimLev.chk_msg("kal.ppy_vektor", fn))
        end
    end
    # Volatilität der Log-Renditen auf den Handelstagen und Vergleiche (v <= threshold - band, v > threshold + band)
    # seit 1.6.7 im Kern (sig_volatility, core/indicator_signal.h)
    # seit 1.6.7 ergibt ein Fenster mit fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis
    # 1.6.6 still Rendite 0)
    b, s, nf = SimLev.Indicators._sig_cond(convert(Vector{Float64}, x), mask, n, ppy, threshold, band, lk)
    nf > 0 && (@warn SimLev.chk_msg("kal.sig_fehlrendite", fn, nf))
    return _sig_aus(inp, RList("buy" => b, "sell" => s), lag, lag_column)
end

_getsig(z, k) = z isa AbstractDict ? get(z, k, nothing) : z isa NamedTuple ? get(z, Symbol(k), nothing) : nothing

"Signalvektor als Vector{Union{Missing,Bool}}; nothing, wenn kein Signal (Text, andere Zahlen, Matrix)."
function _sig_vals(v)
    @nospecialize
    v === nothing && return nothing
    v isa RVector && (v = v.values)
    v isa Union{Bool,Real} && (v = [v])
    (v isa AbstractVector && !(v isa AbstractVector{<:Pair})) || return nothing
    return _sig_vals_typed(v)
end
# seit 1.6.5: je Elementtyp übersetzt (Funktionsbarriere) und als Paar (Werte, NA-Maske) statt Vektor aus
# Union{Missing,Bool} mit push! je Element (bis 1.6.4 rund 55-mal langsamer als R); gleiche Annahme und gleiche Werte
function _sig_vals_typed(v::AbstractVector)
    n = length(v)
    vals = Vector{Bool}(undef, n); na = zeros(Bool, n)
    @inbounds for (i, e) in enumerate(v)
        if e === missing || e === nothing || (e isa AbstractFloat && isnan(e))
            na[i] = true; vals[i] = false
        elseif e isa Bool
            vals[i] = e
        elseif e isa Real && (e == 0 || e == 1)
            vals[i] = e == 1
        else
            return nothing
        end
    end
    return (vals, na)
end
_sig_vals_typed(v::AbstractVector{Bool}) = (collect(Bool, v), zeros(Bool, length(v)))


"""
    signal_combine(signals...; op = "and")

Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft; `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Erzeugen Kauf- und Verkaufssignale aus einer Kursreihe, im Format, das `bootstrap_study()` und
`param_search()` für `signal = function(df) ...` erwarten: Die Elemente `buy` und `sell` werden dort als
gleichnamige Spalten an den Datensatz angehängt. Für `simulation()` hängt man sie selbst an und nennt sie in
`asset_config()` (`trading = "signal"`, `signal_buy`, `signal_sell`); für `tactical_rules()` lassen sie sich
direkt als Bedingung verwenden.

# Argumente
- `signals...`: Bei `signal_combine`: Signal-Listen `RList("buy" => …, "sell" => …)` gleicher Länge (sonst
  Fehler).
- `op`: Verknüpfung bei `signal_combine`: `"and"` (Standard) oder `"or"`.

# Rückgabe
`RList("buy" => …, "sell" => …)` mit logischen Vektoren der Länge von `x` (NA als `false`).

# Details
Eingabe ist ein numerischer Vektor mit Kursniveaus (keine Renditen), z. B. eine Spalte aus `series_align()`, oder
eine Tabelle (`data` mit `column`). Alle Fenster (`n`, `fast`, `slow`, `window`, `lag`) zählen Handelstage: bei
einer Tabelle wie bei den Indikatoren (siehe `data`), bei einem Vektor alle Zeilen bzw. die Handelstage aus
`trading`. Solange ein Fenster noch
nicht gefüllt ist, sind beide Signale `false` (außer bei `signal_drawdown`, das anfangs das Hoch der
bisherigen Zeilen verwendet). `x` sollte keine NA enthalten: Bei Durchschnitten liefern Fenster mit NA kein
Signal, beim exponentiellen Durchschnitt auch alle folgenden Zeilen; bei `signal_drawdown` nur die Zeile mit
NA (das Hoch wird ohne sie fortgeführt).

Eingaben (seit 1.6.4 geprüft): `x` ein numerischer Vektor (keine Matrix, Tabelle, kein Text, keine
Wahrheitswerte; leer erlaubt); `n`, `fast`, `slow`, `window` je eine endliche Zahl `>= 1`, `lag >= 0` (seit 1.6.4
ganze Zahlen, gebrochene Werte sind ein Fehler; `lag` ab der Länge von `x` ergibt nur `false`); `band >= 0`; `sell_dd`, `buy_dd`
größer 0 und höchstens 100; bei `signal_volatility` `threshold >= 0` und `ppy > 0`; bei `signal_combine` `buy` und
`sell` je true/false oder 0/1 (NA bleibt NA: Ergebnis dann `Union{Missing,Bool}`).

`band` wirkt als Hysterese: Zwischen Kauf- und Verkaufsschwelle sind beide Signale `false`, der Zustand in
`simulation()` bzw. `signal_state()` bleibt dann unverändert. Bei Durchschnitten (`signal_sma`, `signal_ema`,
`signal_crossover`) ist `band` relativ zum Durchschnitt in Prozent, bei `signal_momentum` und
`signal_volatility` ein Abstand in Prozentpunkten zu `threshold`.

- signal_sma: Kurs über/unter dem einfachen gleitenden Durchschnitt der letzten `n` Zeilen (einschließlich der
  aktuellen): Kauf ab `SMA * (1 + band/100)`, Verkauf unter `SMA * (1 - band/100)`, dazwischen bleibt der
  Zustand.
- signal_ema: Wie `signal_sma` mit exponentiellem Durchschnitt (Glättung 2 / (n + 1), Start mit dem einfachen
  Mittel der ersten `n` Werte).
- signal_crossover: Schneller über langsamem Durchschnitt: Kauf, wenn der schnelle mindestens das `(1 +
  band/100)`-fache des langsamen erreicht, Verkauf unter dem `(1 - band/100)`-fachen.
- signal_momentum: Rendite über `n` Zeilen in Prozent: Kauf ab `threshold + band`, Verkauf unter `threshold -
  band`.
- signal_drawdown: Verkauf ab `sell_dd` Prozent unter dem (rollierenden) Hoch, Kauf (Wiedereinstieg), solange
  der Abstand unter `buy_dd` Prozent liegt; dazwischen bleibt der Zustand.
- signal_volatility: Realisierte Volatilität der Log-Renditen über `n` Zeilen, annualisiert mit `ppy`, in
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`. Seit 1.7.0 ergibt ein Fenster mit
  fehlender Rendite (Kurs fehlt oder nicht endlich) kein Signal, mit Warnung (bis 1.6.6 still Rendite 0).
- signal_combine: Verknüpft Signale: `"and"` kauft nur, wenn alle kaufen, und verkauft, sobald eines verkauft;
  `"or"` kauft, sobald eines kauft, und verkauft nur, wenn alle verkaufen.

Standardwerte: SimLev setzt sie selbst für Signale mit Schwelle, nicht nach den Standards von
Indikatorpaketen (TTR z. B. `ROC` mit `n = 1`, `volatility` mit `n = 10`): 200 bei `signal_sma` und
`signal_ema` und 50/200 bei `signal_crossover` (die verbreitete 200-Tage-Linie), 250 bei `signal_momentum`
(rund zwölf Monate Börsentage), `sell_dd = 20` bei `signal_drawdown` (20 % unter dem Hoch gilt verbreitet
als Grenze einer Baisse) mit Wiedereinstieg ab `buy_dd = 10` (eigene Wahl), `n = 20` bei
`signal_volatility` (rund ein Börsenmonat) mit der Schwelle 25 % p. a. (eigene Wahl ohne Quelle).

# Beispiel
```julia
using SimLev, Random
x = 100 .* cumprod(1 .+ 2e-4 .+ 0.01 .* randn(MersenneTwister(1), 1000))
both = signal_combine(signal_sma(x, 200), signal_volatility(x, 20; threshold = 25))
println(sum(both["buy"]))
```
"""
function signal_combine(signals...; op = ("and", "or"))
    op = DP._match_arg(chk_scalar(op), ("and", "or"); fn = "signal_combine", arg = "op")
    s = collect(signals)
    isempty(s) && chk_stop("b2b.m_signal_combine")
    # seit 1.6.4: je Signal buy und sell, jeweils true/false oder 0/1 (missing/NaN = NA erlaubt,
    # bleibt NA wie in R; bis 1.6.3 brach Julia mit NA ab)
    VB = Tuple{Vector{Bool},Vector{Bool}}[]; VS = Tuple{Vector{Bool},Vector{Bool}}[]
    for (i, z) in enumerate(s)
        b = _sig_vals(_getsig(z, "buy")); c = _sig_vals(_getsig(z, "sell"))
        (b === nothing || c === nothing) && chk_stop("e1.signal", "signal_combine", i)
        push!(VB, b); push!(VS, c)
    end
    len = [length(b[1]) for b in VB]; slen = [length(c[1]) for c in VS]
    (any(!=(len[1]), len) || any(slen .!= len)) &&
        chk_stop("b2b.m_sig_ok", join(len, ", "))
    n = len[1]
    and_ = op == "and"
    # seit 1.6.7 im Kern (sl_sig_combine, dreiwertig wie R &, |, all, any); mit NA in einer Eingabe Union{Missing,Bool}
    ob, nb = _sig_comb(VB, and_, n); os, ns = _sig_comb(VS, !and_, n)
    (nb || ns) && return RList("buy" => _sig_mis(ob), "sell" => _sig_mis(os))
    return RList("buy" => Bool[v == 1 for v in ob], "sell" => Bool[v == 1 for v in os])
end
# eine Seite im Kern: (Werte 0/1/NA, NA dabei)
function _sig_comb(vs::Vector{Tuple{Vector{Bool},Vector{Bool}}}, conj::Bool, n::Int)
    V = Matrix{Float64}(undef, n, length(vs))
    for (j, (v, m)) in enumerate(vs)
        @inbounds for i in 1:n
            V[i, j] = m[i] ? NaN : (v[i] ? 1.0 : 0.0)
        end
    end
    return SimLev.SLib.sig_combine(V, conj)
end
_sig_mis(o) = Union{Missing,Bool}[v == typemin(Cint) ? missing : v == 1 for v in o]


# --- Seit 1.6.6: Bindeglieder zwischen Indikatoren und Signalen (
# R r/R/signals.R) ---

"""
    signal_threshold(x = nothing; buy = nothing, sell = nothing, band = 0, lag = 0, trading = nothing,
                     data = nothing, column = nothing, lag_column = nothing)

Schwellensignal für Indikatoren (seit 1.6.6; R `signal_threshold`). Pegel wie die übrigen `signal_*`: Kaufsignal,
solange der Wert auf der Kaufseite liegt, Verkaufssignal, solange er auf der Verkaufsseite liegt, dazwischen beide
`false` (Hysterese). Die Richtung folgt aus den Schwellen: `buy < sell` kauft unterhalb (z. B. RSI `buy = 30,
sell = 70`: Kauf bei `x <= 30 - band`, Verkauf bei `x > 70 + band`), `buy > sell` oberhalb (Kauf bei
`x >= buy + band`, Verkauf bei `x < sell - band`). Gleichheit mit der Kaufschwelle kauft, mit der Verkaufsschwelle
verkauft nicht. `buy == sell` ist ein Fehler. `band >= 0` in Einheiten von `x`. Eingabe, Handelstage und `lag`
(Handelstage; seit 1.7.0 bei der Rolle `"stufe"` Kalendertage) und `lag_column` (seit 1.7.0) wie bei `signal_sma`; NA
ergibt `false`. Rückgabe `RList("buy" => …, "sell" => …)`.

# Argumente
- `x`: Numerischer Vektor, z. B. ein Indikator (`indicator_rsi(p)`) oder Kurse; fehlende Werte erlaubt. Seit 1.6.6
  auch die Tabelle (wie `data`, Spalte über `column`).
- `buy`, `sell`: Pflicht: Kauf- und Verkaufsschwelle in Einheiten von `x` (verschieden). `buy < sell`: kaufen
  unterhalb (z. B. RSI 30/70); `buy > sell`: kaufen oberhalb (z. B. Momentum 0,05/−0,05).
- `band`: Hysterese (Standard 0, ≥ 0) in Einheiten von `x` um die Schwellen.
- `lag`: Verzögerung der Signale in Handelstagen (Standard 0); seit 1.7.0 bei einer Spalte `column` mit der Rolle
  `"stufe"` in Kalendertagen. Mit `lag = 0` handelt eine Simulation zum Schlusskurs des Tages, aus dem das Signal
  berechnet wird (Blick in die Zukunft); empfohlen ist `lag = 1`, `lag = 0` gibt seit 1.7.0 einen Hinweis.
- `trading`, `data`, `column`: Eingabeform und Handelstage wie bei `signal_sma`.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt; an den übrigen
  Zeilen gilt das Signal des vorigen Handelstags der Anlage. Standard `nothing` = Handelstage von `column`.


# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
p = 100 .* cumprod(1 .+ 0.01 .* randn(rng, 300))
s = signal_threshold(indicator_rsi(p); buy = 30, sell = 70, lag = 1)
println(count(isequal(true), s["buy"]))
```
"""
function signal_threshold(x = nothing; buy = nothing, sell = nothing, band = 0, lag = 0, trading = nothing,
                          data = nothing, column = nothing, lag_column = nothing)
    fn = "signal_threshold"
    inp = _sig_in_head(fn, x, data, column)
    xv, tab, data = inp
    buy === nothing && chk_stop("fehlt", fn, "buy")
    buy = chk_num1(buy, fn, "buy")
    sell === nothing && chk_stop("fehlt", fn, "sell")
    sell = chk_num1(sell, fn, "sell")
    buy == sell && chk_stop("i2.buy_sell", fn)
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_aus(inp, _sig_kern("schwelle", mask, lk, _sig_tage(xv, mask), nothing, (buy, sell, band, buy < sell)),
                    lag, lag_column)
end

"""
    signal_cross(x = nothing; y = nothing, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing,
                 lag_column = nothing)

Kreuzungssignal zweier Reihen (seit 1.6.6; R `signal_cross`). Kauf, solange `x >= y + |y| band / 100`, Verkauf,
solange `x < y - |y| band / 100` (Band relativ zu `|y|`; für `y >= 0` dieselbe Rechnung
`y (1 ± band/100)` wie `signal_crossover`). `y` (Pflicht): bei einem Vektor `x` Zahlen gleicher Länge, bei einer
Tabelle der Name einer Kursspalte von `data`. Verglichen wird Zeile für Zeile (auch gegen eine Spalte `y`, die sich
selten ändert); nur `lag` zählt die Handelstage von `x` bzw. `column` (wie bei `signal_sma`; an den übrigen Zeilen
gilt dann das Signal des vorigen Handelstags; `lag_column` wie bei `signal_sma`). NA in `x` oder `y` ergibt `false`.
Seit 1.7.0 ergibt ein Gleichstand von `x` und `y` (relativ höchstens 1e-12 auseinander) weder ein Kauf- noch ein
Verkaufssignal wie bei `signal_sma`.

# Argumente
- `x`: Numerischer Vektor (z. B. Kurse) oder seit 1.6.6 die Tabelle (wie `data`, Spalte über `column`).
- `y`: Pflicht: Vergleichsreihe; bei einem Vektor `x` ein Zahlenvektor gleicher Länge, bei einer Tabelle der Name
  einer Kursspalte von `data`.
- `band`: Hysterese (Standard 0, ≥ 0) in Prozent von |y|.
- `lag`: Verzögerung der Signale in Handelstagen (Standard 0); wie bei `signal_threshold`.
- `trading`, `data`, `column`: Eingabeform wie bei `signal_sma`; `signal_cross` vergleicht Zeile für Zeile (auch
  gegen eine Spalte `y`, die sich selten ändert); nur `lag` zählt die Handelstage von `x` bzw. `column`.
- `lag_column`: Seit 1.7.0, nur mit `data`: Spalte (Anlage), in deren Handelstagen `lag` zählt. Standard `nothing` =
  Handelstage von `column`.


# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
p = 100 .* cumprod(1 .+ 0.01 .* randn(rng, 300))
m = indicator_macd(p)
s = signal_cross(m["macd"]; y = m["signal"], lag = 1)
println(count(isequal(true), s["buy"]))   # Tage mit Kaufsignal
```
"""
function signal_cross(x = nothing; y = nothing, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing,
                      lag_column = nothing)
    fn = "signal_cross"
    IN = SimLev.Indicators
    inp = _sig_in_head(fn, x, data, column; extra = y)
    xv, tab, data = inp
    y === nothing && chk_stop("fehlt", fn, "y")
    if tab
        SimLev.chk_name1(y, fn, "y")
        y = String(chk_scalar(y))
        SimLev.chk_cols(inp.data0, [y], fn)
        DP._e5_numcols(inp.data0, [y], fn)
        yv = DP._as_numeric(data[y])
    else
        SimLev.chk_nofactor(y, fn, "y")
        yv = IN._reihe(y, fn, "y", nothing, length(xv))
    end
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    lk = _sig_lag_pruefen(fn, inp, lag, lag_column)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    # seit 1.6.6: Vergleich Zeile für Zeile (auch gegen eine Spalte y, die sich selten ändert); nur lag zählt
    # Handelstage von x (dann gilt an den übrigen Zeilen das Signal des vorigen Handelstags)
    lk == 0 && (mask = nothing)
    # Band relativ zu |y|: für y >= 0 wie signal_crossover y (1 ± band/100)
    return _sig_aus(inp, _sig_kern("kreuz", mask, lk, _sig_tage(xv, mask), _sig_tage(yv, mask), (band,)), lag,
                    lag_column)
end

end # module

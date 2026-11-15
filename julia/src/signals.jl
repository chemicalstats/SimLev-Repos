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
EMA der Signale (seit 1.6.6 über den Indikatorkern von der ersten vorhandenen Zeile bis vor den nächsten fehlenden
Wert, danach NA; mit unendlichen Kursen wie bisher `_ema`; dieselben Bits; R `.sig_ema`).
"""
function _sig_ema(x, n)
    x = convert(Vector{Float64}, DP._as_numeric(x))
    any(isinf, x) && return _ema(x, n)
    m = length(x)
    out = fill(NA, m)
    f = findfirst(v -> !isnan(v), x)
    f === nothing && return out
    g = findnext(isnan, x, f)
    e = g === nothing ? m : g - 1
    out[f:e] = _sig_kern_ma(x[f:e], n, true)
    return out
end

# seit 1.6.5: führende NA werden übersprungen (Start mit dem SMA der ersten n vorhandenen Werte)
function _ema(x, n)
    x = DP._as_numeric(x)
    f = findfirst(v -> !isnan(v), x)
    if f !== nothing && f > 1
        out = fill(NA, length(x)); out[f:end] = _ema(x[f:end], n); return out
    end
    n = _asint(n)
    m = length(x)
    out = fill(NA, m)
    (n < 1 || n > m) && return out
    a = 2 / (n + 1)
    out[n] = SimLev.r_mean(x[1:n])
    if n < m
        # seit 1.6.4 direkt über den Kern sl_r_filter_rec (gleiche Bits wie filter(method = "recursive")): r_filter
        # gab bei einem Wert (n = m - 1) einen Skalar, vec() brach ab; spart zudem die Zwischenkopien von r_filter
        out[n+1:m] .= SimLev._rb_filter(convert(Vector{Float64}, a .* @view(x[n+1:m])), Float64[1 - a], true, 2, false, Float64[out[n]])
    end
    return out
end

# Vergleich mit R-Semantik: NA in einem Operanden → NA (missing)
function _cmp(op, a, b)
    out = Vector{Union{Missing,Bool}}(undef, length(a))
    for i in eachindex(a)
        out[i] = (isnan(a[i]) || isnan(b[i])) ? missing : op(a[i], b[i])
    end
    out
end

_lglvec(v) = v isa AbstractVector ? v : [v]

"""
    _sig_out(buy, sell, lag = 0)

Signale um `lag` Zeilen verzögern und NA durch `false` ersetzen.
"""
function _sig_out(buy, sell, lag = 0)
    lag = _asint(lag)
    buy = _lglvec(buy); sell = _lglvec(sell)
    if lag > 0
        m = length(buy)
        lag = min(lag, m)   # seit 1.6.4: lag >= Länge ergibt nur false
        buy = vcat(fill(false, lag), buy[1:max(m - lag, 0)])
        sell = vcat(fill(false, lag), sell[1:max(m - lag, 0)])
    end
    tf(v) = Bool[!(e === missing || e === nothing || (e isa AbstractFloat && isnan(e))) && Bool(e) for e in v]
    return RList("buy" => tf(buy), "sell" => tf(sell))
end

"""
Eingabe der Signale (seit 1.6.6; R `.sig_in_head`): Vektor `x` oder Tabelle `data` mit Spalte
`column`. Rückgabe (Kurse, Tabelle ja/nein, Tabelle als RFrame bzw. `nothing`).
"""
function _sig_in_head(fn, x, data, column)
    # seit 1.6.6 auch die Tabelle als erstes Argument (wie indicator_*): dann gilt sie als data
    if x isa SimLev.RFrame
        data === nothing || chk_stop("i1a.x_data", fn)
        data, x = x, nothing
    end
    if data === nothing
        x === nothing && chk_stop("fehlt", fn, "x")
        _sig_x(x, fn)
        column === nothing || chk_stop("m2.column_vektor", fn)
        return DP._as_numeric(x), false, nothing
    end
    x === nothing || chk_stop("i1a.x_data", fn)
    SimLev.chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    column === nothing && chk_stop("m2.column", fn)
    SimLev.chk_name1(column, fn, "column")
    column = String(chk_scalar(column))
    SimLev.chk_cols(data, ["date", column], fn)
    DP._e5_numcols(data, [column], fn)
    return DP._as_numeric(data[column]), true, data
end

"Maske je Zeile (`nothing` = alle Zeilen) und ppy der Handelstage (NaN ohne Datum); Hinweis bei Vektoren (R `.sig_in_mask`)."
function _sig_in_mask(fn, xv, tab, trading, data, column; mit_muster::Bool = false)
    IN = SimLev.Indicators
    xv = Vector{Float64}(xv)
    if tab
        trading === nothing || chk_stop("i1a.trading_tabelle", fn)
        day = SimLev.nrow(data) > 0 ? IN._tage(DP._e5_data_dates(data, fn, fn * ": data\$date")) : Float64[]
        col = String(chk_scalar(column))
        mask, cn, ppy = IN._mask(xv, IN._filled(data, col, day), day, IN._MASK["auto"])
        # seit 1.6.6 Hinweis bei auffällig vielen Werktagen mit unverändertem Kurs (ruhige Reihe; Ergebnis unverändert)
        k = cn[3]
        nw = count(z -> (w = mod(floor(z) + 4, 7); 1 <= w <= 5), day)
        (k > 0 && 20 * k > nw) && DP.message(SimLev.chk_msg("bs.hinweis_ruhig", fn, col, k, nw))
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
    w = cn[5]
    mu = w >= 4 && 5 * cn[4] >= 4 * w
    mu && DP.message(SimLev.chk_msg("i1a.hinweis_muster", fn, cn[4], w))
    # muster: Wochenendmuster erkannt (true), sicher keins (false, ab 4 Wochen), sonst nothing
    return mit_muster ? (nothing, NaN, w >= 4 ? mu : nothing) : (nothing, NaN)
end

"Bedingungen `f(x) -> (buy, sell)` auf den Handelstagen, `lag` in Handelstagen, fortgeschrieben (R `.sig_run`)."
function _sig_run(xv, mask, lag, f)
    if mask === nothing || all(mask)
        b, s = f(xv)
        return _sig_out(b, s, lag)
    end
    b, s = f(xv[mask])
    o = _sig_out(b, s, lag)
    k = cumsum(mask)
    ex(v) = Bool[k[r] > 0 ? Bool(v[k[r]]) : false for r in eachindex(k)]
    return RList("buy" => ex(o["buy"]), "sell" => ex(o["sell"]))
end

"""
    signal_sma(x, n = 200; band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)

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
  ersten `lag` Zeilen sind `false`.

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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
                    column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_sma"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n"); band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_run(xv, mask, lag, function (xv)
        s = _sig_sma(xv, n)
        (_cmp(>=, xv, s .* (1 + band / 100)), _cmp(<, xv, s .* (1 - band / 100)))
    end)
end

"""
    signal_ema(x, n_ = nothing; n = 200, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)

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
  ersten `lag` Zeilen sind `false`.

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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
                    column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_ema"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n"); band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    _sig_ema_na(mask === nothing ? xv : xv[mask], fn)
    return _sig_run(xv, mask, lag, function (xv)
        s = _sig_ema(xv, n)
        (_cmp(>=, xv, s .* (1 + band / 100)), _cmp(<, xv, s .* (1 - band / 100)))
    end)
end

"""
    signal_crossover(x, fast = 50, slow = 200; type = "sma", band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)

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
  ersten `lag` Zeilen sind `false`.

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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
                          band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)
    fast_ === nothing || (fast = fast_)
    slow_ === nothing || (slow = slow_)
    fn = "signal_crossover"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    fast = _sig_win(fast, fn, "fast"); slow = _sig_win(slow, fn, "slow")
    type_ = DP._match_arg(chk_scalar(type), ("sma", "ema"))
    fast >= slow && chk_stop("b2b.m_signal_crossover")
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    type_ == "ema" && _sig_ema_na(mask === nothing ? xv : xv[mask], fn)
    return _sig_run(xv, mask, lag, function (xv)
        f = type_ == "sma" ? _sig_sma(xv, fast) : _sig_ema(xv, fast)
        s = type_ == "sma" ? _sig_sma(xv, slow) : _sig_ema(xv, slow)
        (_cmp(>=, f, s .* (1 + band / 100)), _cmp(<, f, s .* (1 - band / 100)))
    end)
end

"""
    signal_momentum(x, n = 250; threshold = 0, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)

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
  ersten `lag` Zeilen sind `false`.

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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
                         data = nothing, column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_momentum"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n"); threshold = chk_num1(threshold, fn, "threshold")
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_run(xv, mask, lag, x -> _sig_mom(x, n, threshold, band))
end

"Rechnung von `signal_momentum` (Bedingungen buy, sell) auf einem Vektor."
function _sig_mom(x, n, threshold, band)
    m = length(x)
    n = _asint(n)
    r = fill(NA, m)
    if n < m
        for i in n+1:m
            r[i] = 100 * (x[i] / x[i-n] - 1)
        end
    end
    return (_cmp(>=, r, fill(threshold + band, m)), _cmp(<, r, fill(threshold - band, m)))
end

"""
    signal_drawdown(x, sell_dd = 20, buy_dd = 10; window = nothing, lag = 0, trading = nothing, data = nothing, column = nothing)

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
  ersten `lag` Zeilen sind `false`.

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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
                         lag = 0, trading = nothing, data = nothing, column = nothing)
    sell_dd_ === nothing || (sell_dd = sell_dd_)
    buy_dd_ === nothing || (buy_dd = buy_dd_)
    fn = "signal_drawdown"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    sell_dd = chk_num1(sell_dd, fn, "sell_dd"; lo = 0, lo_open = true, hi = 100)
    buy_dd = chk_num1(buy_dd, fn, "buy_dd"; lo = 0, lo_open = true, hi = 100)
    window = _sig_win(window, fn, "window"; null_ok = true); lag = _sig_win(lag, fn, "lag"; lo = 0)
    buy_dd > sell_dd && chk_stop("b2b.m_signal_drawdown")
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    return _sig_run(xv, mask, lag, x -> _sig_dd(x, sell_dd, buy_dd, window))
end

"Rechnung von `signal_drawdown` (Bedingungen buy, sell) auf einem Vektor (R `.sig_dd`)."
function _sig_dd(x, sell_dd, buy_dd, window)
    m = length(x)
    xp = Float64[isnan(v) ? -Inf : v for v in x]
    peak = Vector{Float64}(undef, m)
    if window === nothing
        cur = -Inf
        for i in 1:m
            v = xp[i]
            (i == 1 || v > cur) && (cur = v)
            peak[i] = cur
        end
    else
        w = _asint(window)
        if w >= 1   # gleitendes Maximum im Kern (seit 1.6.3; bis 1.6.2 maximum je Fenster, O(m·w)), bitgleich
            peak = SC.roll_max_core(xp, w)
        else        # w < 1: wie bisher (Fehler aus maximum über ein leeres Fenster)
            for i in 1:m
                peak[i] = maximum(xp[max(1, i - w + 1):i])
            end
        end
    end
    dd = Float64[100 * (1 - x[i] / peak[i]) for i in 1:m]
    return (_cmp(<, dd, fill(Float64(buy_dd), m)), _cmp(>=, dd, fill(Float64(sell_dd), m)))
end

"""
    signal_volatility(x, n = 20; threshold = 25, band = 0, ppy = nothing, lag = 0, trading = nothing, data = nothing,
                      column = nothing)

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
  Seit 1.6.6 Standard `nothing`: bei einem Vektor ohne `trading` 365.25 (wie bisher), mit `data`
  die Handelstage je Jahr aus den Daten, bei einem Vektor mit `trading` Pflicht. Zeigt ein Vektor ohne `trading` und
  `ppy` ab 4 Wochen kein Wochenendmuster (eher Handelstagsdaten), kommt ein Hinweis; das Ergebnis bleibt gleich.
- `lag`: Verzögerung der Signale in Zeilen (Standard 0; z. B. 1, um erst in der Folgezeile zu handeln). Die
  ersten `lag` Zeilen sind `false`.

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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
                           trading = nothing, data = nothing, column = nothing)
    n_ === nothing || (n = n_)
    fn = "signal_volatility"
    # seit 1.6.5: n >= 2, Kurse > 0
    x, tab, data = _sig_in_head(fn, x, data, column)
    n = _sig_win(n, fn, "n"; lo = 2); threshold = chk_num1(threshold, fn, "threshold"; lo = 0)
    band = chk_num1(band, fn, "band"; lo = 0); ppy = chk_num1(ppy, fn, "ppy"; lo = 0, lo_open = true, null_ok = true)
    lag = _sig_win(lag, fn, "lag"; lo = 0)
    any(v -> v <= 0, x) && chk_stop("b2.kurs_positiv", fn)
    mask, ppy_t, muster = _sig_in_mask(fn, x, tab, trading, data, column; mit_muster = true)
    # ppy seit 1.6.6: nothing = 365.25 bei einem Vektor ohne trading, bei einer Tabelle aus den
    # Handelstagen; Vektor mit trading: Pflicht
    if ppy === nothing
        if tab
            (!isempty(x) && !isfinite(ppy_t)) && chk_stop("i1a.ppy_unbestimmt", fn, String(chk_scalar(column)))
            ppy = ppy_t
        elseif trading !== nothing
            chk_stop("i1a.ppy_fehlt", fn)
        else
            ppy = 365.25
            # seit 1.6.6: Hinweis, wenn der Vektor kein Wochenendmuster zeigt (eher Handelstagsdaten; Ergebnis unverändert)
            muster === false && DP.message(SimLev.chk_msg("bs.hinweis_ppy", fn))
        end
    end
    return _sig_run(x, mask, lag, x -> _sig_vol(x, n, threshold, band, ppy))
end

"Rechnung von `signal_volatility` (Bedingungen buy, sell) auf einem Vektor."
function _sig_vol(x, n, threshold, band, ppy)
    m = length(x)
    lx = Float64[SimLev.RLibm.log(v) for v in x]
    r = m == 0 ? Float64[] : vcat(NA, Float64[lx[i] - lx[i-1] for i in 2:m])
    r0 = Float64[isnan(v) ? 0.0 : v for v in r]
    rv = _roll_var(r0, n)
    fac = max(n - 1, 1)
    v = Float64[(p = isnan(rv[i]) ? rv[i] : SimLev.r_max2(rv[i], 0.0); 100 * sqrt(p * n / fac * ppy)) for i in 1:m]
    v[1:min(_asint(n), m)] .= NA
    return (_cmp(<=, v, fill(threshold - band, m)), _cmp(>, v, fill(threshold + band, m)))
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
  Prozent p. a.: Kauf bis `threshold - band`, Verkauf über `threshold + band`.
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
    op = DP._match_arg(chk_scalar(op), ("and", "or"))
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
    if any(v -> any(v[2]), VB) || any(v -> any(v[2]), VS)   # mit NA: dreiwertig wie R
        return RList("buy" => _sig_comb3(VB, and_, n), "sell" => _sig_comb3(VS, !and_, n))
    end
    # seit 1.6.5: spaltenweise mit & bzw. | statt je Zeile über einen Generator
    return RList("buy" => _sig_comb2(VB, and_, n), "sell" => _sig_comb2(VS, !and_, n))
end
# ohne NA: all (conj) bzw. any je Zeile
function _sig_comb2(vs::Vector{Tuple{Vector{Bool},Vector{Bool}}}, conj::Bool, n::Int)
    r = fill(conj, n)
    for (v, _) in vs
        if conj
            @inbounds for i in 1:n; r[i] &= v[i]; end
        else
            @inbounds for i in 1:n; r[i] |= v[i]; end
        end
    end
    return r
end
# mit NA: dreiwertig wie R (ein sicheres false bzw. true entscheidet, sonst NA, wenn ein Wert NA ist)
function _sig_comb3(vs::Vector{Tuple{Vector{Bool},Vector{Bool}}}, conj::Bool, n::Int)
    dec = zeros(Bool, n); anyna = zeros(Bool, n)
    for (v, m) in vs
        @inbounds for i in 1:n
            anyna[i] |= m[i]
            dec[i] |= !m[i] && (conj ? !v[i] : v[i])
        end
    end
    out = Vector{Union{Missing,Bool}}(undef, n)
    @inbounds for i in 1:n
        out[i] = dec[i] ? !conj : (anyna[i] ? missing : conj)
    end
    return out
end


# --- Seit 1.6.6: Bindeglieder zwischen Indikatoren und Signalen (Skizze S1;
# R r/R/signals.R) ---

"""
    signal_threshold(x = nothing; buy = nothing, sell = nothing, band = 0, lag = 0, trading = nothing,
                     data = nothing, column = nothing)

Schwellensignal für Indikatoren (seit 1.6.6; R `signal_threshold`). Pegel wie die übrigen `signal_*`: Kaufsignal,
solange der Wert auf der Kaufseite liegt, Verkaufssignal, solange er auf der Verkaufsseite liegt, dazwischen beide
`false` (Hysterese). Die Richtung folgt aus den Schwellen: `buy < sell` kauft unterhalb (z. B. RSI `buy = 30,
sell = 70`: Kauf bei `x <= 30 - band`, Verkauf bei `x > 70 + band`), `buy > sell` oberhalb (Kauf bei
`x >= buy + band`, Verkauf bei `x < sell - band`). Gleichheit mit der Kaufschwelle kauft, mit der Verkaufsschwelle
verkauft nicht. `buy == sell` ist ein Fehler. `band >= 0` in Einheiten von `x`. Eingabe, Handelstage und `lag`
(Handelstage) wie bei `signal_sma`; NA ergibt `false`. Rückgabe `RList("buy" => …, "sell" => …)`.
"""
function signal_threshold(x = nothing; buy = nothing, sell = nothing, band = 0, lag = 0, trading = nothing,
                          data = nothing, column = nothing)
    fn = "signal_threshold"
    xv, tab, data = _sig_in_head(fn, x, data, column)
    buy === nothing && chk_stop("fehlt", fn, "buy")
    buy = chk_num1(buy, fn, "buy")
    sell === nothing && chk_stop("fehlt", fn, "sell")
    sell = chk_num1(sell, fn, "sell")
    buy == sell && chk_stop("i2.buy_sell", fn)
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    f = function (v)
        m = length(v)
        buy < sell && return (_cmp(<=, v, fill(Float64(buy - band), m)), _cmp(>, v, fill(Float64(sell + band), m)))
        return (_cmp(>=, v, fill(Float64(buy + band), m)), _cmp(<, v, fill(Float64(sell - band), m)))
    end
    return _sig_run(xv, mask, lag, f)
end

"""
    signal_cross(x = nothing; y = nothing, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)

Kreuzungssignal zweier Reihen (seit 1.6.6; R `signal_cross`). Kauf, solange `x >= y + |y| band / 100`, Verkauf,
solange `x < y - |y| band / 100` (Band relativ zu `|y|`; für `y >= 0` dieselbe Rechnung
`y (1 ± band/100)` wie `signal_crossover`). `y` (Pflicht): bei einem Vektor `x` Zahlen gleicher Länge, bei einer
Tabelle der Name einer Kursspalte von `data`. Verglichen wird Zeile für Zeile (auch gegen eine Spalte `y`, die sich
selten ändert); nur `lag` zählt die Handelstage von `x` bzw. `column` (wie bei `signal_sma`; an den übrigen Zeilen
gilt dann das Signal des vorigen Handelstags). NA in `x` oder `y` ergibt `false`.
"""
function signal_cross(x = nothing; y = nothing, band = 0, lag = 0, trading = nothing, data = nothing, column = nothing)
    fn = "signal_cross"
    IN = SimLev.Indicators
    xv, tab, data = _sig_in_head(fn, x, data, column)
    y === nothing && chk_stop("fehlt", fn, "y")
    if tab
        SimLev.chk_name1(y, fn, "y")
        y = String(chk_scalar(y))
        SimLev.chk_cols(data, [y], fn)
        DP._e5_numcols(data, [y], fn)
        yv = DP._as_numeric(data[y])
    else
        SimLev.chk_nofactor(y, fn, "y")
        yv = IN._reihe(y, fn, "y", nothing, length(xv))
    end
    band = chk_num1(band, fn, "band"; lo = 0); lag = _sig_win(lag, fn, "lag"; lo = 0)
    mask, _ = _sig_in_mask(fn, xv, tab, trading, data, column)
    # seit 1.6.6: Vergleich Zeile für Zeile (auch gegen eine Spalte y, die sich selten ändert); nur lag zählt
    # Handelstage von x (dann gilt an den übrigen Zeilen das Signal des vorigen Handelstags)
    lag == 0 && (mask = nothing)
    xa = Vector{Float64}(xv); ya = Vector{Float64}(yv)
    b = Float64(band) / 100
    f = function (idx)
        a = xa[idx]; c = ya[idx]
        up = [z >= 0 ? z * (1 + b) : z * (1 - b) for z in c]
        lo = [z >= 0 ? z * (1 - b) : z * (1 + b) for z in c]
        return (_cmp(>=, a, up), _cmp(<, a, lo))
    end
    return _sig_run(collect(1:length(xa)), mask, lag, f)
end

end # module

# Tactical – taktische Allokation über zeitvariable Zielgewichte (r/R/tactical.R)
#
# Gewichts-Erzeuger (liefern ein `SimLevWeights`: `RFrame` mit `date` und je
# Anlage einer Spalte Zielgewicht, Klasse `["SimLevWeights", "data.frame"]`,
# Attribute in `attrs(w)`):
#   tactical_rules()          geordnete Bedingungen → Zielportfolio, Rückfall
#   tactical_rotation()       Momentum-Rotation: Top-N, Dual Momentum, Canary-Schutz
#   tactical_target_volatility()       Zielvolatilität (Moreira & Muir 2017)
#   tactical_conditional_volatility()  nur in extremen Volatilitätsphasen skalieren
#   tactical_glidepath()               Gewichte zeitlich zwischen zwei Allokationen
#   tactical_blend()           Kern-Satellit: Mischung mehrerer Gewichtsreihen
#   signal_state()            Kauf-/Verkaufssignale → dauerhafter Zustand
#   momentum_score()          Momentum-Score je Anlage
# Ausführung:
#   tactical_simulation()     übersetzt die Gewichte in event_col/event_weight
#                             von simulation()
#
# Bedingungen als Text in tactical_rules(): Ausdruck in R-Syntax, ausgewertet
# vom gemeinsamen Auswerter `SimLev.RExpr` (R's Vorrang einschließlich des
# schwach bindenden einstelligen `!`, dreiwertige NA-Logik, `%in%`, `%%`,
# Funktionen wie abs, sqrt, exp, log, round, is.na, ifelse, pmin, pmax …).
# Variablen: Spalten von `data`, danach `env` (Standard `Main`); unbekannte
# Funktionen werden in `env` gesucht.
module Tactical

import ..SimLev
using ..SimLev: _alloc_c, _alloc_ramp, _esc
using ..SimLev: RList, RFrame, RVector, NamedMat, NA
using ..SimLev: _sprintf, _ldsum, _colmeans, _rowsums, _mean_lgl, _unique, _setdiff, _isna, _strip_nl,
                _pmax, _pmin   # util.jl, r/rnum.jl
using Dates
using ..SimLev: chk_bool1, chk_date1, chk_df, chk_int1, chk_intvec, chk_max, chk_name1, chk_nofactor, chk_num1,
                chk_stop   # pruefen.jl
_dp() = SimLev.DataPrep   # Prüfhilfen (data_prep.jl, seit 1.6.4)

export signal_state, momentum_score, tactical_rules, tactical_rotation, tactical_target_volatility, tactical_conditional_volatility,
       tactical_glidepath, tactical_blend, tactical_simulation, print_SimLevWeights, plot_SimLevWeights

# ═══════════════════════════════════════════════════════════════════════════
# R-Hilfen
# ═══════════════════════════════════════════════════════════════════════════

_to_date(x, what = "date") = SimLev.DataPrep._to_date(x, what)
_message(msg) = SimLev.DataPrep.message(msg)
_warn(msg) = (@warn msg; nothing)

_dnum(d::Date) = Float64(Dates.value(d))
_dnum(::Missing) = NA


# Zeilen- und Spaltensummen/-mittel wie R in long double über die C-Kerne (core/slc_rbase.cpp)
_rowmeans(A::AbstractMatrix{Float64}) = SimLev._ld_rowsums(A; mean = true)

"Spalten-/Elementzugriff auf data.frame-artige Eingaben."
const _df_names = SimLev.DataPrep._names   # gleiche vier Methoden (seit 1.6.4 eine Fassung)
const _tsp_rv = SimLev.Signals._tsp_rv      # seit 1.6.7: übrige Rechnungen im Kern (research_vec op 62)
_col(x::RFrame, k) = x[String(k)]
_col(x::NamedTuple, k) = getfield(x, Symbol(k))
_col(x::AbstractDict, k) = haskey(x, k) ? x[k] : x[Symbol(k)]
_has(x, k) = String(k) in _df_names(x)
_nrow(x::RFrame) = SimLev.nrow(x)
_nrow(x) = (nm = _df_names(x); isempty(nm) ? 0 : length(_col(x, nm[1])))

"`as.numeric` einer Spalte (missing → NA)."
_num(v) = Float64[z === missing || z === nothing ? NA : Float64(z) for z in (v isa RVector ? v.values : v)]


"Benannter Vektor → (Namen oder `nothing`, Float64-Werte)."
function _named(x)
    x === nothing && return (nothing, Float64[])
    f(v) = _isna(v) ? NA : Float64(v)
    x isa RVector && return (x.names === nothing ? nothing : copy(x.names), Float64[f(v) for v in x.values])
    x isa Union{AbstractDict,NamedTuple} && return (String[string(k) for k in keys(x)], Float64[f(v) for v in values(x)])
    x isa Pair && return ([string(x.first)], [f(x.second)])
    (x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)) &&
        return (String[string(p.first) for p in x], Float64[f(p.second) for p in x])
    x isa Real && return (nothing, [f(x)])
    (nothing, Float64[f(v) for v in x])
end
function _is_numeric_named(x)
    x isa RVector && return x.names !== nothing && eltype(x.values) <: Union{Real,Missing} && !(eltype(x.values) <: Bool)
    x isa Union{AbstractDict,NamedTuple} && return length(x) > 0 && all(v -> v isa Real && !(v isa Bool), values(x))
    # seit 1.6.5: Wahrheitswerte auch in Paaren ausgeschlossen (Meldung wie R und Python)
    x isa Pair && return x.second isa Real && !(x.second isa Bool)
    (x isa AbstractVector && !isempty(x) && all(p -> p isa Pair && p.second isa Real && !(p.second isa Bool), x)) && return true
    false
end


"`as.integer(x)` (NA bei Unlesbarem); Vektor."
function _as_int(x)
    vals = x isa Union{AbstractVector,Tuple} ? collect(x) : [x]
    out = Union{Int,Missing}[]
    for v in vals
        if v === nothing || v === missing
            push!(out, missing)
        elseif v isa Bool
            push!(out, Int(v))
        else
            f = v isa AbstractString ? tryparse(Float64, strip(v)) : (v isa Real ? Float64(v) : nothing)
            push!(out, (f === nothing || !isfinite(f) || abs(f) >= 2147483648) ? missing : Int(trunc(f)))
        end
    end
    out
end

_isweights(x) = x isa RFrame && SimLev.inherits(x, "SimLevWeights")

"Gewichtsmatrix einer SimLevWeights (ohne `date`)."
_wmat(w::RFrame, cols = names(w)[2:end]) =
    isempty(cols) ? zeros(SimLev.nrow(w), 0) : reduce(hcat, [_num(w[c]) for c in cols])

# ═══════════════════════════════════════════════════════════════════════════
# SimLevWeights
# ═══════════════════════════════════════════════════════════════════════════

"""
    _as_weights(dates, W, source = "")

`.as_weights`: Gewichts-Frame bauen und prüfen (nicht endliche und negative
Werte → 0, Zeilen auf Summe 1); `W` Matrix, `NamedMat` oder `RFrame`.
"""
function _as_weights(dates, W, source = "")
    if W isa RFrame
        return _as_weights_m(dates, reduce(hcat, [_num(W[c]) for c in names(W)]), names(W), source)
    elseif W isa NamedMat
        return _as_weights_m(dates, Matrix{Float64}(W.data), W.colnames, source)
    end
    M = W isa AbstractVector ? reshape(_num(W), :, 1) : Float64[_isna(v) ? NA : Float64(v) for v in W]
    _as_weights_m(dates, M, nothing, source)
end

function _as_weights_m(dates, M::AbstractMatrix, cols, source = "")
    # seit 1.6.7 im Kern (sl_tac_weights, core/slc_tac.cpp): nicht endlich und negativ -> 0, Zeilensumme, Teilen
    M, bad = SimLev.SLib.tac_weights(Matrix{Float64}(M))
    bad > 0 && chk_stop("m.as_weights", bad)
    cols === nothing && (cols = size(M, 2) > 1 ? ["X$j" for j in 1:size(M, 2)] : ["W"])
    d = _to_date(dates, "date")
    out = RFrame(vcat("date", String[String(c) for c in cols]), AbstractVector[d, (M[:, j] for j in 1:size(M, 2))...];
                 class = ["SimLevWeights", "data.frame"])
    SimLev.attrs(out)["source"] = source
    out
end

"""
    _period_last(dates, every)

`.period_last`: Zeilennummern (1-basiert) der letzten Zeile jeder Periode
(`"day"`, `"week"` = ISO-Woche, `"month"`, `"quarter"`, `"year"`).
"""
function _period_last(dates, every)
    every in ("day", "week", "month", "quarter", "year") || chk_stop("b2b.m_period_last")
    d = dates isa AbstractVector{Date} ? dates : _to_date(dates, "date")
    # seit 1.6.7 im Kern (sl_kal_period_last, core/slc_kal.cpp)
    SimLev.SLib.kal_period_last(Float64[Dates.value(z) - 719163 for z in d], every)
end

"`.hold_rows` auf einer Matrix: Werte an Entscheidungszeilen bis zur nächsten halten (davor NA; seit 1.6.7 im Kern)."
_hold_rows_m(n::Integer, rows, M::AbstractMatrix) =
    SimLev.SLib.kal_hold(Int(n), Float64[Float64(r) for r in rows], Matrix{Float64}(M))

"""
    _hold_rows(n, rows, M)

`.hold_rows`: Werte der Zeilen von `M` an den Entscheidungszeilen `rows` bis
zur nächsten Entscheidung halten (`NamedMat` mit den Spaltennamen von `M`).
"""
function _hold_rows(n, rows, M)
    cn = M isa NamedMat ? M.colnames : M isa RFrame ? names(M) : nothing
    A = M isa NamedMat ? Float64.(M.data) : M isa RFrame ? reduce(hcat, [_num(M[c]) for c in names(M)]) : Float64.(M)
    out = _hold_rows_m(Int(n), Int[Int(r) for r in (rows isa Real ? [rows] : rows)], A)
    cn === nothing ? out : NamedMat(out; colnames = cn)
end

# ═══════════════════════════════════════════════════════════════════════════
# signal_state, momentum_score
# ═══════════════════════════════════════════════════════════════════════════

_sig_part(s, k) = s isa NamedTuple ? getfield(s, Symbol(k)) : s isa AbstractDict ? (haskey(s, k) ? s[k] : s[Symbol(k)]) :
                  getproperty(s, Symbol(k))
_has_buy(w) = (w isa RList && haskey(w, "buy") && w["buy"] !== nothing) ||
              (w isa NamedTuple && haskey(w, :buy) && w.buy !== nothing) ||
              (w isa AbstractDict && !(w isa RList) && (haskey(w, "buy") || haskey(w, :buy)))

"R-Zeichenvektor? Text, Vektor mit Elementtyp Text (auch `Union{Missing,String}`, nur aus `missing`) oder mit mindestens
einem Text (`missing`/`nothing` daneben gilt als `NA_character_`)."
function _is_chr(v)
    v isa AbstractString && return true
    v isa Union{AbstractVector,Tuple} || return false
    T = v isa AbstractVector ? Base.nonnothingtype(nonmissingtype(eltype(v))) : Union{}
    return (T !== Union{} && T <: AbstractString) || any(x -> x isa AbstractString, v)
end

"Logischer Vektor mit NA → (Werte, NA-Maske)."
function _lgl(v)
    a = v isa Union{AbstractVector,Tuple} ? collect(v) : [v]
    na = Bool[x === missing || x === nothing || (x isa AbstractFloat && isnan(x)) for x in a]
    val = Bool[na[i] ? false : Bool(a[i] != 0) for i in eachindex(a)]
    (val, na)
end

# Schlüssel einer Liste (RList, Dict, NamedTuple) als Text; `nothing` für andere Typen
_keys_str(r) = r isa NamedTuple ? [String(k) for k in keys(r)] : r isa AbstractDict ? [string(k) for k in keys(r)] : nothing

"Länge eines Signalvektors (Wahrheitswerte oder Zahlen 0/1, NA erlaubt, eindimensional) oder `nothing`."
function _e5_sigvec_len(@nospecialize(v))
    (v isa SimLev.RFmt.RFactor || v isa AbstractString || v === nothing) && return nothing
    v isa RVector && (v = v.values)
    a = v isa Union{Bool,Real,Missing} ? Any[v] : v isa AbstractVector ? v : nothing
    a === nothing && return nothing
    # Textvektor (auch nur aus missing, z. B. Union{Missing,String}[missing], seit 1.6.4 auch mit nothing im
    # Elementtyp wie _is_chr) wie R NA_character_: kein Signal
    T = Base.nonnothingtype(nonmissingtype(eltype(a)))
    T !== Union{} && T <: AbstractString && return nothing
    for e in a
        (e === missing || e isa Bool) && continue
        (e isa Real && (isnan(Float64(e)) || Float64(e) == 0 || Float64(e) == 1)) && continue
        return nothing
    end
    return length(a)
end

"Signal `(buy, sell)`: beide vorhanden, je Wahrheitswerte oder 0/1 (NA erlaubt), gleich lang (R `.e5_signal`; seit 1.6.4)."
function _e5_signal(@nospecialize(signal), fn, i = nothing)
    ks = _keys_str(signal)
    ok = ks !== nothing && "buy" in ks && "sell" in ks
    if ok
        lb = _e5_sigvec_len(_sig_part(signal, "buy")); ls = _e5_sigvec_len(_sig_part(signal, "sell"))
        ok = lb !== nothing && lb == ls
    end
    ok || (i === nothing ? chk_stop("e5.signal", fn) : chk_stop("e5.when", fn, i))
    return signal
end

"""
    signal_state(signal; initial = false)

Signale in einen dauerhaften Zustand übersetzen.

`true` ab einem Kaufsignal bis zum nächsten Verkaufssignal (wie die Ein-/Ausstiegslogik von `simulation()`).
Zeilen, in denen beide Signale `false` sind (z. B. innerhalb eines Hysterese-Bands) oder beide `true`, ändern
den Zustand nicht. So lassen sich Signale als "investiert ja/nein" auswerten oder als Bedingung in
`tactical_rules()` verwenden (dort geschieht die Umwandlung automatisch).

# Argumente
- `signal`: `RList("buy" => …, "sell" => …)` mit logischen Vektoren gleicher Länge (z. B. aus `signal_sma()`);
  NA vorher durch `false` ersetzen (die Signal-Bausteine liefern keine NA).
  Seit 1.6.4 nur TRUE/FALSE oder 0/1 (NA erlaubt) und gleiche Länge, sonst Fehler.
- `initial`: Logischer Zustand vor dem ersten Signal (Standard `false` = nicht investiert).

# Rückgabe
Logischer Vektor gleicher Länge (`true` = investiert).

# Beispiel
```julia
using SimLev
x = [100, 102, 105, 103, 99, 97, 100, 104]
println(signal_state(RList("buy" => x .> 101, "sell" => x .< 98)))
```
"""
function signal_state(signal; initial = false)
    _e5_signal(signal, "signal_state")                     # seit 1.6.4
    initial = chk_bool1(initial, "signal_state", "initial")
    bv = _sig_part(signal, "buy"); sv = _sig_part(signal, "sell")
    # Text lehnt _e5_signal ab wie R (seit 1.6.4 ohne die Fehler von R's ifelse(b & !s, …), bis dahin bei
    # Textvektoren mit nothing im Elementtyp nur aus missing erreichbar)
    b, bna = _lgl(bv)
    s, sna = _lgl(sv)
    # buy und sell gleich lang (_e5_signal; seit 1.6.4 ohne Recyceln); seit 1.6.7 im Kern (sl_sig_state)
    return SimLev.SLib.sig_state(_sig_ereignis(b, bna), _sig_ereignis(s, sna), Bool(initial))
end
# Funktionsgrenze (seit 1.6.1): `_sig_part` liefert `Any`; Ereignisspalte als Float64 (fehlend NaN) mit festen Typen
_sig_ereignis(v::Vector{Bool}, na::Vector{Bool}) = Float64[na[i] ? NaN : (v[i] ? 1.0 : 0.0) for i in eachindex(v)]

# Gewichte je Rückblick (seit 1.6.6): Zahlen (kein Wahrheitswert), eindimensional, Länge m, endlich (R is.numeric,
# is.finite); sonst nothing
function _weights_ok(@nospecialize(w), m)
    w isa RVector && (w = w.values)
    w isa Bool && return nothing
    w isa Real && (w = [w])
    w isa AbstractVector || return nothing
    all(e -> e isa Real && !(e isa Bool), w) || return nothing
    v = Float64[Float64(e) for e in w]
    (length(v) == m && all(isfinite, v)) || return nothing
    return v
end

"""
    momentum_score(data, assets; lookbacks = [1, 3, 6, 12], type = "average", weights = nothing, unit = "months")

Momentum-Score: mittlere Rendite über mehrere Rückblicke (Kalendermonate).

Mittlere Rendite über mehrere Rückblicke (Monate, kalenderbasiert) je Anlage, z. B. der "13612"-Score (1, 3,
6, 12 Monate). Mit `type = "13612w"` gewichtet wie bei Keller & Keuning: (12 r_1 + 4 r_3 + 2 r_6 + r_12) / 4.
Seit 1.6.6 mit eigenen Gewichten je Rückblick (`weights`: Score w_1 r_1 + w_2 r_2 + …, Summe
von links; `weights = [3, 1, 0.5, 0.25]` zu `lookbacks = [1, 3, 6, 12]` ist bis auf Rundung gleich `"13612w"`) und
Rückblicken in Handelstagen (`unit = "days"`: Kurs des Handelstags d Handelstage vor dem letzten
Handelstag der Zeile; Handelstage je Anlage wie bei den Indikatoren, siehe `series_trading_days()`: Attribut `filled`
der Tabelle, ohne `filled` bei Kalendertagsdaten mit Sonntagszeilen nur Tage mit verändertem Kurs, Zeilen ohne Kurs
zählen nicht; das Ergebnis des letzten Handelstags gilt auch für die folgenden übrigen Zeilen).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date) und Kursspalten (Niveaus).
  Seit 1.6.4 Datum aufsteigend ohne NA, Kursspalten numerisch (kein Faktor).
- `assets`: Zeichenvektor der Kursspalten.
- `lookbacks`: Rückblicke in Kalendermonaten (Standard `[1, 3, 6, 12]`); bei `type = "13612w"` ignoriert.
  Seit 1.6.4 ganze Zahlen von 1 bis 1200 (kein Blick in die Zukunft); seit 1.6.6 mit `unit = "days"` Handelstage,
  ganze Zahlen von 1 bis 36525.
- `type`: `"average"` (Standard; ungewichtetes Mittel der Renditen) oder `"13612w"` (gewichtet, Rückblicke
  fest 1, 3, 6, 12).
- `weights`: Seit 1.6.6: Gewichte je Rückblick (endliche Zahlen, eine je Rückblick; Standard `nothing` = wie
  `type`); nicht mit `"13612w"`.
- `unit`: Seit 1.6.6: Einheit der Rückblicke, `"months"` (Standard, Kalendermonate) oder `"days"` (Handelstage,
  ganze Zahlen 1 bis 36525); `"days"` nicht mit `"13612w"`.

# Rückgabe
Numerische Matrix Zeilen von `data` x `assets` mit dem Score als Anteil (NA, solange die Historie für den
längsten Rückblick zu kurz ist).

# Details
Die Rendite r_m je Zeile ist der aktuelle Kurs geteilt durch den Kurs der letzten Zeile mit Datum am oder vor
dem Tag m Monate zuvor, minus 1 (als Anteil, 0.05 = 5 %). Hat der Zielmonat weniger Tage, gilt sein letzter
Tag (31.03. minus 1 Monat = 28.02. bzw. 29.02.; in 0.5.0 (Vorfassung vor den Korrekturen) lief der Rückblick wie bei
`seq.Date()` in den Folgemonat über, z. B. auf den 02.03.). Lücken in den Kursen werden per LOCF gefüllt;
Handels- und Kalendertagsdaten funktionieren gleichermassen. Grundlage für `tactical_rotation()`.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 730
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
ms = momentum_score(d, ["aktien", "anleihen"])
println(size(ms))
```
"""
function momentum_score(data, assets; lookbacks = [1, 3, 6, 12], type = nothing, weights = nothing, unit = nothing)
    fn = "momentum_score"
    type = _dp()._e5_match_arg(type, ["average", "13612w"], fn, "type")
    unit = _dp()._e5_match_arg(unit, ["months", "days"], fn, "unit")   # seit 1.6.6
    # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
    data, _o = SimLev.DataPrep._sl_sort_rows(data, fn)
    _o === nothing || return SimLev.DataPrep._sl_zurueck(momentum_score(data, assets; lookbacks = lookbacks, type = type, weights = weights, unit = unit), _o)
    _dp()._e5_data_dates(data, fn, "momentum_score: data\$date")   # seit 1.6.4
    data = SimLev.as_rframe(data)
    d = _to_date(_has(data, "date") ? _col(data, "date") : nothing, "momentum_score: data\$date")
    n = length(d)
    assets = _dp()._e5_names(assets, fn, "assets")
    if unit == "months"
        _dp()._e5_lookbacks(lookbacks, fn)                 # seit 1.6.4 ganze Zahlen 1 bis 1200
    else
        chk_nofactor(lookbacks, fn, "lookbacks")
        chk_intvec(lookbacks, fn, "lookbacks"; lo = 1)
        chk_max(lookbacks, 36525, fn, "lookbacks")
    end
    miss = _setdiff(assets, _df_names(data))
    isempty(miss) || error(SimLev.chk_msg("m.momentum_score", join(miss, ", ")))
    _dp()._e5_numcols(data, assets, fn)
    (type == "13612w" && (weights !== nothing || unit == "days")) && chk_stop("i2.typ_13612w", fn)
    wv = nothing
    if weights !== nothing
        chk_nofactor(weights, fn, "weights")
        nlb = lookbacks isa Union{AbstractVector,Tuple} ? length(lookbacks) : 1
        wv = _weights_ok(weights, nlb)
        wv === nothing && chk_stop("i2.weights", fn, nlb)
    end
    type == "13612w" && (lookbacks = [1, 3, 6, 12])
    lb = lookbacks isa Union{AbstractVector,Tuple} ? collect(lookbacks) : [lookbacks]
    # seit 1.6.0 im Kern (sl_mom_score: Rückblickzeilen ganzzahlig, LOCF, Renditen, Scores); seit 1.6.7 immer (bis
    # 1.6.6 außerhalb der Jahre 1000 bis 9000 ein eigener Rückfallzweig); unsortiert wie findInterval in R ein Fehler
    dd = collect(Date, d)
    dv = Float64[Dates.value(z) - 719163 for z in dd]      # Tage seit 1970-01-01
    lbi = Any[_as_int(m)[1] for m in lb]
    if !isempty(lbi) && any(i -> dv[i+1] < dv[i], 1:length(dv)-1)
        error("'vec' must be sorted non-decreasingly and not contain NAs")
    end
    # seit 1.6.6: unit = "days" zählt Handelstage je Anlage wie die Indikatoren (Kern
    # trading_mask, Modus "auto": Attribut filled, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Zeilen ohne Kurs zählen nicht,
    # seit 1.6.7 Regel "wert" der Maske statt im Kern der Scores)
    IN = SimLev.Indicators
    hmask(a) = IN._mask(Vector{Float64}(_num(_col(data, a))), IN._filled(data, a, dv), dv, IN._MASK["auto"],
                        IN._HANDEL["wert"])[1]
    X = Matrix{Float64}(undef, n, length(assets))
    for (j, a) in enumerate(assets)
        X[:, j] = _num(_col(data, a))
    end
    M = nothing
    if unit == "days"
        M = Matrix{Cint}(undef, n, length(assets))
        for (j, a) in enumerate(assets)
            M[:, j] = hmask(a)
        end
    end
    S = (wv === nothing && unit == "months") ?
        SimLev.SLib.mom_score(dv, Cint[Cint(v) for v in lbi], X, type == "13612w") :
        SimLev.SLib.mom_score2(dv, Cint[Cint(v) for v in lbi], X, type == "13612w", M, wv)
    return NamedMat(S; colnames = assets)
end

# ═══════════════════════════════════════════════════════════════════════════
# tactical_rules
# ═══════════════════════════════════════════════════════════════════════════

# _UserEnv (Umgebung eines Moduls ohne fremde Namen) seit 1.6.4 in util.jl, gemeinsam mit Dependence
const _UserEnv = SimLev._UserEnv

"Bedingung als Text in R-Syntax auswerten (`SimLev.RExpr`): Spalten von `data`, dann Variablen aus `env`."
# Ergebnis einer Bedingung: logisch oder Zahlen 0/1 (NA erlaubt), ohne Dimension (seit 1.6.5)
function _when_ok(v)
    v isa Bool && return true
    v isa Real && return isnan(Float64(v)) || v == 0 || v == 1
    v isa AbstractMatrix && return false
    a = v isa RVector ? v.values : v
    a isa Union{AbstractVector,Tuple} || return false
    return all(x -> x === missing || x isa Bool || (x isa Real && (isnan(Float64(x)) || x == 0 || x == 1)), a)
end

"Namen eines Ausdrucks (R `all.vars`: Symbole ohne Funktionsnamen)."
function _rexpr_vars!(out::Vector{String}, node)
    if node isa AbstractVector
        for z in node
            _rexpr_vars!(out, z)
        end
        return out
    end
    node isa SimLev.RExpr.Node || return out
    if node.head === :sym
        nm = String(node.val)
        nm in out || push!(out, nm)
    elseif node.head === :callx
        _rexpr_vars!(out, node.val)
    end
    if node.head === :call || node.head === :callx
        for a in node.args
            _rexpr_vars!(out, a)
        end
    end
    return out
end

"Operatoren und Funktionen, die Zeile für Zeile rechnen (R `.rule_ew`)."
const _RULE_EW = Set([
    "(", "{", "if", "<-", "=", "!", "-", "+", "&&", "||", "&", "|", "==", "!=", "<", ">", "<=", ">=", "*", "/", "^",
    "%%", "%/%", "%in%", "abs", "sqrt", "exp", "expm1", "log1p", "log2", "log10", "sin", "cos", "tan", "tanh", "atan",
    "floor", "ceiling", "trunc", "sign", "log", "round", "signif", "is.na", "is.nan", "is.finite", "is.infinite",
    "ifelse", "pmin", "pmax", "nchar", "xor", "isTRUE", "isFALSE", "as.numeric", "as.double", "as.integer",
    "as.logical", "as.character", "as.Date", "identity"])

"""
Regeltext und Handelstage (seit 1.6.6; R `.rule_prep`): Vergleiche und elementweise Rechnungen gelten Zeile für Zeile
(wie bis 1.6.5); Teilausdrücke, die über mehrere Zeilen rechnen (Lauf-, Fenster- und Sammelfunktionen, Indizes, eigene
Funktionen), laufen auf den gemeinsamen Handelstagen der Zahlenspalten, die in ihnen stehen (wie `_dep_trading`), ihr
Ergebnis gilt bis zum nächsten dieser Tage fort. Ergebnis (Ausdrücke, K des ganzen Ausdrucks, wenn er selbst so ein
Teilausdruck ist, sonst `nothing`).
"""
function _rule_prep(data, ex)
    N = SimLev.RExpr.Node
    (data isa RFrame && SimLev.nrow(data) > 0) || return ex, nothing
    n = SimLev.nrow(data)
    cols = names(data)
    # seit 1.6.7 auch Spalten mit missing (Union{Missing,Float64}) wie R eine Zahlenspalte mit NA
    num = Set(String[v for v in cols if v != "date" && SimLev.DataPrep._is_numeric_col(data[v])])
    isempty(num) && return ex, nothing
    cache = Dict{Vector{String},BitVector}()
    day = Ref{Union{Nothing,Vector{Float64}}}(nothing)
    top = Ref{Any}(nothing)
    function maske(vs::Vector{String})
        key = sort(vs)
        get!(cache, key) do
            day[] === nothing && (day[] = SimLev.Indicators._tage(SimLev.DataPrep._to_date(data["date"], "date")))
            BitVector(SimLev.Dependence._dep_trading(data, key, day[]))
        end
    end
    function walk(e::SimLev.RExpr.Node, oben::Bool)
        e.head === :call || return e
        f = String(e.val)
        if f in _RULE_EW
            args = copy(e.args)
            changed = false
            for i in ((f == "<-" || f == "=") ? 2 : 1):length(args)
                if args[i].head === :call
                    z = walk(args[i], false)
                    if z !== args[i]
                        args[i] = z
                        changed = true
                    end
                end
            end
            changed || return e
            return N(e.head, e.val, args, copy(e.names), e.line, e.col)
        end
        av = _rexpr_vars!(String[], e)
        vs = String[v for v in av if v in num]
        isempty(vs) && return e
        K = maske(vs)
        all(K) && return e
        oben && (top[] = K)
        return N(:win, (e, findall(K), String[v for v in av if v in cols], n), e.line, e.col)
    end
    out = N[walk(z, true) for z in ex]
    return out, top[]
end

function _eval_when(s, data, env)
    cols = data isa Union{RFrame,NamedTuple,AbstractDict} ? data :
           Dict{String,Any}(c => _col(data, c) for c in _df_names(data))
    SimLev.RExpr.eval_r(s, cols; env = env isa Module ? _UserEnv(env) : env)
end

"`as.logical(v)` mit NA → FALSE."
function _as_logical(v)
    a = v isa Union{AbstractVector,Tuple} ? collect(v isa RVector ? v.values : v) : [v]
    out = falses(length(a))
    for (i, x) in enumerate(a)
        (x === nothing || x === missing) && continue
        if x isa AbstractString
            out[i] = x in ("TRUE", "true", "T", "True")
        elseif x isa Real
            (x isa AbstractFloat && isnan(x)) && continue
            out[i] = x != 0
        end
    end
    collect(out)
end

_rget(r, k) = r isa NamedTuple ? (haskey(r, Symbol(k)) ? getfield(r, Symbol(k)) : nothing) :
              r isa AbstractDict ? (haskey(r, k) ? r[k] : haskey(r, Symbol(k)) ? r[Symbol(k)] : nothing) :
              getproperty(r, Symbol(k))

"""
    tactical_rules(data, rules, default; env = Main)

Regelbasierte taktische Allokation.

Geordnete Bedingungen wählen je Tag ein Zielportfolio; die erste zutreffende Regel gewinnt, sonst gilt
`default`. Bedingungen sind logische Vektoren, Ausdrücke als Zeichenkette (ausgewertet in `data`, z. B.
`"inflation > 3"`) oder Signale aus den Signal-Bausteinen (`RList("buy" => …, "sell" => …)`, als Zustand mit
Hysterese).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (und den in Bedingungen verwendeten Spalten, z. B. aus
  `series_align_macro()`).
- `rules`: Liste von Regeln `(when = ..., weights = (A = 0.6, B = 0.4))`, in Prioritätsreihenfolge. `when`:
  logischer Vektor der Länge `nrow(data)`, Zeichenkette mit einem R-Ausdruck (ausgewertet in `data`, dann in
  der aufrufenden Umgebung) oder `RList("buy" => …, "sell" => …)` (wird mit `signal_state()` in einen Zustand
  übersetzt); NA gilt als `false`. `weights`: benannter Vektor Kursspalte -> Gewicht als Anteil.
  Seit 1.6.4 je Regel nur die Felder when und weights; Gewichte endlich und >= 0. `when` darf auch eine Funktion
  von `data` sein (wie in R seit 1.6.4); Regeltexte gelten in allen drei Sprachen im gemeinsamen Umfang (Spalten,
  Variablen und eigene Funktionen aus `env` ohne die Namen aus `Base`/`Core`, Operatoren, `if` und die Funktionen
  von `SimLev.RExpr`; R lehnt seit 1.6.4 Texte außerhalb davon ebenso ab).
  Handelstage: Vergleiche und elementweise Rechnungen (z. B. `"spx > 100 & zins < 3"`) gelten Zeile für Zeile, auch
  mit Spalten, die sich selten ändern (Zins, Schwelle). Nur Teilausdrücke, die über mehrere Zeilen rechnen (cumsum,
  cummax, cummin, cumprod, diff, mean, median, sd, var, quantile, min, max, sum, any, all, length, c, rev, which,
  head, tail, rep, Indizes wie `A[-length(A)]` und eigene Funktionen), laufen seit 1.6.6 auf den gemeinsamen
  Handelstagen der Zahlenspalten, die in ihnen stehen (Attribut `filled` von `data`, ohne `filled` die Regel der
  Indikatoren; Tage ohne Kurs zählen nicht); ihr Ergebnis gilt bis zum nächsten dieser Handelstage fort (vor dem
  ersten NA). `A[-length(A)]` heißt also „voriger Handelstag von A“. Bis 1.6.5 auf allen Zeilen. Eine Sammelfunktion
  (mean, median, sd, var, quantile, min, max, sum, any, all, length) ergibt seit 1.7.0 einen Wert für alle Zeilen,
  auch wenn ihre Spalten genau einen Handelstag haben (bis 1.6.6 galt er dann erst ab diesem Tag, davor NA). Seit
  1.7.0 zählen Spalten mit fehlenden Werten auch in Python (Typ object mit None) und Julia (missing) als
  Zahlenspalten. Seit 1.7.0 nennt
  ein Fehler beim Zerlegen oder Auswerten eines Regeltexts Funktion, Regelnummer und Ausdruck („tactical_rules: Regel
  2, Ausdruck 'Z > 1': object 'Z' not found“).
- `default`: Benannter Gewichtsvektor (Anteile) für Zeilen, in denen keine Regel zutrifft.
- `env`: Modul, in dem freie Variablen und Funktionen der Bedingungen gesucht werden (Standard `Main`; seit 1.6.4
  ohne die Namen aus `Base`/`Core`).

# Rückgabe
`SimLevWeights`: Tabelle (RFrame) mit `date` und je Anlage einer Spalte Zielgewicht (Anteil, Zeilensumme 1),
mit Attributen `regime` (Nummer der aktiven Regel je Zeile, 0 = `default`) und `source`. `print()` zeigt
Mittel, Minimum, Maximum und letztes Gewicht in Prozent sowie die Zahl der Wechsel, `plot()` die Gewichte als
gestapelte Flächen.

# Details
Entschieden wird in jeder Zeile (kein Rhythmus); das Zielgewicht gilt als nach Schluss des Tages bekannt.
Gehandelt wird erst in `tactical_simulation()`, dort mit Verzögerung `lag` und optionalem Pflegerhythmus
`rebalance`. Gewichte werden je Zeile auf die Summe 1 normiert (negative Werte als 0); Anlagen, die nur in
anderen Regeln vorkommen, erhalten 0.

Fehlende Werte sind ein Zustand (`NaN`, `SimLev.NA` ist ein Name dafür): `is.na` erkennt jeden fehlenden Wert,
`is.nan` ist dafür `false` und unterscheidet nicht mehr zwischen NA und NaN (bis 1.6.6 schon).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 500
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["A"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["B"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
w = tactical_rules(d, [(when = signal_sma(d["A"], 200), weights = (A = 1,))], (B = 1,))
println(w)
```
"""
function tactical_rules(data, rules, default; env = Main)
    fn = "tactical_rules"
    data = SimLev.DataPrep._sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    _dp()._e5_data_dates(data, fn, "date")                 # seit 1.6.4
    data = SimLev.as_rframe(data)
    n = _nrow(data)
    (rules isa Union{AbstractVector,Tuple} && !(rules isa AbstractVector{<:Pair})) ||   # leer: nur default
        chk_stop("liste", fn, "rules")
    rules = collect(rules)
    for (i, r) in enumerate(rules)
        ks = _keys_str(r)
        (ks !== nothing && "when" in ks && "weights" in ks) || chk_stop("e5.regel", fn, i)
        bad = [k for k in ks if !(k in ("when", "weights"))]
        isempty(bad) || chk_stop("e5.regel_feld", fn, bad[1], i)
        _dp()._e5_weights(_rget(r, "weights"), fn, "rules[[$i]]\$weights")
        w = _rget(r, "when")
        if _keys_str(w) !== nothing
            _e5_signal(w, fn, i)
        elseif !(w isa AbstractString || w isa Function || _is_chr(w) || _e5_sigvec_len(w) !== nothing)
            chk_stop("e5.when", fn, i)
        end
    end
    _dp()._e5_weights(default, fn, "default")
    nm_all = String[]
    for r in rules
        nm, _ = _named(_rget(r, "weights"))
        nm === nothing || append!(nm_all, nm)
    end
    dn, _ = _named(default)
    assets = _unique(vcat(nm_all, dn === nothing ? String[] : dn))
    cond = falses(n, length(rules))
    # seit 1.6.5: je Regel genau ein Ausdruck; Ergebnis eines Ausdrucks oder einer Funktion wie ein
    # Vektor geprüft (logisch oder 0/1, NA erlaubt); Längenmeldung mit Regel und beiden Längen
    for (j, r) in enumerate(rules)
        w = _rget(r, "when")
        checked = false
        K = nothing
        v = if w isa AbstractString || (!_has_buy(w) && !(w isa Function) && _is_chr(w))
            txt = w isa AbstractString ? String(w) : join([z isa AbstractString ? String(z) : "NA" for z in w], "\n")
            # seit 1.6.7: Fehler beim Zerlegen und Auswerten mit Funktion, Regel und Ausdruck (Meldung regel_text)
            ex = SimLev._regel_fang(() -> SimLev.RExpr.parse_r(txt; kurz = true), fn, txt, j)
            length(ex) == 1 || chk_stop("b2.when_mehrere", fn, j)
            checked = true
            # seit 1.6.6: Teilausdrücke über mehrere Zeilen auf Handelstagen (_rule_prep), Vergleiche zeilenweise
            ex, K = SimLev._regel_fang(() -> _rule_prep(data, ex), fn, txt, j)
            SimLev._regel_fang(() -> _eval_when(ex, data, env), fn, txt, j)
        elseif _has_buy(w)
            signal_state(w)
        elseif w isa Function
            checked = true
            w(data)
        else
            w
        end
        checked && !_when_ok(v) && chk_stop("e5.when", fn, j)
        v = _as_logical(v)
        # Längenmeldung: rechnet der ganze Ausdruck über mehrere Zeilen auf Handelstagen, mit deren Zahl
        length(v) == n || chk_stop(K === nothing ? "b2.when_laenge" : "m2.when_laenge_hdl", fn, j, length(v),
                                   K === nothing ? n : count(K))
        cond[:, j] = v
    end
    function vec_(w)
        nm, vals = _named(w)
        v = zeros(length(assets))
        nm === nothing && return v
        for (k, x) in zip(nm, vals)
            v[findfirst(==(k), assets)] = x
        end
        v
    end
    P = vcat(reshape(vec_(default), 1, :), (reshape(vec_(_rget(r, "weights")), 1, :) for r in rules)...)
    # erste Regel mit true je Zeile, sonst 0; seit 1.6.7 im Kern (sl_tac_regime, core/slc_tac.cpp)
    regime, W = n > 0 ? SimLev.SLib.tac_regime(Matrix{Float64}(cond), Matrix{Float64}(P)) :
                        (Int[], zeros(0, length(assets)))
    out = _as_weights_m(_col(data, "date"), W, assets, "rules")
    SimLev.attrs(out)["regime"] = regime
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# tactical_rotation
# ═══════════════════════════════════════════════════════════════════════════

"""
Schwankung einer Anlage für `tactical_rotation(weighting = "inverse_vol")` (R `.rot_vol`; seit 1.6.6):
Wurzel des Mittels der quadrierten Log-Renditen der letzten `n` Handelstage, je Zeile (Nicht-Handelstage mit dem
Vorwert, vor dem ersten vollen Fenster NA); mindestens sqrt(1e-12). Handelstage wie die Indikatoren (Kern
`trading_mask`, Modus "auto") mit endlichem Log-Kurs (seit 1.6.7 Regel "positiv" der Maske); seit 1.6.7 die Rechnung im
Kern (`rot_vol`, `core/indicator_signal.h`), die Warnung von `log` bei negativem Kurs aus dem Zähler des Kerns.
"""
function _rot_vol(data, a, day::Vector{Float64}, n::Integer)
    IN = SimLev.Indicators
    x = Vector{Float64}(_num(_col(data, a)))
    mask, _, _ = IN._mask(x, IN._filled(data, a, day), day, IN._MASK["auto"], IN._HANDEL["positiv"])
    vol, neg = IN._rotvol(x, mask, n)
    neg > 0 && @warn "NaNs produced"
    return vol
end

"""
    tactical_rotation(data, assets; top = 1, safe = nothing, absolute = true, canary = nothing,
                      breadth = nothing, lookbacks = [1, 3, 6, 12], type = "average",
                      every = "month", weighting = "equal", vol_window = 63)

Momentum-Rotation, Dual Momentum und Canary-Schutz.

An jedem Entscheidungstermin (Periodenende) werden die Anlagen nach ihrem Momentum-Score sortiert und die
besten `top` gehalten.

- **Absolutes Momentum** (`absolute = true`, Dual Momentum angelehnt an Antonacci): Ein gewählter Platz mit
  negativem Score geht an die beste sichere Anlage aus `safe`. Der Filter prüft Score < 0, also die Rendite gegen
  null; bei Antonacci ist es die Überrendite über Treasury Bills.
- **Canary/Breite** (`canary`, Keller & Keuning): Bei b Canary-Anlagen mit negativem Score geht der Anteil
  min(1, b / B) an die sichere Anlage (B = `breadth`).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date) und Kursspalten (Niveaus) aller Anlagen aus
  `assets`, `safe` und `canary`.
- `assets`: Zeichenvektor der Risikoanlagen für die Rotation.
- `top`: Anzahl gehaltener Anlagen (Standard 1; 1 bis Anzahl `assets`).
  Seit 1.6.4 ganze Zahl ohne Abschneiden.
- `safe`: Zeichenvektor der sicheren Anlage(n); bei mehreren wird die mit dem besten Score gewählt. Pflicht,
  wenn `absolute = true` (Standard) oder `canary` gesetzt ist (sonst Fehler).
- `absolute`: Logisch: absoluten Momentum-Filter anwenden (Standard `true`; Score < 0 => sichere Anlage).
- `canary`: Optional Zeichenvektor der Canary-Anlagen (Standard `nothing` = kein Canary-Schutz).
- `breadth`: Schutzschwelle B als Anzahl Anlagen (mindestens 1; Standard `nothing` = Anzahl Canary-Anlagen).
  Seit 1.6.4 ganze Zahl.
- `lookbacks`, `type`: Siehe `momentum_score()` (Rückblicke in Monaten; `"average"` oder `"13612w"`).
- `every`: Entscheidungsrhythmus: `"month"` (Standard), `"week"` (ISO-Woche) oder `"quarter"`.
- `weighting`: Gewichtung der gewählten Anlagen: `"equal"` (Standard) oder `"inverse_vol"` (umgekehrt proportional zur
  Wurzel der mittleren quadrierten Log-Renditen der letzten `vol_window` Handelstage der Anlage). Seit 1.6.6
  zählen nur Handelstage je Anlage wie bei den Indikatoren (siehe `series_trading_days()`):
  aufgefüllte Tage (Attribut `filled` der Tabelle aus `series_align()`; ohne `filled` bei Kalendertagsdaten mit
  Sonntagszeilen Tage mit unverändertem Kurs) und fehlende Kurse gehen nicht in die Schwankung ein; die Rendite eines
  Handelstags reicht bis zum vorigen Handelstag der Anlage. Die Termine liegen erst dort, wo jede gewählte Anlage ein
  volles Fenster hat; an anderen Zeilen gilt der Wert des letzten Handelstags. Bis 1.6.5 waren es die letzten 63 bzw.
  `vol_window` Zeilen mit Nullrenditen an aufgefüllten Tagen (bei Kalendertagsdaten eine um rund 15 bis 20 Prozent zu
  kleine Schwankung) und Termine ab Zeile `vol_window`; bis 1.6.3 brach jeder Termin vor Zeile 63 ab.
  Die Schwankung ist hier eine realisierte Schwankung ohne Mittelwertabzug (Mittelwert 0 wie bei RiskMetrics)
  aus Log-Renditen eines kurzen Fensters je Anlage. `portfolio_optimize(method = "inverse_vol")` nimmt dagegen die
  Standardabweichung der einfachen Periodenrenditen mit Mittelwertabzug (die Diagonale der Kovarianz nach `cov`)
  über das ganze Fenster. Im Normalfall unterscheiden sich die Gewichte kaum (in Beispielen um weniger als einen
  Prozentpunkt); bei einer Anlage mit starkem Trend zählt der Trend hier als Schwankung, ihr Gewicht fällt dann
  deutlich kleiner aus.
- `vol_window`: Seit 1.6.5: Fenster der Schwankung für `weighting = "inverse_vol"` (ganze Zahl ≥ 2, Standard 63); seit
  1.6.6 in Handelstagsrenditen je Anlage (bis 1.6.5 in Zeilen).

# Rückgabe
`SimLevWeights` (Tabelle (RFrame) mit `date` und Zielgewichten je Anlage aus `assets` und `safe`, Anteile) mit
Attributen `scores` (Matrix der Momentum-Scores aller Anlagen je Zeile) und `decision_rows` (Zeilennummern der
Entscheidungstermine).

# Details
Entscheidungstermine sind (seit 1.7.0) die letzten Handelstage, an denen mindestens eine Anlage aus `assets`, `safe` und
`canary` handelt (bis 1.6.6 die letzten Zeilen, in Kalendertabellen oft ein Wochenende), jeder Periode von `every`, ab
dem ersten Termin, an
dem mindestens `top` Anlagen einen Score haben. Das Zielgewicht gilt ab dem Termin bis zum nächsten; davor
liegt alles in `safe[1]` (ohne `safe` in `assets[1]`). `every` legt nur den Entscheidungsrhythmus fest;
gehandelt wird in `tactical_simulation()` (Verzögerung `lag`, Pflegerhythmus `rebalance`). Die Rückblicke der Scores
zählen Kalendermonate vom Entscheidungstag zum selben Monatstag (wie `momentum_score()`), nicht von Monatsende zu
Monatsende: ein Termin am Freitag, dem 29., blickt auf den 29. des Vormonats.

# Literatur
Antonacci, G. (2014), Dual Momentum Investing; Keller, W. J. & Keuning, J. W. (2018), Breadth Momentum and the
Canary Universe: Defensive Asset Allocation (DAA), SSRN 3212862.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1460
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
d["geld"] = 100 .* cumprod(fill(1 + 0.01 / 365, n))
println(tactical_rotation(d, ["aktien", "anleihen"]; safe = "geld"))
```

# Canary-Anlagen ohne Score (seit 1.7.0)
Eine Canary-Anlage ohne Score an einem Termin (etwa vor ihrem Kursbeginn oder vor dem längsten Rückblick) zählt dort
als nicht negativ, also nicht als Warnsignal; eine Warnung nennt die Zahl solcher Termine und den ersten. Eine
Canary-Spalte ganz ohne Kurs (kein endlicher Wert) ist ein Fehler.
"""
function tactical_rotation(data, assets; top = 1, safe = nothing, absolute = true, canary = nothing, breadth = nothing,
                           lookbacks = [1, 3, 6, 12], type = nothing, every = nothing, weighting = nothing,
                           vol_window = 63)
    fn = "tactical_rotation"
    type = _dp()._e5_match_arg(type, ["average", "13612w"], fn, "type")
    every = _dp()._e5_match_arg(every, ["month", "week", "quarter"], fn, "every")
    weighting = _dp()._e5_match_arg(weighting, ["equal", "inverse_vol"], fn, "weighting")
    # seit 1.6.4: Datum, Namen, Wahrheitswert, ganze Zahlen; Meldungen ohne Eingabewert
    data = SimLev.DataPrep._sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    _dp()._e5_data_dates(data, fn, "momentum_score: data\$date")
    data = SimLev.as_rframe(data)
    assets = _dp()._e5_names(assets, fn, "assets")
    safe = (v = _dp()._e5_names(safe, fn, "safe"; null_ok = true); v === nothing ? String[] : v)
    canary = (v = _dp()._e5_names(canary, fn, "canary"; null_ok = true); v === nothing ? String[] : v)
    absolute = chk_bool1(absolute, fn, "absolute")
    _dp()._e5_lookbacks(lookbacks, fn)
    (absolute || !isempty(canary)) && isempty(safe) && error(SimLev.chk_msg("m.tactical_rotation"))
    top = Int(chk_int1(top, fn, "top"; lo = 1))
    top > length(assets) && chk_stop("m.tactical_rotation_2", length(assets))
    breadth === nothing || (breadth = chk_int1(breadth, fn, "breadth"; lo = 1))
    vol_window = Int(chk_int1(vol_window, fn, "vol_window"; lo = 2, hi = 2147483647))   # seit 1.6.5
    allc = _unique(vcat(assets, safe, canary))
    # seit 1.6.7: eine Canary-Spalte ganz ohne Kurs ist ein Fehler (bis 1.6.6 zählte sie still als nicht negativ)
    leer = String[a for a in canary if a in _df_names(data) && !any(isfinite, _dp()._as_numeric(_col(data, a)))]
    isempty(leer) || chk_stop("k.canary_leer", join(["'" * a * "'" for a in leer], ", "))
    Sm = momentum_score(data, allc; lookbacks = lookbacks, type = type)
    S = Sm.data
    ci = Dict(a => j for (j, a) in enumerate(allc))
    d = _to_date(_col(data, "date"), "data\$date")
    n = length(d)
    # inverse_vol: Schwankung je Anlage über die letzten vol_window Handelstagsrenditen (seit 1.6.6;
    # bis 1.6.5 vol_window Zeilen mit Nullrenditen an aufgefüllten Tagen); Termine erst, wenn jede gewählte Anlage ein
    # volles Fenster hat (bis 1.6.5 ab Zeile vol_window; bis 1.6.3 Abbruch bei jedem früheren Termin)
    vol = nothing
    if weighting == "inverse_vol"
        day = SimLev.Indicators._tage(d)
        vol = Matrix{Float64}(undef, n, length(assets))
        for (j, a) in enumerate(assets)
            vol[:, j] = _rot_vol(data, a, day, vol_window)
        end
    end
    # seit 1.6.7 im Kern (sl_tac_rotation, core/slc_tac.cpp): Termine, Auswahl stabil absteigend, Gewichte je Termin,
    # Halten; eigene Meldung, wenn kein Termin bleibt, und Hinweis auf Termine, die nach dem ersten entfallen (seit 1.6.6)
    out_assets = _unique(vcat(assets, safe))
    oi = Dict(a => j for (j, a) in enumerate(out_assets))
    BB = breadth === nothing ? NaN : Float64(breadth isa AbstractVector ? breadth[1] : breadth)
    H, rows, code, aus_n, aus_row, aus_a, los_a, can_n, can_row = SimLev.SLib.tac_rotation(
        SimLev.Indicators._tage(d), every, Matrix{Float64}(S), [ci[a] for a in assets], [ci[a] for a in safe],
        [ci[a] for a in canary], top, Bool(absolute), BB, vol, [oi[a] for a in assets], [oi[a] for a in safe],
        length(out_assets); handel = _tac_tage(data, allc, SimLev.Indicators._tage(d)))   # seit 1.6.7
    code == 1 && chk_stop("bs.rot_kein_termin", fn, vol_window, assets[los_a])
    aus_n > 0 && _message(SimLev.chk_msg("bs.rot_ausgelassen", fn, aus_n, vol_window, string(d[aus_row]), assets[aus_a]))
    code == 2 && chk_stop("b2b.m_tactical_rotation_2")
    # seit 1.6.7: Termine, an denen eine Canary-Anlage keinen Score hat (zählt dort als nicht negativ), mit Warnung
    can_n > 0 && _warn(SimLev.chk_msg("k.canary_ohne", can_n, length(rows), string(d[can_row])))
    out = _as_weights_m(d, H, out_assets, "rotation")
    SimLev.attrs(out)["scores"] = Sm
    SimLev.attrs(out)["decision_rows"] = rows
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# Zielvolatilität, bedingte Volatilitätssteuerung
# ═══════════════════════════════════════════════════════════════════════════

"Gemeinsame Prüfung der Volatilitätssteuerung (R `.e5_risk_check`; seit 1.6.4)."
function _e5_risk_check(fn, data, weights, safe, window, ppy)
    _dp()._e5_data_dates(data, fn, "data\$date")
    if !_isweights(weights)
        _is_numeric_named(weights) || chk_stop("b2b.m_e5_risk_check")
        _dp()._e5_weights(weights, fn, "weights")
    end
    safe = chk_name1(safe, fn, "safe")
    window = chk_int1(window, fn, "window"; lo = 2, hi = 2147483647)   # seit 1.6.5 mit Obergrenze
    ppy = chk_num1(ppy, fn, "ppy"; lo = 0, lo_open = true, null_ok = true)
    wn = _isweights(weights) ? names(weights)[2:end] : (nm = _named(weights)[1]; nm === nothing ? String[] : nm)
    nms = _df_names(data)
    _dp()._e5_numcols(data, [c for c in _unique(vcat(wn, [String(safe)])) if c in nms], fn)
    # seit 1.6.7: eine Risikoanlage ohne Schwankung bricht mit dem Spaltennamen ab (die sichere Anlage darf es sein)
    rk = String[c for c in _unique(String.(wn)) if c != String(safe) && c in nms]
    isempty(rk) || SimLev.flach_stop(fn, hcat([Float64.(_num(_col(data, a))) for a in rk]...), rk; kurse = true)
    return safe, window, ppy
end

"`.risk_vol`: Risiko je Zeile mit den Gewichten der Zeile (seit 1.6.5; Kern op 3)."
function _risk_vol(data, weights, safe, window, ppy; measure = 0, q = 2.0, alpha = 0.05, est = 0, lam = 0.94)
    d = _to_date(_col(data, "date"), "data\$date")
    n = length(d)
    if !_isweights(weights)
        _is_numeric_named(weights) || chk_stop("b2b.m_e5_risk_check")
        nm, vals = _named(weights)
        weights = _as_weights_m(d, repeat(reshape(vals, 1, :), n, 1), nm, "static")
    end
    _has(data, safe) || chk_stop("b2b.m_risk_vol", safe)
    risky = _setdiff(names(weights)[2:end], [safe])
    miss = _setdiff(risky, _df_names(data))
    isempty(miss) || error(SimLev.chk_msg("m.risk_vol", join(miss, ", ")))
    wd = _to_date(weights["date"], "date")
    (SimLev.nrow(weights) != n || !isequal(Float64[_dnum(z) for z in wd], Float64[_dnum(z) for z in d])) &&
        chk_stop("b2b.m_risk_vol_2")
    Wr = _wmat(weights, risky)
    rolling = ppy == "rolling"
    # seit 1.6.7 im Kern (sl_tac_risk_vol, core/slc_tac.cpp): Kurse fortgeschrieben (führende NA bleiben), Renditen,
    # Gewichte je Zeile normiert, Portfoliorendite mit den Gewichten des Vortags, Bewegungstage, ppy, Risikomaß je Zeile
    mode = rolling ? 2 : (ppy === nothing ? 1 : 0)
    # seit 1.6.7 ppy aus den Handelstagen der Risikoanlagen (bis 1.6.6 aus den Bewegungstagen des gehaltenen Portfolios)
    tg = SimLev.Indicators._tage(d)
    hd = _tac_handel(data, risky, tg)
    rs, pr, mv, ppy_k, vol, vm, code = SimLev.SLib.tac_risk_vol(Vector{Float64}[Vector{Float64}(_num(_col(data, a))) for a in risky],
        Matrix{Float64}(Wr), tg, Int(window), mode, mode == 0 ? Float64(ppy) : NaN, Int(measure),
        Float64(q), Float64(alpha), Int(est), Float64(lam); handel = Cint[h ? 1 : 0 for h in hd])
    code == 1 && error("SimLev: C-Hülle der geteilten Kerne (Code 5): research_vec: Abmessungen passen nicht (op 3)")   # wie bis 1.6.6
    ppy = mode == 0 ? Float64(ppy) : ppy_k
    move = mv .== 1
    (d = d, n = n, risky = risky, Wr = Wr, rs = rs, move = move, ppy = ppy, pr = pr, vol_move = vm, vol = vol)
end

"""
Handelstage der Risikoanlagen (seit 1.6.7; Kern trading_mask: Attribut filled der Spalte, sonst Regel auto, Zeilen ohne
Kurs zählen nicht): eine Zeile zählt, wenn mindestens eine Risikoanlage handelt (R `.tac_handel`).
"""
function _tac_handel(data, risky, day)
    IN = SimLev.Indicators
    fm = data isa SimLev.RFrame ? get(SimLev.attrs(data), "filled", nothing) : nothing
    fc = fm isa SimLev.RFrame && SimLev.nrow(fm) == length(day) ? names(fm) : String[]
    hd = falses(length(day))
    for a in risky
        x = Vector{Float64}(_num(_col(data, a)))
        f = a in fc ? Bool[v === true for v in fm[a]] : nothing
        mk, _, _ = IN._mask(x, f, f === nothing ? Vector{Float64}(day) : nothing, IN._MASK[f === nothing ? "auto" : "filled"],
                            IN._HANDEL["wert"])
        hd .|= (mk .!= 0)
    end
    return hd
end

"""Handelstage der Taktik (R `.tac_tage`; seit 1.6.7: Termine, Entscheidungen und lag): eine Zeile zählt, wenn
mindestens eine der Anlagen handelt (wie die Tage, an denen `simulation()` handelt; `_tac_handel`). Ohne Anlage in data
`nothing` (alle Zeilen)."""
function _tac_tage(data, assets, day)
    data isa SimLev.RFrame || return nothing
    nms = _df_names(data)
    as = String[a for a in _unique(String[string(x) for x in assets]) if a in nms]
    isempty(as) && return nothing
    return Vector{Bool}(_tac_handel(data, as, Vector{Float64}(day)))
end

"`.risk_weights`: Risikoteil mit Exposure skalieren, Rest in die sichere Anlage."
function _risk_weights(rv, expo, safe, source, regel::Integer = 0)
    # seit 1.6.7 im Kern; regel 1 (scope = "portfolio"): Risikoteil je Zeile auf Summe 1, expo = Risikoanteil des Depots
    W = SimLev.SLib.tac_risk_weights(Matrix{Float64}(rv.Wr), Vector{Float64}(rv.rs), Vector{Float64}(expo); regel = regel)
    _as_weights_m(rv.d, W, vcat(rv.risky, safe), source)
end

_g(x) = _sprintf("%g", Float64(x))

"""
    tactical_target_volatility(data, weights, safe; target = 10, window = 63, max_exposure = 1, every = "month",
                               ppy = nothing, risk = nothing, estimator = nothing, alpha = 0.05, lpm_order = 1,
                               lambda = 0.94, exponent = 1, min_exposure = 0, risk_floor = nothing,
                               reference = nothing, cushion = nothing, cushion_window = 252, scope = nothing)

Zielvolatilität: Risikoanteil `min(max_exposure, (target / 100) / vol)`.

Skaliert den Risikoteil einer Gewichtsreihe so, dass die geschätzte Volatilität des Risikoportfolios dem Ziel
entspricht; der Rest geht in die sichere Anlage. Die Volatilität wird aus den Tagesrenditen der Risikoanlagen
mit den aktuellen Gewichten über `window` Zeilen mit Kursbewegung geschätzt (Tage ohne Bewegung, etwa
Wochenenden, zählen nicht).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date) und Kursspalten (Niveaus) der Risikoanlagen und der
  sicheren Anlage.
- `weights`: Gewichte des Risikoportfolios: `SimLevWeights` (z. B. aus `tactical_rotation()`) oder benannter
  Gewichtsvektor (Anteile, statisch). Eine darin enthaltene sichere Anlage zählt nicht zum Risikoteil.
- `safe`: Name der Kursspalte der sicheren Anlage (Zeichenkette).
- `target`: Zielvolatilität in Prozent p. a. (10 = 10 %; Standard 10). Werte unter 1 ergeben eine Warnung
  (vermutlich als Anteil angegeben).
- `window`: Fensterlänge der Volatilitätsschätzung in Zeilen mit Kursbewegung (Standard 63).
  Seit 1.6.4 ganze Zahl >= 2.
- `max_exposure`: Höchster Risikoanteil als Anteil (Standard 1 = ohne Hebel; Werte > 1 sind nicht erlaubt, da
  die Engine keinen Kredit kennt).
- `every`: Anpassungsrhythmus des Risikoanteils: `"month"` (Standard), `"week"`, `"day"` oder `"quarter"`.
- `ppy`: Tage mit Kursbewegung je Jahr für die Annualisierung (seit 1.6.5 auch `"rolling"`: Tage mit Bewegung der
  letzten 365.25 Kalendertage je Zeile, im ersten Jahr der Daten deren Dichte). Standard `nothing` = aus den Daten
  ermittelt (Zahl der Tage mit Bewegung geteilt durch die Länge des Zeitraums in Jahren, z. B. rund 252 bei
  Börsentagen, 365 bei einem Index, der auch am Wochenende notiert).
- `risk`: Seit 1.6.5: Risikomaß je Zeile, annualisiert mit √ppy: `"sd"` (Standard, Standardabweichung mit Teiler
  n - 1), `"downside"` (Abwärtsschwankung, Wurzel des mittleren quadrierten negativen Teils), `"lpm"` (unteres
  partielles Moment der Ordnung `lpm_order`, (E[max(-r, 0)^q])^(1/q)), `"var"` (Value at Risk: -r_(k),
  k = max(1, floor(alpha · w))) oder `"es"` (Expected Shortfall, EWMA-gefiltert: Residuen z_s = r_s / σ_(s|s-1) der
  letzten `window` Bewegungstage, Mittel der k kleinsten mal der aktuellen EWMA-Schwankung). `target` gilt dann für
  dieses Maß. Die Schätzung nutzt die Gewichte der jeweiligen Zeile.
- `estimator`: `"window"` (Standard): die letzten `window` Tage mit Kursbewegung; `"ewma"`: exponentiell gewichtet
  mit `lambda`, Start mit dem Mittel der ersten 21 Bewegungstage, Mittelwert 0 (RiskMetrics); bei `risk = "var"`
  dann ebenfalls gefiltert wie `"es"`.
- `alpha`: Wahrscheinlichkeit für VaR und ES (Standard 0.05).
- `lpm_order`: Ordnung des unteren partiellen Moments (1 bis 4, Standard 1).
- `lambda`: Abklingfaktor der EWMA-Schätzung (zwischen 0 und 1, Standard 0.94).
- `exponent`: Exponent p der Potenzregel k = min(k_max, max(k_min, (ρ_0 / ρ)^p)) (Standard 1 wie bisher).
  `exponent = 2` entspricht der Hauptregel von Moreira & Muir (2017) (inverse Varianz, c / σ²); der Standard 1 (inverse Volatilität, übliches Volatilitätsziel) ist deren Variante.
- `min_exposure`: Kleinster Risikoanteil (Standard 0; höchstens `max_exposure`). Die Untergrenze gilt vor dem
  Polster `cushion` (das Polster kann den Anteil bis 0 senken) und erst ab dem ersten Termin.
- `risk_floor`: Boden der Risikoschätzung als Anteil der Referenz ρ_0 (z. B. 0.75: ρ zählt höchstens bis 0.75 ρ_0
  nach unten); `nothing` (Standard) = ohne.
- `reference`: Referenz ρ_0: `"fixed"` (Standard) = `target / 100`; `"median"` = Median der eigenen bisherigen
  Risikowerte je Zeile (expandierend, ab 63 Werten; `target` wird dann nicht verwendet).
- `cushion`: Drawdown-Polster: Tiefe D in Prozent (z. B. 30); der Risikoanteil wird mit
  m = min(1, max(0, (D - DD) / (D (1 - DD)))) multipliziert, DD = Drawdown des Index des Risikoportfolios gegen
  sein Hoch der letzten `cushion_window` Bewegungstage. Das Polster wirkt nach `min_exposure` und kann den Anteil
  bis 0 senken. `nothing` (Standard) = ohne.
- `cushion_window`: Fenster des Hochs für `cushion` in Tagen mit Kursbewegung (Standard 252).
- `scope`: Seit 1.7.0: wofür `target` gilt. `"risky"` (Standard, wie bisher) = für den Risikoteil (ein Anteil der sicheren
  Anlage in `weights` bleibt zusätzlich in ihr); `"portfolio"` = für das Depot (Risikoteil je Zeile auf Summe 1,
  Risikoanteil `exposure`, Rest in `safe`).

# Rückgabe
`SimLevWeights` (Tabelle (RFrame) mit `date` und Zielgewichten der Risikoanlagen und von `safe`, Anteile) mit
Attributen `exposure` (Risikoanteil je Zeile, Anteil) und `volatility` (geschätzte Volatilität des
Risikoportfolios je Zeile, Anteil p. a., 0.15 = 15 %).

# Details
Der Risikoanteil (Exposure) ist `min(max_exposure, (target / 100) / vol)` mit der geschätzten Volatilität
`vol` als Anteil p. a.; er wird an den Terminen von `every` (seit 1.7.0 der letzte Handelstag der Periode, an dem eine
der Risikoanlagen oder `safe` handelt; bis 1.6.6 die letzte Zeile) neu gesetzt
und bis zum nächsten Termin gehalten. Vor dem ersten Termin mit vollem Fenster ist der Risikoanteil 0 (alles
in `safe`); anders als bei `tactical_conditional_volatility()`, wo vorher der Grundanteil `base` gilt (hier
gibt es keinen Grundanteil). `every` legt nur den Anpassungsrhythmus der Zielgewichte fest; gehandelt wird in
`tactical_simulation()`.

# Literatur
Moreira, A. & Muir, T. (2017), Volatility-Managed Portfolios, Journal of Finance 72(4).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1460
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
d["geld"] = 100 .* cumprod(fill(1 + 0.01 / 365, n))
tv = tactical_target_volatility(d, (aktien = 0.8, anleihen = 0.2), "geld"; target = 8)
println(tv)
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Risikoanlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab; die sichere Anlage darf ohne Schwankung sein.

# Ziel für den Risikoteil oder das Depot (seit 1.7.0)
Das Ziel gilt standardmäßig (`scope = "risky"`) für den Risikoteil: Enthält `weights` einen Anteil der sicheren Anlage
(z. B. 40 Prozent Geld), bleibt dieser Anteil dort, und die Volatilität des Depots liegt um ihn unter dem Ziel (mit 40
Prozent Geld etwa 6 statt 10 Prozent); bei einem festen Gewichtsvektor mit sicherer Anlage gibt es dazu einen Hinweis.
Ebenso bei Gewichten aus `tactical_rotation()`, deren Plätze teils in der sicheren Anlage liegen. Mit `scope =
"portfolio"` gilt das Ziel für das Depot: der Risikoteil wird je Zeile auf die Summe 1 gebracht und mit dem
Risikoanteil skaliert, die sichere Anlage erhält den Rest; `exposure` ist dann der Risikoanteil des Depots.
"""
function tactical_target_volatility(data, weights, safe; target = 10, window = 63, max_exposure = 1, every = nothing,
                                    ppy = nothing, risk = nothing, estimator = nothing, alpha = 0.05, lpm_order = 1,
                                    lambda = 0.94, exponent = 1, min_exposure = 0, risk_floor = nothing,
                                    reference = nothing, cushion = nothing, cushion_window = 252, scope = nothing)
    fn = "tactical_target_volatility"
    every = _dp()._e5_match_arg(every, ["month", "week", "day", "quarter"], fn, "every")
    scope = _dp()._e5_match_arg(scope, ["risky", "portfolio"], fn, "scope")   # seit 1.6.7
    # seit 1.6.5
    risk = _dp()._e5_match_arg(risk, ["sd", "downside", "es", "var", "lpm"], fn, "risk")
    estimator = _dp()._e5_match_arg(estimator, ["window", "ewma"], fn, "estimator")
    reference = _dp()._e5_match_arg(reference, ["fixed", "median"], fn, "reference")
    rolling = ppy == "rolling"
    data = SimLev.DataPrep._sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    safe, window, ppy = _e5_risk_check(fn, data, weights, safe, window, rolling ? nothing : ppy)   # seit 1.6.4
    data = SimLev.as_rframe(data)
    target = chk_num1(target, fn, "target"; lo = 0, lo_open = true)
    max_exposure = chk_num1(max_exposure, fn, "max_exposure"; lo = 0)
    max_exposure > 1 && chk_stop("b2b.m_tactical_target_volatili")
    alpha = chk_num1(alpha, fn, "alpha"; lo = 0, hi = 0.5, lo_open = true)
    lpm_order = chk_num1(lpm_order, fn, "lpm_order"; lo = 1, hi = 4)
    lambda = chk_num1(lambda, fn, "lambda"; lo = 0, hi = 1, lo_open = true, hi_open = true)
    exponent = chk_num1(exponent, fn, "exponent"; lo = 0)
    min_exposure = chk_num1(min_exposure, fn, "min_exposure"; lo = 0, hi = max_exposure)
    risk_floor = chk_num1(risk_floor, fn, "risk_floor"; lo = 0, lo_open = true, null_ok = true)
    cushion = chk_num1(cushion, fn, "cushion"; lo = 0, hi = 100, lo_open = true, hi_open = true, null_ok = true)
    cushion_window = chk_int1(cushion_window, fn, "cushion_window"; lo = 1)
    chk_max(cushion_window, 2147483647, fn, "cushion_window")
    reference == "fixed" && target < 1 &&
        _warn(SimLev.chk_msg("m.target_klein", _g(target)))
    # seit 1.6.7: fester Gewichtsvektor mit Anteil der sicheren Anlage -> Hinweis, dass das Ziel für den Risikoteil gilt
    if scope == "risky" && !_isweights(weights) && _is_numeric_named(weights)
        wn, wv = _named(weights)
        k = wn === nothing ? nothing : findfirst(==(safe), wn)
        k !== nothing && wv[k] > 0 && _message(SimLev.chk_msg("k.tv_safe", safe, SimLev.chk_fmt(wv[k])))
    end
    meas = Dict("sd" => 0, "downside" => 2, "lpm" => 2, "var" => 3, "es" => 4)[risk]
    q = risk == "downside" ? 2.0 : Float64(lpm_order)
    rv = _risk_vol(data, weights, safe, window, rolling ? "rolling" : ppy; measure = meas, q = q, alpha = Float64(alpha),
                   est = estimator == "ewma" ? 1 : 0, lam = Float64(lambda))
    vol = rv.vol
    # seit 1.6.7 im Kern (sl_tac_exposure_tv, core/slc_tac.cpp): Referenz, Termine, Potenzregel, Grenzen, Polster,
    # Halten (vor dem ersten Termin 0)
    expo, ref, cm, code = SimLev.SLib.tac_exposure_tv(SimLev.Indicators._tage(rv.d), every, Vector{Float64}(vol),
        reference == "fixed" ? 0 : 1, Float64(target), Vector{Float64}(rv.pr), cushion === nothing ? NaN : Float64(cushion),
        Int(cushion_window), Float64(max_exposure), Float64(min_exposure), Float64(exponent),
        risk_floor === nothing ? NaN : Float64(risk_floor);
        handel = _tac_tage(data, vcat(rv.risky, safe), SimLev.Indicators._tage(rv.d)))   # seit 1.6.7
    code == 1 && chk_stop("b2b.m_tactical_target_volatili_2")
    out = _risk_weights(rv, expo, safe, "target_volatility", scope == "portfolio" ? 1 : 0)
    SimLev.attrs(out)["exposure"] = expo
    SimLev.attrs(out)["volatility"] = vol
    reference == "median" && (SimLev.attrs(out)["reference"] = ref)
    cm === nothing || (SimLev.attrs(out)["cushion"] = cm)
    out
end

"""
    tactical_conditional_volatility(data, weights, safe; base = 1, upper = 0.8, lower = 0.2,
                           target = nothing, window = 63, min_exposure = 0, max_exposure = 1,
                           min_history = 3, scaling = "inverse", high_exposure = nothing,
                           low_exposure = nothing, every = "month", ppy = nothing)

Bedingte Volatilitätssteuerung: nur in extremen Phasen skalieren.

Wie `tactical_target_volatility()`, aber nur in extremen Volatilitätsphasen: Liegt die geschätzte Volatilität
des Risikoportfolios über ihrem `upper`-Quantil, wird der Risikoanteil gesenkt, liegt sie unter dem
`lower`-Quantil, wird er erhöht; dazwischen bleibt er beim Grundanteil `base`. Das spart die meisten
Umschichtungen (und damit Steuern und Kosten) der ständigen Steuerung (Bongaerts, Kang & van Dijk 2020).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date) und Kursspalten (Niveaus) der Risikoanlagen und der
  sicheren Anlage.
- `weights`: Gewichte des Risikoportfolios: `SimLevWeights` (z. B. aus `tactical_rotation()`) oder benannter
  Gewichtsvektor (Anteile, statisch). Eine darin enthaltene sichere Anlage zählt nicht zum Risikoteil.
- `safe`: Name der Kursspalte der sicheren Anlage (Zeichenkette).
- `base`: Grundanteil des Risikoportfolios in normalen Phasen als Anteil (0 bis `max_exposure`; Standard 1).
- `upper`: Quantil-Wahrscheinlichkeit (zwischen 0 und 1), ab der die Volatilität als hoch gilt (Standard 0.8 =
  oberstes Fünftel der bisherigen Werte).
- `lower`: Quantil-Wahrscheinlichkeit (zwischen 0 und `upper`), unter der sie als niedrig gilt (Standard 0.2);
  `nothing` schaltet das Hochskalieren ab.
- `target`: Vergleichsvolatilität in Prozent p. a. (10 = 10 %); Standard `nothing` = Mittel der bisherigen
  Volatilität (expandierend, monatlich aktualisiert).
- `window`: Fensterlänge der Volatilitätsschätzung in Zeilen mit Kursbewegung (Standard 63).
- `min_exposure`, `max_exposure`: Untere und obere Grenze des Risikoanteils als Anteil (Standard 0 und 1;
  `min_exposure` höchstens `base`, `max_exposure` höchstens 1).
- `min_history`: Mindesthistorie der Volatilitätsschätzung in Jahren (Standard 3), bevor gesteuert wird. Ist
  sie länger als die vorhandene Historie, wird nie gesteuert (mit Warnung).
  Seit 1.6.4 höchstens 100 Jahre.
- `scaling`: `"inverse"` (Standard): Anteil `base * target / vol`; `"fixed"`: feste Anteile `high_exposure`
  und `low_exposure`.
- `high_exposure`, `low_exposure`: Feste Risikoanteile (Anteile) für `scaling = "fixed"` in hohen bzw.
  niedrigen Phasen; `high_exposure` höchstens `base`, `low_exposure` zwischen `base` und `max_exposure`
  (Pflicht, wenn `lower` gesetzt ist).
- `every`: Anpassungsrhythmus des Risikoanteils: `"month"` (Standard), `"week"`, `"day"` oder `"quarter"`.
- `ppy`: Tage mit Kursbewegung je Jahr für die Annualisierung. Standard `nothing` = aus den Daten ermittelt
  (Zahl der Tage mit Bewegung geteilt durch die Länge des Zeitraums in Jahren, z. B. rund 252 bei Börsentagen,
  365 bei einem Index, der auch am Wochenende notiert).

# Rückgabe
`SimLevWeights` (Tabelle (RFrame) mit `date` und Zielgewichten, Anteile) mit Attributen `exposure`
(Risikoanteil je Zeile, Anteil), `volatility` (geschätzte Volatilität, Anteil p. a.), `state` (Phase am
letzten Anpassungstermin, je Zeile fortgeschrieben: -1 niedrig, 0 normal, 1 hoch) und `thresholds` (Tabelle
(RFrame) mit `date`, `lower`, `upper` und `target` als Anteile p. a., wie sie zum jeweiligen Monatsende
bekannt waren; NA vor `min_history`).

# Details
Die Quantile und der langfristige Vergleichswert werden nur aus der Volatilität bis zum jeweiligen Tag
berechnet (expandierendes Fenster, monatlich aktualisiert) – ohne Blick in die Zukunft. Vor `min_history`
Jahren Historie gilt der Grundanteil.

In einer extremen Phase ist der Risikoanteil `base * target / vol`, oben höchstens `base`, unten mindestens
`base`, begrenzt auf `[min_exposure, max_exposure]`. Weil die Engine keinen Kredit kennt, ist `max_exposure`
höchstens 1; Hochskalieren setzt daher `base < max_exposure` voraus.

Einheiten: `base`, `min_exposure`, `max_exposure`, `high_exposure` und `low_exposure` sind Anteile des Depots
(0.8 = 80 %), `upper` und `lower` Quantil-Wahrscheinlichkeiten (0 bis 1), `target` Prozent p. a. (10 = 10 %).
Die geschätzte Volatilität und die Schwellen in `thresholds` sind Anteile p. a. (0.15 = 15 %). Termine und die
Monatsenden der Schwellen sind seit 1.7.0 der letzte Handelstag der Periode bzw. des Monats, an dem eine der
Risikoanlagen oder `safe` handelt (bis 1.6.6 die letzte Zeile). Vor dem ersten Termin von `every` gilt der Grundanteil
`base`.

# Literatur
Bongaerts, D., Kang, X. & van Dijk, M. (2020), Conditional Volatility Targeting, Financial Analysts Journal
76(4), 54-71.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 4380
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* exp.(cumsum(0.0002 .+ 0.01 .* exp.(sin.((1:n) ./ 300)) .* randn(rng, n)))
d["geld"] = 100 .* cumprod(fill(1 + 0.01 / 365, n))
cv = tactical_conditional_volatility(d, (aktien = 1,), "geld"; base = 0.8)
println(cv)
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Risikoanlage ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs
oder Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab; die sichere Anlage darf ohne Schwankung sein.
"""
function tactical_conditional_volatility(data, weights, safe; base = 1, upper = 0.8, lower = 0.2, target = nothing, window = 63,
                                min_exposure = 0, max_exposure = 1, min_history = 3, scaling = nothing,
                                high_exposure = nothing, low_exposure = nothing, every = nothing, ppy = nothing)
    fn = "tactical_conditional_volatility"
    every = _dp()._e5_match_arg(every, ["month", "week", "day", "quarter"], fn, "every")
    scaling = _dp()._e5_match_arg(scaling, ["inverse", "fixed"], fn, "scaling")
    # seit 1.6.4: einzelne endliche Zahlen vor den Bereichsprüfungen (NaN lief in Julia still)
    data = SimLev.DataPrep._sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    safe, window, ppy = _e5_risk_check(fn, data, weights, safe, window, ppy)
    data = SimLev.as_rframe(data)
    base = chk_num1(base, fn, "base"); upper = chk_num1(upper, fn, "upper")
    min_exposure = chk_num1(min_exposure, fn, "min_exposure"); max_exposure = chk_num1(max_exposure, fn, "max_exposure")
    lower = chk_num1(lower, fn, "lower"; null_ok = true); target = chk_num1(target, fn, "target"; null_ok = true)
    high_exposure = chk_num1(high_exposure, fn, "high_exposure"; null_ok = true)
    low_exposure = chk_num1(low_exposure, fn, "low_exposure"; null_ok = true)
    target === nothing || chk_num1(target, fn, "target"; lo = 0, lo_open = true)
    min_history = chk_num1(min_history, fn, "min_history"; lo = 0)
    chk_max(min_history, 100, fn, "min_history")
    max_exposure > 1 && chk_stop("b2b.m_tactical_target_volatili")
    (base < 0 || base > max_exposure) && chk_stop("b2b.m_tactical_conditional_vol")
    (min_exposure < 0 || min_exposure > base) && chk_stop("b2b.m_tactical_conditional_vol_2")
    (upper > 0 && upper < 1) || chk_stop("b2b.m_tactical_conditional_vol_3")
    lower !== nothing && !(lower > 0 && lower < upper) && chk_stop("b2b.m_tactical_conditional_vol_4")
    if scaling == "fixed"
        (high_exposure === nothing || (lower !== nothing && low_exposure === nothing)) &&
            chk_stop("b2b.m_tactical_conditional_vol_5")
        high_exposure > base && chk_stop("b2b.m_tactical_conditional_vol_6")
        lower !== nothing && (low_exposure < base || low_exposure > max_exposure) &&
            chk_stop("b2b.m_tactical_conditional_vol_7")
    end
    target !== nothing && target < 1 &&
        _warn(SimLev.chk_msg("m.target_klein", _g(target)))
    lower !== nothing && base >= max_exposure &&
        _message("Hinweis: base = max_exposure; in ruhigen Phasen kann nicht hochskaliert werden (ohne Kredit). base < max_exposure wählen oder lower = NULL setzen.")
    rv = _risk_vol(data, weights, safe, window, ppy)
    d = rv.d; vol = rv.vol; vm = rv.vol_move
    # seit 1.6.7 im Kern (sl_tac_exposure_cv, core/slc_tac.cpp): Schwellen und Vergleichswert je Monatsende nur aus
    # bisherigen Werten (beide Quantile in einem Aufruf), Zustand je Zeile, Termine, Risikoanteil, Halten
    nanv(x) = x === nothing ? NaN : Float64(x)
    par = Float64[base, upper, nanv(lower), nanv(target), min_history, min_exposure, max_exposure, nanv(high_exposure),
                  nanv(low_exposure), 0.0]
    grid, th, st_, expo, code, yrs = SimLev.SLib.tac_exposure_cv(SimLev.Indicators._tage(d), every,
                                                                 Vector{Float64}(vol), Vector{Float64}(vm), par,
                                                                 scaling == "fixed";
                                                                 handel = _tac_tage(data, vcat(rv.risky, safe),
                                                                                    SimLev.Indicators._tage(d)))
    thresholds = RFrame("date" => d[grid], "lower" => th[:, 1], "upper" => th[:, 2], "target" => th[:, 3])
    code & 1 != 0 && _warn(SimLev.chk_msg("m.tactical_conditional_volatil", Float64(min_history), yrs))
    code & 2 != 0 && chk_stop("b2b.m_tactical_target_volatili_2")
    out = _risk_weights(rv, expo, safe, "conditional_volatility")
    at = SimLev.attrs(out)
    at["exposure"] = expo
    at["volatility"] = vol
    at["state"] = st_
    at["thresholds"] = thresholds
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# tactical_glidepath, tactical_blend
# ═══════════════════════════════════════════════════════════════════════════

"""
    tactical_glidepath(data, from_, to; start = nothing, end_ = nothing, every = "year")

Glidepath zwischen zwei Allokationen.

Erzeugt Zielgewichte, die sich stufenweise linear von `from` nach `to` bewegen, z. B. von aktienlastig zu
anleihenlastig bis zum Rentenbeginn. Eine Stufe beginnt in der ersten Zeile und an der letzten vorhandenen
Zeile jeder Periode von `every`; ihr Gewicht ist (1 - p) · from + p · to mit dem Zeitanteil p des Datums
zwischen `start` (0) und `end` (1), begrenzt auf 0 bis 1. Vor `start` gilt `from`, nach `end` gilt `to`; bei
`start = end` wechselt die erste Stufe an oder nach diesem Datum direkt auf `to`, `end` vor `start` ist ein
Fehler. Das Ergebnis geht in `tactical_simulation()` oder als Kern in `tactical_blend()`.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (z. B. der Datensatz für `simulation()`) oder Datumsvektor.
- `from_`, `to`: Benannte Gewichtsvektoren (Anteile) am Anfang und Ende (`from_` wie in Python, in R `from`); Anlagen, die nur in einem vorkommen, erhalten
  im anderen 0. Je Zeile auf Summe 1 normiert.
- `start`, `end_`: Beginn und Ende des Uebergangs (Date oder `"JJJJ-MM-TT"`; `end_`, weil `end` in Julia ein
  Schlüsselwort ist; Standard `nothing` = erstes bzw. letztes Datum).
  Seit 1.6.4 keine Zahl.
- `every`: Rhythmus der Stufen: `"year"` (Standard), `"quarter"` oder `"month"`. Seit 1.7.0 liegt eine Stufe am
letzten Handelstag der Periode, wenn `data` Kursspalten der Anlagen hat (wie die Termine von `tactical_rotation()`);
sonst an der letzten Zeile.

# Rückgabe
`SimLevWeights` (Tabelle (RFrame) mit `date` und Zielgewichten je Anlage, Anteile).

# Beispiel
```julia
using SimLev, Dates
gp = tactical_glidepath(collect(Date(2025, 1, 1):Day(1):Date(2045, 12, 31)),
                        (aktien = 0.9, anleihen = 0.1), (aktien = 0.4, anleihen = 0.6))
println(gp)
```
"""
function tactical_glidepath(data, from_, to; start = nothing, end_ = nothing, every = nothing)
    fnm = "tactical_glidepath"
    every = _dp()._e5_match_arg(every, ["year", "quarter", "month"], fnm, "every")
    # seit 1.6.4: Datum ohne NA und aufsteigend, Gewichte benannt endlich >= 0, start/end Datum
    if data isa RFrame
        data = SimLev.DataPrep._sl_sort_date(data, fnm)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert
        d = _dp()._e5_data_dates(data, fnm, "tactical_glidepath: Datum")
    else
        (data isa Union{NamedTuple,AbstractDict}) && chk_df(data, fnm, "data")
        chk_nofactor(data, fnm, "data")
        (data === nothing || (data isa Union{AbstractVector,Tuple} && isempty(data))) && chk_stop("zeilen_keine", fnm, "data")
        d = _to_date(data, "tactical_glidepath: Datum")
        dd = Float64[v === missing ? NaN : Float64(Dates.value(v - Date(1970, 1, 1))) for v in d]
        _dp()._e5_sorted(dd) || chk_stop("e5.datum_vektor", fnm, "data")
    end
    _dp()._e5_weights(from_, fnm, "from"); _dp()._e5_weights(to, fnm, "to")
    start = chk_date1(start, fnm, "start"; null_ok = true); end_ = chk_date1(end_, fnm, "end"; null_ok = true)
    fn, fv = _named(from_)
    tn, tv = _named(to)
    a = _unique(vcat(fn === nothing ? String[] : fn, tn === nothing ? String[] : tn))
    f = zeros(length(a)); t = zeros(length(a))
    fn === nothing || for (k, x) in zip(fn, fv); f[findfirst(==(k), a)] = x; end
    tn === nothing || for (k, x) in zip(tn, tv); t[findfirst(==(k), a)] = x; end
    s = _to_date(start === nothing ? d[1] : start, "start")[1]
    e = _to_date(end_ === nothing ? d[end] : end_, "end")[1]
    e < s && chk_stop("b2b.m_tactical_glidepath")   # seit 1.6.4 ohne Daten
    # seit 1.6.7 im Kern (sl_tac_glide, core/slc_tac.cpp): Stufen an Zeile 1 und den Periodenenden, Anteil der Zeit
    # zwischen start und end (start = end: Sprung von from auf to), Halten
    # seit 1.6.7 Stufen am letzten Handelstag der Periode, wenn data Kursspalten der Anlagen hat (sonst letzte Zeile)
    tg = SimLev.Indicators._tage
    H = SimLev.SLib.tac_glide(tg(d), every, f, t, tg([s])[1], tg([e])[1];
                              handel = data isa RFrame ? _tac_tage(data, a, tg(d)) : nothing)
    _as_weights_m(d, H, a, "glidepath")
end

"""
    tactical_blend(ws...; shares = nothing)

Gewichtsreihen mischen (Kern-Satellit): je Zeile und Anlage `sum_k shares_k * w_k`, dann auf Summe 1 normiert.

Mischt mehrere Zielgewichtsreihen zu einer, z. B. einen statischen Kern oder `tactical_glidepath()` mit einem
taktischen Satelliten aus `tactical_rotation()`: Je Zeile und Anlage ist das Gewicht Σ_k shares_k · w_k,
anschließend auf Summe 1 normiert. Anlagen, die in einer Reihe fehlen, zählen dort mit 0. Alle Reihen müssen
dieselben Daten haben (z. B. aus demselben Datensatz erzeugt).

# Argumente
- `ws...`: `SimLevWeights` (in der Regel zwei oder mehr) mit identischer Spalte `date` (Namen werden nicht
  verwendet).
- `shares`: Numerischer Vektor der Anteile je Reihe in der Reihenfolge von `...` (z. B. `[0.7, 0.3]`; genau
  ein nichtnegativer Wert je Reihe); Standard `nothing` = gleiche Anteile.

# Rückgabe
`SimLevWeights` (Tabelle (RFrame) mit `date` und Zielgewichten aller Anlagen, Anteile) für
`tactical_simulation()`.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1460
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
d["geld"] = 100 .* cumprod(fill(1 + 0.01 / 365, n))
kern = tactical_glidepath(d, (aktien = 0.8, anleihen = 0.2), (aktien = 0.5, anleihen = 0.5))
satellit = tactical_rotation(d, ["aktien", "anleihen"]; safe = "geld")
println(tactical_blend(kern, satellit; shares = [0.7, 0.3]))
```
"""
function tactical_blend(ws...; shares = nothing)
    ws = collect(ws)
    (isempty(ws) || !all(_isweights, ws)) && chk_stop("b2b.m_tactical_blend")
    shares === nothing && (shares = _tsp_rv(3, Float64[], Float64[length(ws)], length(ws)))   # seit 1.6.7 im Kern: gleiche Anteile
    sv = shares isa Union{AbstractVector,Tuple} ? collect(Any, shares) : Any[shares]
    num = !(shares isa SimLev.RFmt.RFactor) && all(v -> v isa Real && !(v isa Bool), sv)
    sh = num ? Float64[Float64(v) for v in sv] : Float64[]
    if !num || length(sh) != length(ws) || !all(isfinite, sh) || any(<(0), sh) || _ldsum(sh) <= 0
        # seit 1.6.4 ohne Eingabewert, endlich
        error(SimLev.chk_msg("m.tactical_blend", length(ws)))
    end
    d = _to_date(ws[1]["date"], "date")
    dn = Float64[_dnum(z) for z in d]
    for w in ws
        dw = Float64[_dnum(z) for z in _to_date(w["date"], "date")]
        isequal(dw, dn) || error(SimLev.chk_msg("m.tactical_blend_2"))
    end
    a = _unique(reduce(vcat, [names(w)[2:end] for w in ws]))
    # seit 1.6.7 im Kern (sl_tac_blend, core/slc_tac.cpp): Summanden in dieser Reihenfolge (Reihen außen, Spalten innen)
    col = Int[]; shv = Float64[]; wv = Vector{Float64}[]
    for (k, w) in enumerate(ws)
        for nm in names(w)[2:end]
            push!(col, findfirst(==(nm), a)); push!(shv, Float64(sh[k])); push!(wv, Vector{Float64}(_num(w[nm])))
        end
    end
    W = SimLev.SLib.tac_blend(length(d), length(a), col, shv, wv)
    _as_weights_m(d, W, a, "blend")
end

# ═══════════════════════════════════════════════════════════════════════════
# print / plot
# ═══════════════════════════════════════════════════════════════════════════


"`print.SimLevWeights`: Mittel, Minimum, Maximum und letztes Gewicht in Prozent, Zahl der Wechsel."
function print_SimLevWeights(io::IO, x)
    cols = names(x)[2:end]
    W = _wmat(x, cols)
    nr = size(W, 1)
    ch = nr > 1 ? _rowsums(abs.(W[2:end, :] .- W[1:end-1, :])) .> 1e-9 : falses(0)
    src = get(SimLev.attrs(x), "source", nothing)
    dts = _to_date(x["date"], "date")
    fd(z) = z === missing ? "NA" : Dates.format(z, "yyyy-mm-dd")
    print(io, "SimLev-Zielgewichte ($(src === nothing ? "" : src)): $nr Tage, $(fd(dts[1])) bis $(fd(dts[nr])), $(count(ch)) Wechsel\n")
    cmin(c) = (v = W[:, c]; any(isnan, v) ? v[findfirst(isnan, v)] : minimum(v))
    cmax(c) = (v = W[:, c]; any(isnan, v) ? v[findfirst(isnan, v)] : maximum(v))
    m = vcat(reshape(_colmeans(W), 1, :), reshape([cmin(c) for c in 1:size(W, 2)], 1, :),
             reshape([cmax(c) for c in 1:size(W, 2)], 1, :), reshape(W[nr, :], 1, :))
    mr = reshape(Float64[Float64(v) for v in SimLev.RFmt.r_round(100 .* m, 1)], size(m))
    pm = SimLev.RFmt.print_matrix(NamedMat(mr; rownames = ["Mittel", "Min", "Max", "Zuletzt"], colnames = cols))
    print(io, _strip_nl(String(pm)), "\n")
    st = get(SimLev.attrs(x), "state", nothing)
    if st !== nothing
        print(io, _sprintf("\nVolatilitätsphasen (Anteil der Tage): niedrig %.0f %%, normal %.0f %%, hoch %.0f %%\n",
                           100 * _mean_lgl(st .== -1), 100 * _mean_lgl(st .== 0), 100 * _mean_lgl(st .== 1)))
    end
    nothing
end
print_SimLevWeights(x) = print_SimLevWeights(stdout, x)

# Grafik: Bausteine `_alloc_*` (Stil Allokationsgrafiken) in svg.jl.

"""
    plot_SimLevWeights(x; file = nothing, width = 900, height = 420, main = "Zielgewichte")

`plot.SimLevWeights`: Zielgewichte als gestapelte Flächen über der Zeit (SVG).
Liefert `(svg, data)` mit `data["weights"]` (`date` und je Anlage eine Spalte);
über `r_plot` entsteht daraus ein `SimLevPlot`.
"""
function plot_SimLevWeights(x; file = nothing, width = 900, height = 420, main = "Zielgewichte")
    cols = names(x)[2:end]
    W = _wmat(x, cols)
    d = _to_date(x["date"], "date")
    t = Float64[_dnum(z) for z in d]
    L, R, T, B = 60.0, 140.0, 40.0, 40.0
    pw = width - L - R; ph = height - T - B
    t0, t1 = minimum(t), maximum(t)
    t1 == t0 && (t1 = t0 + 1)
    px(v) = L + pw * (v - t0) / (t1 - t0)
    py(v) = T + ph * (1 - v)
    cl = _alloc_ramp(length(cols))
    io = IOBuffer()
    println(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\">")
    println(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>")
    println(io, "<text x=\"$(L+pw/2)\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">$(_esc(main))</text>")
    cum = zeros(length(t))
    # seit 1.6.4 die Koordinatentexte zwischengespeichert: x einmal je Tag, y einmal je Höhe
    # (gleicher Text: dieselbe Rechnung)
    xs = [_alloc_c(px(t[i])) for i in eachindex(t)]
    yc = Dict{Float64,String}()
    ys(v) = get!(() -> _alloc_c(py(v)), yc, v)
    for j in eachindex(cols)
        lo = copy(cum)
        cum .+= Float64[isfinite(v) ? v : 0.0 for v in W[:, j]]
        up = join(("$(xs[i]),$(ys(cum[i]))" for i in eachindex(t)), " ")
        dn = join(("$(xs[i]),$(ys(lo[i]))" for i in reverse(eachindex(t))), " ")
        println(io, "<polygon points=\"$up $dn\" fill=\"$(cl[j])\" stroke=\"none\"/>")
    end
    for v in 0:0.25:1
        println(io, "<text x=\"$(L-6)\" y=\"$(_alloc_c(py(v)+4))\" text-anchor=\"end\" font-size=\"11\">$v</text>")
    end
    years = unique(Dates.year.(d))
    for y in years
        z = _dnum(Date(y, 1, 1))
        (z < t0 || z > t1) && continue
        println(io, "<text x=\"$(_alloc_c(px(z)))\" y=\"$(T+ph+16)\" text-anchor=\"middle\" font-size=\"11\">$y</text>")
    end
    println(io, "<text x=\"16\" y=\"$(T+ph/2)\" font-size=\"12\" transform=\"rotate(-90 16 $(T+ph/2))\" text-anchor=\"middle\">Gewicht</text>")
    for (j, c) in enumerate(cols)
        yy = T + (j - 1) * 18
        println(io, "<rect x=\"$(L+pw+12)\" y=\"$yy\" width=\"12\" height=\"12\" fill=\"$(cl[j])\"/>")
        println(io, "<text x=\"$(L+pw+30)\" y=\"$(yy+10)\" font-size=\"11\">$(_esc(c))</text>")
    end
    println(io, "</svg>")
    svg = String(take!(io))
    file === nothing || write(String(file), svg)
    # dargestellte Werte: Zielgewichte je Anlage (vor dem Stapeln, NA unverändert)
    data = SimLev.RList("weights" => SimLev.RFrame("date" => collect(Date, d),
                                                   (String(c) => W[:, j] for (j, c) in enumerate(cols))...))
    return (svg, data)
end

# ═══════════════════════════════════════════════════════════════════════════
# tactical_simulation
# ═══════════════════════════════════════════════════════════════════════════

"""
    tactical_simulation(data, weights; rebalance = "switch", tolerance = nothing,
                        tolerance_type = "absolute", lag = 1, asset_args = (;), kwargs...)

Taktische Allokation simulieren.

Übersetzt eine Zielgewichtsreihe in Ereignis-Rebalancing von `simulation()`: An Wechselterminen (Zielgewicht
ändert sich) und an optionalen Pflegeterminen wird auf die Zielgewichte umgeschichtet, mit Steuern, Spreads
und allen weiteren Einstellungen der Engine. Die Engine selbst bleibt unverändert (`event_col`, `event_mode =
"replace"`, `event_weight`).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date) und Kursspalten (Niveaus) aller Anlagen der
  Gewichte (z. B. mit `series_align()` vorbereitet). Fehlende Kalendertage füllt `simulation()` selbst.
- `weights`: `SimLevWeights` (aus `tactical_rules()`, `tactical_rotation()`, `tactical_target_volatility()`,
  `tactical_conditional_volatility()`, `tactical_glidepath()`, `tactical_blend()` oder `portfolio_rolling()`).
  Daten von `data`, die in `weights` fehlen, übernehmen das letzte bekannte Zielgewicht; Zeilen vor dem ersten Datum
  der Gewichte erhalten das erste Zielgewicht (seit 1.7.0 mit Warnung).
- `rebalance`: Pflegerhythmus: `"switch"` (Standard; nur bei Wechseln), `"month"`, `"quarter"` oder `"year"`.
- `tolerance`: Toleranzband in Prozent (5 = 5 %; Standard `nothing` = an jedem Termin handeln).
- `tolerance_type`: Messung der Abweichung für `tolerance`: `"absolute"` (Standard; Prozentpunkte des
  Gewichts: bei 5 und Ziel 40 % wird gehandelt, wenn eine Anlage unter 35 % oder über 45 % liegt) oder
  `"relative"` (Prozent des Zielgewichts).
- `lag`: Verzögerung in Zeilen von `data` (ganze Zahl >= 0, Standard 1); mit Attribut `filled` in Zeilen mit
  echten Kursen.
  Seit 1.6.4 ohne Abschneiden (1.5 und Text sind ein Fehler).
- `asset_args`: Liste von Argumenten für `asset_config()` (über `strategy_from_weights()`), z. B. `(spread =
  0.1, partial_exemption = (aktien = 30, geld = 0))`. Ein unbenannter einzelner Wert gilt für alle Anlagen;
  benannte Vektoren werden je Anlage zugeordnet (auch mit einem Element, siehe `strategy_from_weights()`).
- `kwargs...`: Weitere Argumente für `simulation()` (z. B. `tax = tax_profile()`, `start_value`, `dca =
  dca_plan(...)`). Das Rebalancing (`rebalance_plan(event_col, event_mode = "replace", skip = true,
  event_weight, thresh = tolerance, thresh_type = tolerance_type)`) steuert die Funktion selbst; Pfade
  `"rebalance.*"` und die alten `event_col`, `event_mode`, `event_weight`, `balance_mode`, `balance_thresh`
  sind ein Fehler.

# Rückgabe
`SimLevResult` wie von `simulation()` mit zusätzlichem Element `tactical`, einer Liste mit `weights`
(gehandelte, um `lag` verschobene Zielgewichte als `SimLevWeights`), `events` (Daten der Umschichtungstermine
aus Wechseln, Pflege und Sparplan, vor Anwendung von `tolerance`), `switches` (Zahl der Zielwechsel), `lag`
und `rebalance`. Das Ergebnis lässt sich mit `result_analysis()` oder `result_index()` weiterverarbeiten.

# Details
- `every` vs. `rebalance`: Das Argument `every` der Gewichts-Erzeuger (`tactical_rotation()`,
  `tactical_target_volatility()`, `tactical_glidepath()` usw.) bestimmt, wann sich das Zielgewicht ändern
  kann. `rebalance` hier bestimmt, wann zusätzlich ohne Zielwechsel auf die aktuellen Zielgewichte
  zurückgeführt wird. Gehandelt wird an jedem Wechsel (nach `lag`) und an den Pflegeterminen.
- `lag`: Ein Zielgewicht, das nach Schluss von Tag t bekannt ist, wird am `lag`-ten Handelstag danach gehandelt
  (Standard 1 = nächster Handelstag; 0 = am selben Schlusskurs, wie bei vielen Online-Backtestern). Seit 1.7.0 gilt
  das in jeder Tabellenform (Handelstagstabelle, Kalendertabelle mit oder ohne Attribut `filled`, Tabelle mit NA an
  Tagen ohne Kurs): Handelstage sind wie in `simulation()` die Zeilen, in denen mindestens eine Anlage der Gewichte
  handelt (Attribut `filled` aus `series_align()`, sonst die Regel der Indikatoren; Zeilen ohne Kurs zählen nicht).
  Ein Signal vom Freitag wird mit `lag = 1` am Montag gehandelt, nicht am Samstag zum Freitagskurs, und ein
  Zielgewicht gilt erst ab einem Handelstag (an einem Tag ohne Handel gilt das des letzten Handelstags). Bis 1.6.6
  zählte `lag` ohne Attribut `filled` Zeilen und mit `filled` nur Zeilen, in denen alle Anlagen der Gewichte echte
  Kurse hatten. Das Attribut wird an `simulation()` weitergereicht.
- `rebalance`: `"switch"` (Standard; nur bei Wechseln) oder ein Rhythmus (`"month"`, `"quarter"`, `"year"`;
  jeweils letzter Handelstag der Periode, seit 1.7.0 auch in Kalendertabellen; Sparplantage gelten am nächsten
  Handelstag), zu dem zusätzlich auf die aktuellen Zielgewichte zurückgeführt
  wird.
- `tolerance`: Toleranzband in Prozent (wird als `rebalance_plan(thresh = tolerance)` an `simulation()`
  übergeben); an Terminen, an denen keine Anlage stärker als das Band vom Ziel abweicht, wird nicht gehandelt.
  Gilt auch für Wechseltermine.
- Umschichtungen rechnen wie `rebalance_plan()` mit den Gewichten zum Tageskurs vor dem Handel und handeln zum
  selben Kurs.
- Sparpläne (`dca = dca_plan(...)`) zahlen nach den Startgewichten ein; der Sparplantag wird zum
  Rebalancing-Termin, so dass die Rate sofort auf die aktuellen Zielgewichte verteilt wird.
- Startgewichte unter 1e-9 (auch 0) hebt SimLev für den Start der Simulation auf 1e-9 an und normiert danach (die
  Engine legt jede Anlage mit einem Anteil > 0 an); eine Anlage mit Startgewicht 0 beginnt daher mit einem
  vernachlässigbaren Bestand (rund 1e-9 des Depots) und erhält ihr Zielgewicht am ersten Wechseltermin.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1460
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
d["geld"] = 100 .* cumprod(fill(1 + 0.01 / 365, n))
w = tactical_rules(d, [(when = signal_sma(d["aktien"], 200; band = 1), weights = (aktien = 1,))], (geld = 1,))
res = tactical_simulation(d, w; rebalance = "switch", lag = 1,
                          asset_args = (partial_exemption = (aktien = 30, geld = 0),))
println(res["tactical"]["switches"])
```
"""
function tactical_simulation(data, weights; rebalance = nothing, tolerance = nothing, tolerance_type = nothing, lag = 1,
                             asset_args = NamedTuple(), kwargs...)
    fn = "tactical_simulation"
    rebalance = _dp()._e5_match_arg(rebalance, ["switch", "month", "quarter", "year"], fn, "rebalance")
    tolerance_type = _dp()._e5_match_arg(tolerance_type, ["absolute", "relative"], fn, "tolerance_type")
    data = SimLev.DataPrep._sl_sort_date(data, fn)   # seit 1.6.7 unsortierte Zeilen mit Hinweis sortiert (wie simulation())
    _dp()._e5_data_dates(data, fn, "data\$date")           # seit 1.6.4
    data = SimLev.as_rframe(data)
    _isweights(weights) || chk_stop("b2b.m_tactical_simulation")
    lag = chk_int1(lag, fn, "lag"; lo = 0)                  # seit 1.6.4 ohne Abschneiden
    (asset_args === nothing || asset_args isa Union{NamedTuple,AbstractDict}) || chk_stop("liste", fn, "asset_args")
    bad = [String(k) for (k, _) in kwargs if String(k) in ("event_col", "event_mode", "event_weight", "balance_mode", "balance_thresh") ||
           startswith(String(k), "rebalance.")]
    isempty(bad) || error(SimLev.chk_msg("m.tactical_simulation", join(_unique(bad), ", ")))
    sim_args = SimLev._sim_args_set(RList(), RList((String(k) => v for (k, v) in kwargs)...), "tactical_simulation")
    assets = names(weights)[2:end]
    miss = _setdiff(assets, _df_names(data))
    isempty(miss) || error(SimLev.chk_msg("m.tactical_simulation_2", join(miss, ", ")))
    d = _to_date(_col(data, "date"), "data\$date")
    tg = SimLev.Indicators._tage
    wd = tg(_to_date(weights["date"], "date"))
    Wall = _wmat(weights, assets)
    n = length(d)
    lag = Int(lag)
    fl = data isa RFrame ? get(SimLev.attrs(data), "filled", nothing) : nothing
    # seit 1.6.7 in jeder Tabellenform über die Handelstage der Anlagen (_tac_tage; bis 1.6.6 nur mit Attribut filled,
    # sonst Zeilen): lag in Handelstagen, ein Zielgewicht gilt erst ab einem Handelstag, Pflegetermine am letzten
    # Handelstag der Periode, Sparplantage am nächsten Handelstag; alles Weitere in sl_tac_lag (core/slc_tac.cpp)
    hd = _tac_tage(data, assets, tg(d))
    # Zeilen vor dem ersten Datum der Gewichte erhalten das erste Zielgewicht (seit 1.6.7 mit Warnung)
    if n > 0 && !isempty(wd)
        wmin = minimum(wd)
        vor = count(<(wmin), tg(d))
        vor > 0 && _warn(SimLev.chk_msg("kal.tac_vor_gewichten", fn, vor, SimLev.fmt_date(Int(wmin))))
    end
    dp = get(sim_args, "dca", nothing)
    dca_day = nothing
    if dp !== nothing
        cal = collect(d[1]:Day(1):d[n])
        liq = get(sim_args, "liquidate", nothing)
        flg = SimLev.calculate_dates_flags(true, dp["span"], dp["unit"], dp["days"], cal; value = dp["value"],
                                           anchor = dp["anchor"], start_date = dp["start"], skip_start = dp["skip"],
                                           liquidate = liq === nothing ? false : liq)
        flg = Bool[f != 0 for f in flg]
        dca_day = tg(cal[flg])
    end
    W, chv, evv, sw, w0 = SimLev.SLib.tac_lag(tg(d), wd, Matrix{Float64}(Wall), hd, lag,
                                             rebalance == "switch" ? nothing : rebalance, dca_day; regel = 1)
    change = chv .== 1
    ev = evv .== 1
    df = copy(data)
    fl === nothing || (SimLev.attrs(df)["filled"] = fl)
    wcols = [".tw_" * a for a in assets]
    for (j, c) in enumerate(wcols)
        df[c] = W[:, j]
    end
    df[".tev"] = ev
    aa = asset_args isa NamedTuple ? pairs(asset_args) : asset_args isa AbstractDict ? (Symbol(k) => v for (k, v) in asset_args) :
         (Symbol(p.first) => p.second for p in asset_args)
    st = SimLev.DataPrep.strategy_from_weights(RVector(w0; names = assets); aa...)
    # Ereignis-Rebalancing nur an den Terminen, ohne Umschichten am ersten Tag (skip = true)
    rb = SimLev.rebalance_plan(; event_col = ".tev", event_mode = "replace", skip = true,
                               event_weight = RList((a => c for (a, c) in zip(assets, wcols))...), thresh = tolerance,
                               thresh_type = tolerance_type)
    res = SimLev._sim_call(df, st, RList("rebalance" => rb, SimLev._sim_kv(sim_args)...))
    tw = _as_weights_m(d, W, assets, get(SimLev.attrs(weights), "source", nothing))
    tac = RList("weights" => tw, "events" => d[ev], "switches" => sw, "lag" => lag, "rebalance" => rebalance)
    res["tactical"] = tac
    res
end

function __init__()
    SimLev.register_print!("SimLevWeights", print_SimLevWeights)
    SimLev.register_plot!("SimLevWeights", SimLev._plot_method(plot_SimLevWeights, "SimLevWeights"))
end

end # module

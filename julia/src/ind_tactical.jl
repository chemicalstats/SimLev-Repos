# Tactical – taktische Allokation über zeitvariable Zielgewichte (r/R/tak_tactical.R)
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

"Spalten-/Elementzugriff auf data.frame-artige Eingaben."
const _df_names = SimLev.DataPrep._names   # gleiche vier Methoden (seit 1.6.4 eine Fassung)
const _tsp_rv = SimLev.Signals._tsp_rv      # seit 1.7.0: übrige Rechnungen im Kern (research_vec op 62)

_has(x, k) = String(k) in _df_names(x)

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

# ═══════════════════════════════════════════════════════════════════════════
# signal_state, momentum_score
# ═══════════════════════════════════════════════════════════════════════════

_sig_part(s, k) = s isa NamedTuple ? getfield(s, Symbol(k)) : s isa AbstractDict ? (haskey(s, k) ? s[k] : s[Symbol(k)]) :
                  getproperty(s, Symbol(k))

"Logischer Vektor mit NA → (Werte, NA-Maske)."
function _lgl(v)
    a = v isa Union{AbstractVector,Tuple} ? collect(v) : [v]
    na = Bool[x === missing || x === nothing || (x isa AbstractFloat && isnan(x)) for x in a]
    val = Bool[na[i] ? false : Bool(a[i] != 0) for i in eachindex(a)]
    (val, na)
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
    # buy und sell gleich lang (_e5_signal; seit 1.6.4 ohne Recyceln); seit 1.7.0 im Kern (sl_sig_state)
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
    # seit 1.7.0 unsortierte Zeilen mit Hinweis sortiert (wie simulation()); Ergebnis je Zeile in der Folge von data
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
    # seit 1.6.0 im Kern (sl_mom_score: Rückblickzeilen ganzzahlig, LOCF, Renditen, Scores); seit 1.7.0 immer (bis
    # 1.6.6 außerhalb der Jahre 1000 bis 9000 ein eigener Rückfallzweig); unsortiert wie findInterval in R ein Fehler
    dd = collect(Date, d)
    dv = Float64[Dates.value(z) - 719163 for z in dd]      # Tage seit 1970-01-01
    lbi = Any[_as_int(m)[1] for m in lb]
    if !isempty(lbi) && any(i -> dv[i+1] < dv[i], 1:length(dv)-1)
        error("'vec' must be sorted non-decreasingly and not contain NAs")
    end
    # seit 1.6.6: unit = "days" zählt Handelstage je Anlage wie die Indikatoren (Kern
    # trading_mask, Modus "auto": Attribut filled, sonst bei Daten mit Sonntagszeilen ein wiederholter Kurs kein Handelstag; Zeilen ohne Kurs zählen nicht,
    # seit 1.7.0 Regel "wert" der Maske statt im Kern der Scores)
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
# tactical_rotation
# ═══════════════════════════════════════════════════════════════════════════

"""
Schwankung einer Anlage für `tactical_rotation(weighting = "inverse_vol")` (R `.rot_vol`; seit 1.6.6):
Wurzel des Mittels der quadrierten Log-Renditen der letzten `n` Handelstage, je Zeile (Nicht-Handelstage mit dem
Vorwert, vor dem ersten vollen Fenster NA); mindestens sqrt(1e-12). Handelstage wie die Indikatoren (Kern
`trading_mask`, Modus "auto") mit endlichem Log-Kurs (seit 1.7.0 Regel "positiv" der Maske); seit 1.7.0 die Rechnung im
Kern (`rot_vol`, `core/slk_ind_signal.h`), die Warnung von `log` bei negativem Kurs aus dem Zähler des Kerns.
"""
function _rot_vol(data, a, day::Vector{Float64}, n::Integer)
    IN = SimLev.Indicators
    x = Vector{Float64}(_num(_col(data, a)))
    mask, _, _ = IN._mask(x, IN._filled(data, a, day), day, IN._MASK["auto"], IN._HANDEL["positiv"])
    vol, neg = IN._rotvol(x, mask, n)
    neg > 0 && @warn "NaNs produced"
    return vol
end

_dp() = SimLev.DataPrep   # Prüfhilfen (data_prep.jl, seit 1.6.4)

_to_date(x, what = "date") = SimLev.DataPrep._to_date(x, what)

_col(x::RFrame, k) = x[String(k)]
_col(x::NamedTuple, k) = getfield(x, Symbol(k))
_col(x::AbstractDict, k) = haskey(x, k) ? x[k] : x[Symbol(k)]

"`as.numeric` einer Spalte (missing → NA)."
_num(v) = Float64[z === missing || z === nothing ? NA : Float64(z) for z in (v isa RVector ? v.values : v)]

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

"""
Handelstage der Risikoanlagen (seit 1.7.0; Kern trading_mask: Attribut filled der Spalte, sonst Regel auto, Zeilen ohne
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

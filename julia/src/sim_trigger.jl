# ─────────────────────────────────────────────────────────────────────────────
# Vorberechnung der Event-Trigger-Spalte (Gegenstück zu sim_compute_rebal_trigger.R)
# ─────────────────────────────────────────────────────────────────────────────

function _getcol(df, name::AbstractString)
    if df isa RFrame
        return haskey(df, name) ? df[name] : nothing
    elseif df isa AbstractDict
        haskey(df, name) && return df[name]
        haskey(df, Symbol(name)) && return df[Symbol(name)]
        return nothing
    elseif df isa NamedTuple
        return haskey(df, Symbol(name)) ? df[Symbol(name)] : nothing
    end
    s = Symbol(name)
    s in propertynames(df) || return nothing
    return getproperty(df, s)
end

# Spalte als Vector{Float64} (seit 1.6.1 eine Hilfe für beide Auslöser)
const _TRIG_FN = "rebalance_trigger"
const _TRIG_SUB_FIELDS = ("type", "threshold", "lev_col", "vol_col", "triggers", "df", "combine")

"Spalte numerisch (eine Spalte nur aus NA zählt als Zahlenspalte), ohne ±Inf."
function _trig_series(df, name::AbstractString, arg::AbstractString)
    col = _getcol(df, name)
    col === nothing && chk_stop("e2.spalte_von", _TRIG_FN, arg, "df")   # bis dahin "Spalte '<name>' fehlt."
    col isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", _TRIG_FN, name)
    kind, arr = all(ismissing, col) ? (:logical, fill(missing, length(col))) : _column(col)
    if kind == :logical && all(ismissing, arr)
        kind, arr = :numeric, fill(NaN, length(arr))
    end
    kind == :numeric || chk_stop("spalte_typ", _TRIG_FN, name, chk_msg("typ.numerisch"))
    v = Float64[x for x in arr]
    any(isinf, v) && chk_stop("e1.spalte_endlich", _TRIG_FN, name)
    return v
end

"""
    rebalance_trigger(df, type; threshold = 10, lev_col = "target_leverage",
                          vol_col = "sigma_ewma", triggers = nothing, out_col = "rebal_trigger",
                          combine = "or")

Logische Trigger-Spalte für `simulation(..., rebalance=rebalance_plan(event_col=...))` vorberechnen.

Berechnet eine binäre Trigger-Spalte, die `simulation` über `event_col` konsumiert. Die gesamte
Schwellenwert-/Bandlogik liegt hier, außerhalb der Engine — der Nutzer kann sie nach Bedarf anpassen oder
ersetzen.

Zeitpunkt: Ein Auslöser am Tag t entsteht aus den Werten desselben Tages, und `simulation` schichtet am Tag t zum
Kurs dieses Tages um (ebenso wirken Gewichte aus `event_weight` am Tag t zum Kurs von t). Spalten, die den
Schlusskurs von t enthalten (z. B. ein aus Kursen berechneter Hebel oder eine Schwankung), vorher um einen Tag
verschieben, sonst handelt die Simulation mit Wissen vom Tagesende.

Vier Trigger-Typen sind implementiert:

- `"abs_leverage"`: Trigger, wenn die absolute Abweichung des Ziel-Hebels vom zuletzt gehaltenen Hebel größer
  als `threshold` ist.
- `"rel_leverage"`: Trigger, wenn die relative Abweichung des Ziel-Hebels vom zuletzt gehaltenen Hebel größer
  als `threshold` ist.
- `"vol_band"`: Trigger, wenn die Volatilität relativ zum letzten Rebalancing-Referenzwert um mehr als
  `threshold` abweicht.
- `"combined"`: OR-Verknüpfung mehrerer Sub-Trigger-Specs aus `triggers` (seit 1.6.5 mit `combine = "and"`
  UND-Verknüpfung).

Der Referenzwert (gehaltener Hebel bzw. Volatilität) ist der erste nicht fehlende Wert (in der Regel der erste
Tag; bei führenden `NA`, etwa in der Anlaufphase einer EWMA-Volatilität, der erste Tag mit Wert; bis dahin
wird nicht ausgelöst) und wird nur an Tagen fortgeschrieben, an denen dieser Trigger auslöst (nicht an
kalendarischen Rebalancing-Tagen in `simulation`). Ausgelöst wird bei einer Abweichung *größer* als die
Schwelle; `NA`-Werte lösen nicht aus. Seit 1.6.5 mit einer kleinen Toleranz, damit eine Abweichung genau auf der
Schwelle nicht je nach Rundung auslöst (absolut: Abweichung größer als `threshold + 1e-12 * max(1, |Referenz|)`,
relativ: größer als `threshold + 1e-12`). Bei `"rel_leverage"` und `"vol_band"` löst seit 1.7.0 nach einem
Referenzwert 0 (etwa nach einem Ausstieg auf Hebel 0 oder bei einer Reihe, die mit 0 beginnt) der erste Wert ungleich 0
aus und wird neue Referenz: der Wiedereinstieg löst aus wie der Ausstieg (bis 1.6.6 ersetzte er seit 1.6.5 die
Referenz, ohne auszulösen; bis 1.6.4 wurde dann nie mehr ausgelöst). Beispiel: Hebel 1, 1, 0, 0, 0, 1,5 mit
`threshold = 10` löst an Tag 3 und Tag 6 aus.

# Argumente
- `df`: `data.frame` mit täglichen Feldern (mindestens eine Zeile). Muss die relevanten numerischen Spalten
  (`lev_col` bzw. `vol_col`) enthalten, sonst Fehler.
- `type`: Character. Trigger-Typ: `"abs_leverage"`, `"rel_leverage"`, `"vol_band"` oder `"combined"`. Kein
  Standardwert; andere Werte führen zu einem Fehler.
- `threshold`: Numerisch. Auslöseschwelle **in Prozent** (Paket-Konvention). Bedeutung je Typ:
  `"abs_leverage"` in Prozentpunkten des Hebels (`10` = 0,10 Hebelabweichung); `"rel_leverage"`/`"vol_band"`
  relative Abweichung (`10` = 10 %). Bei `type = "combined"` ignoriert (Schwellen je Sub-Trigger). Standard:
  `10`.
- `lev_col`: Character. Name der Ziel-Hebel-Spalte in `df`. Wird von `"abs_leverage"` und `"rel_leverage"`
  verwendet. Standard: `"target_leverage"`.
- `vol_col`: Character. Name der Volatilitätsspalte in `df`. Wird von `"vol_band"` verwendet. Standard:
  `"sigma_ewma"`.
- `triggers`: Liste von Sub-Trigger-Specs (nur bei `type = "combined"`). Jeder Eintrag ist eine Liste mit
  `type` und ggf. `threshold` (in Prozent, fehlt er: `10`), `lev_col`, `vol_col`. Die Ergebnisse werden
  OR-verknüpft (zu `combine = "and"` siehe dort); seit 1.7.0 schreiben nach jedem Auslöser alle Sub-Trigger ihren
  Referenzwert fort (der gemeinsam gehaltene Stand; bis 1.6.6 führte jeder Sub-Trigger seinen eigenen und löste nach
  einer Umschichtung zu oft aus). Ohne eigenes `lev_col` bzw. `vol_col` gelten seit 1.7.0 die Angaben des äußeren
  Aufrufs (bis 1.6.6 der Standard). `combine` ist seit 1.6.5 als Feld erlaubt. Standard: `nothing`.
- `out_col`: Character. Name der zu erzeugenden logischen Spalte in `df`. Standard: `"rebal_trigger"`.
  Seit 1.6.4 darf die Spalte in `df` noch nicht vorhanden sein (vorher still überschrieben).
- `combine`: Character, nur bei `type = "combined"` (seit 1.6.5). `"or"` (Standard): ausgelöst, wenn ein
  Sub-Trigger auslöst; seit 1.7.0 mit gemeinsamen Referenzwerten, die an jedem Auslösetag für alle Sub-Trigger
  fortgeschrieben werden (bis 1.6.6 führte jeder seinen eigenen). `"and"`: ausgelöst, wenn alle Sub-Trigger am
  selben Tag ihre Schwelle überschreiten, gemessen gegen gemeinsame Referenzwerte, die an jedem Auslösetag für alle
  Sub-Trigger fortgeschrieben werden; ein `NA` in einem Sub-Trigger verhindert die Auslösung. Mit `"and"` sind nur
  die Typen `"abs_leverage"`, `"rel_leverage"` und `"vol_band"` als Sub-Trigger erlaubt (kein verschachteltes
  `"combined"`).

Seit 1.6.4 geprüft: `df` nur als `RFrame`; `threshold` eine einzelne endliche Zahl `>= 0`; Spaltennamen einzeln und
nicht leer; die genutzte Spalte nur Zahlen oder NA (kein `Inf`); Teil-Trigger nur mit den Feldern `type`,
`threshold`, `lev_col`, `vol_col`, `triggers` und `df` (gleiche Zeilenzahl).

# Rückgabe
`df` mit einer zusätzlichen logischen Spalte `out_col`. `true` bedeutet: an diesem Tag wird Rebalancing
ausgelöst. Tag 1 ist immer `false` (kein Rebalancing am Einstiegstag).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 500
d = RFrame("date" => Date(2020, 1, 1) .+ Day.(0:n-1))
d["ETF"] = 100 .* cumprod(1 .+ 4e-4 .+ 0.012 .* randn(rng, n))
d["target_leverage"] = 2 .+ 0.5 .* sin.(range(0, 4pi; length = n))
d["sigma_ewma"] = 0.01 .+ 0.005 .* abs.(randn(rng, n))
d = rebalance_trigger(d, "abs_leverage"; threshold = 10)
println(sum(d["rebal_trigger"]))     # Anzahl der Rebalancing-Tage
```
"""
function rebalance_trigger(df, type; threshold = 10,
                               lev_col = "target_leverage",
                               vol_col = "sigma_ewma",
                               triggers = nothing, out_col = "rebal_trigger", combine = "or")
    @nospecialize
    # seit 1.7.0: Prüfen und Zerlegen in _trig_spec, die Rechnung im gemeinsamen Kern (core/slc_sim_chk.cpp, sl_trig_run;
    # bis 1.6.6 je Sprache eine Schleife)
    sp = _trig_spec(df, type; threshold = threshold, lev_col = lev_col, vol_col = vol_col, triggers = triggers,
                    out_col = out_col, combine = combine)
    n = sp.n
    V = Matrix{Float64}(undef, n, length(sp.v))
    for (j, v) in enumerate(sp.v)
        V[:, j] = v
    end
    trig = SLib.trig_run(V, UInt8.(sp.abs), Float64.(sp.thr), Int32.(sp.grp); regel = 1)   # seit 1.7.0 Regel 1
    out = copy(df)
    out[String(sp.out_col)] = Vector{Bool}(trig)
    return out
end

"""Prüfungen von `rebalance_trigger` in der bisherigen Reihenfolge (auch für die Teil-Trigger von "combined", die
hierüber statt über den öffentlichen Aufruf gehen) und Zerlegung in Teile: v (Werte je Teil), abs, thr (Prozent), grp
(0 = eigener Auslöser, g >= 1 = UND-Gruppe). Ein verschachteltes "or" wird eingeebnet, ein "and" bleibt eine Gruppe."""
function _trig_spec(df, type; threshold = 10, lev_col = "target_leverage", vol_col = "sigma_ewma",
                    triggers = nothing, out_col = "rebal_trigger", combine = "or")
    @nospecialize
    fn = _TRIG_FN
    # seit 1.6.4 Eingabeprüfung vor der Rechnung: df nur als RFrame, type aus der
    # Liste, threshold eine einzelne endliche Zahl >= 0, Spaltennamen einzeln und nicht leer, die genutzte Spalte
    # numerisch und ohne ±Inf, Teil-Trigger von "combined" mit den Feldern type, threshold, lev_col, vol_col,
    # triggers und df (eigenes df mit gleicher Zeilenzahl; out_col dort nicht)
    chk_df(df, fn, "df")
    n = nrow(df)
    n < 1 && chk_stop("zeilen_keine", fn, "df")   # aus der Tabelle
    type = chk_choice(type, fn, "type", ("abs_leverage", "rel_leverage", "vol_band", "combined"))
    threshold = chk_num1(threshold, fn, "threshold"; lo = 0)
    lev_col = chk_name1(lev_col, fn, "lev_col")
    vol_col = chk_name1(vol_col, fn, "vol_col")
    out_col = chk_name1(out_col, fn, "out_col")
    combine = chk_choice(combine, fn, "combine", ("or", "and"))   # seit 1.6.5
    # seit 1.6.4: vorhandene Spalte nicht still überschreiben
    String(out_col) in names(df) && chk_stop("spalte_vorhanden", fn, out_col, "df", "out_col")
    # Referenz = erster nicht fehlender Wert, NA löst nicht aus; seit 1.6.5 Vergleich mit kleiner Toleranz und Ersatz
    # einer Referenz 0 bei rel_leverage/vol_band durch den ersten Wert != 0 – im Kern
    if type != "combined"
        v = type == "vol_band" ? _trig_series(df, vol_col, "vol_col") : _trig_series(df, lev_col, "lev_col")
        return (n = n, v = Vector{Float64}[v], abs = Bool[type == "abs_leverage"], thr = Float64[Float64(threshold)],
                grp = Int32[0], out_col = out_col)
    end
    # aus der Tabelle (bis dahin "type='combined' benötigt eine nicht-leere Liste 'triggers'.")
    triggers === nothing && chk_stop("fehlt", fn, "triggers")
    (triggers isa Union{AbstractVector,Tuple,AbstractDict,NamedTuple} && isempty(triggers)) &&
        chk_stop("ut1.liste_leer", fn, "triggers")
    (triggers isa Union{AbstractVector,Tuple} && !(triggers isa AbstractVector{<:Pair})) || chk_stop("liste", fn, "triggers")
    subs = Dict{Symbol,Any}[]
    for (i, sub) in enumerate(triggers)
        _is_mapping(sub) || chk_stop("liste", fn, "triggers[[$i]]")
        ps = _kvpairs(sub)
        for p in ps
            p.first in _TRIG_SUB_FIELDS || chk_stop("e1.trigger_feld", fn, p.first, i)
        end
        any(p -> p.first == "type" && p.second !== nothing, ps) || chk_stop("fehlt", fn, "triggers[[$i]]\$type")
        push!(subs, Dict{Symbol,Any}(Symbol(p.first) => p.second for p in ps if p.second !== nothing))   # R modifyList
    end
    V = Vector{Float64}[]; A = Bool[]; T = Float64[]; G = Int32[]; g = Int32(0)
    for (i, kw) in enumerate(subs)
        st = pop!(kw, :type, nothing)
        sdf = pop!(kw, :df, df)   # eigenes df eines Teil-Triggers (wie R; bis 1.6.3 übergangen)
        # seit 1.7.0: lev_col und vol_col des äußeren Aufrufs gelten für Teil-Trigger ohne eigene Angabe
        kw2 = merge(Dict{Symbol,Any}(:lev_col => lev_col, :vol_col => vol_col), kw)
        s = _trig_spec(sdf, st; out_col = "..__sub__..", kw2...)
        s.n == n || chk_stop("e1.trigger_df", fn, n)
        # "and" (seit 1.6.5): nur einfache Teil-Trigger; Spalte und Schwelle im Teilaufruf geprüft
        combine == "and" && st == "combined" && chk_stop("a.trigger_und", fn, i)
        gs = combine == "and" ? fill(Int32(1), length(s.grp)) : Int32[x > 0 ? x + g : Int32(0) for x in s.grp]
        append!(V, s.v); append!(A, s.abs); append!(T, s.thr); append!(G, gs)
        combine == "or" && !isempty(gs) && (g = max(g, maximum(gs)))
    end
    return (n = n, v = V, abs = A, thr = T, grp = G, out_col = out_col)
end

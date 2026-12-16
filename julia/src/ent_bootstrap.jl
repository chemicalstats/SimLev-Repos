# Bootstrap – Gegenstück zu r/R/boo_bootstrap.R und python/simlev/_boo_bootstrap.py
#
# Bootstrap-Pfade für Indizes, Hebelprodukte und Signale:
#   bootstrap_config  Spezifikation (Indizes, Hebelprodukte, Zusatzreihen)
#   bootstrap                         Preis-Pfade im Speicher (Klasse bootstrap_result)
#   bootstrap_validate, bootstrap_data, bootstrap_study_metrics, bootstrap_study,
#   bootstrap_probability, block_length
#
# Datenstrukturen wie in R: Pfade sind Matrizen mit Spaltennamen (NamedMat),
# die Niveau-Variante der Zusatzreihen steht im Attribut `aux_level`
# (`attrs(P)["aux_level"]`). Konfigurationen und Ergebnisse sind RList mit
# S3-Klasse; Ausgabe über register_print!/register_summary!.
#
# Bedingungen in bootstrap_probability(): Zeichenketten in R-Syntax (z. B.
# "cagr > 0 & max_drawdown <= 0.3"), ausgewertet vom gemeinsamen Auswerter
# `SimLev.RExpr` (Vorrang, NA-Logik und Funktionen wie in R). Spaltennamen der
# Ergebnistabelle sind Variablen; freie Variablen kommen aus `env` (Modul,
# NamedTuple oder Dict, Voreinstellung `Main`). Alternativ eine Julia-Funktion
# `RFrame -> Vektor`.

_stop(msg) = error(msg)

_sp(fmt::AbstractString, args...) = SimLev.RFmt.sprintf(fmt, args...)
function _fmtstrs(x; kw...)
    r = SimLev.RFmt.format(x; kw...)
    r isa AbstractString && return [String(r)]
    return String[string(s) for s in r]
end
"R-`format(x)` als ein Text (bei Vektoren `paste(format(x), collapse = \", \")`)."
_fmt1(x; kw...) = join(_fmtstrs(x; kw...), ", ")

function _numvec(x)
    x === nothing && return nothing
    x isa Bool && return nothing
    x isa Real && return [Float64(x)]
    x isa RVector && return _numvec(x.values)
    x isa NamedMat && return _numvec(vec(x.data))
    if x isa AbstractArray
        T = Base.nonmissingtype(eltype(x))
        if T <: Real && !(T <: Bool)
            return Float64[v === missing ? NA : Float64(v) for v in vec(x)]
        end
        isempty(x) && return (eltype(x) <: Union{Real,Missing} && !(Base.nonmissingtype(eltype(x)) <: Bool)) ? Float64[] : nothing
        all(v -> (v isa Real && !(v isa Bool)) || v === missing, x) || return nothing
        return Float64[v === missing ? NA : Float64(v) for v in vec(x)]
    end
    return nothing
end
"`is.numeric(v) && length(v) == 1L && is.finite(v)`."
function _num1(v)
    a = _numvec(v)
    a !== nothing && length(a) == 1 && isfinite(a[1])
end

"Gleitkommavektor aus beliebigen numerischen Eingaben (immer eine neue Kopie)."
_dvec(x::Vector{Float64}) = copy(x)   # seit 1.6.3 eine Kopie (bis 1.6.2 collect und Umwandlung je Wert, gleiche Bits)
_dvec(x) = x === nothing ? Float64[] : x isa Real ? [Float64(x)] : x isa RVector ? Float64.(x.values) :
           x isa NamedMat ? Float64.(vec(x.data)) : Float64[v === missing ? NA : Float64(v) for v in vec(collect(x))]

"Wie `_mat`, aber ohne Kopie bei `Matrix{Float64}` (nur lesende Aufrufer; seit 1.6.5)."
_matro(x::Matrix{Float64}) = x
_matro(x::NamedMat) = x.data isa Matrix{Float64} ? x.data : _mat(x)
_matro(x) = _mat(x)

"`x\$name` für Listen, NamedTuple, Dict, Strukturen (fehlend/NULL → default)."
function _get(x, name::AbstractString, default = nothing)
    x === nothing && return default
    v = if x isa RList || x isa AbstractDict
        haskey(x, name) ? x[name] : (x isa AbstractDict && haskey(x, Symbol(name)) ? x[Symbol(name)] : nothing)
    elseif x isa NamedTuple
        haskey(x, Symbol(name)) ? getfield(x, Symbol(name)) : nothing
    elseif x isa RFrame
        haskey(x, name) ? x[name] : nothing
    elseif x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)
        i = findfirst(p -> string(p.first) == name, x)
        i === nothing ? nothing : x[i].second
    elseif x isa Union{AbstractArray,Number,AbstractString,Function}
        nothing
    else
        s = Symbol(name)
        try
            hasproperty(x, s) ? getproperty(x, s) : nothing
        catch
            nothing
        end
    end
    return v === nothing ? default : v
end

function _todate(x, what)
    d = SimLev.DataPrep._to_date(x, what)
    d isa Date && return [d]
    return d isa AbstractVector ? collect(d) : [d]
end

_days(d::Date) = Dates.value(d - Date(1970, 1, 1))

# ── numerische R-Bausteine ────────────────────────────────────────────────

_rsum(x) = SimLev.r_sum(x)

"`stats::median(x)` (Doubles, NA → NA; R's Teilsortierung über `RStats.median`)."
_median(x) = Float64(SimLev.RStats.median(_dvec(x)))

"`stats::weighted.mean(x, w, na.rm)` (Standardmethode)."
function _weighted_mean(x, w; na_rm = false)
    x = _dvec(x); w = _dvec(w)
    length(w) != length(x) && _stop("'x' and 'w' must have the same length")
    return _rv(34, vcat(x, w), [length(x), na_rm ? 1 : 0], 1)[1]   # seit 1.7.0 im Kern (research_vec op 34)
end

"`suppressWarnings(f())`."
_quiet(f) = Base.CoreLogging.with_logger(f, Base.CoreLogging.NullLogger())
"`suppressMessages(f())`: Meldungen verwerfen (nur die laufende Aufgabe, siehe `RParallel`)."
_no_messages(f) = SimLev.RParallel.suppress_messages(f)

_istrue(x) = x === true || (x isa AbstractVector && length(x) == 1 && x[1] === true)

_is_result(x) = x isa SimLev.SimLevResult || (x isa RList && SimLev.inherits(x, "SimLevResult"))

# ═══════════════════════════════════════════════════════════════════════════
# bootstrap_study()
# ═══════════════════════════════════════════════════════════════════════════

_is_study(x) = x isa RList && SimLev.inherits(x, "SimLevBootstrapStudy")

"Einfaches `deparse()` für Argumentwerte in Fehlermeldungen."
function _deparse(v)
    v === nothing && return "NULL"
    v isa Bool && return v ? "TRUE" : "FALSE"
    v isa AbstractString && return "\"" * escape_string(v) * "\""
    v isa Real && return _as_char(v)
    if v isa AbstractVector
        isempty(v) && return "NULL"
        length(v) == 1 && return _deparse(v[1])
        return "c(" * join([_deparse(x) for x in v], ", ") * ")"
    end
    return string(v)
end

"""
    _keep_count(x, n, who)

Anzahl behaltener Pfade aus `keep_paths` (R: `.keep_count`): `true` = alle Pfade, `false` oder 0 =
keine, ganze Zahl k ≥ 1 = die ersten k Pfade (k > n: still alle). Logisch wird vor der Ganzzahl geprüft (`Bool` ist
in Julia eine Ganzzahl). Fehler bei NA, Text, Vektor, negativen oder nicht ganzen Zahlen. Ergebnis: Anzahl in `0..n`
(Float64; `n` darf `Inf` sein).
"""
function _keep_count(x, n, who)
    x = chk_scalar(x)   # Länge 1 wie Einzelwert
    x isa Bool && return x ? Float64(n) : 0.0
    ok = x isa Real && !(x isa Bool) && isfinite(Float64(x)) && Float64(x) >= 0 && Float64(x) == _round0(Float64(x))
    ok || chk_stop("ut2.keep_paths", who)   # seit 1.6.4 aus der Tabelle
    return min(Float64(x), Float64(n))
end

"Gewichtete Quantile (gewichteter Typ 7, Akinshin 2023), R: `.wquantile`; seit 1.7.0 im Kern (research_vec op 32, mit
R's Regeln für Gewichte anderer Länge)."
function _wquantile(x, w, probs)
    x = _dvec(x); w = _dvec(w); probs = _dvec(probs)
    np_ = length(probs)
    r = _rv(32, vcat(x, w, probs), [length(x), length(w), np_], np_ + 2)
    _wq_meldung(r[np_ + 1], r[np_ + 2])
    return r[1:np_]
end

"""Spaltennamen der Quantile (seit 1.6.5; R `.q_names`): ganze Prozente "q05", sonst mit so vielen
Nachkommastellen wie nötig ("q02.5"); bis 1.6.4 gerundet ("q02", doppelte Namen)."""
function _q_names(probs)
    out = String[]
    for p0 in probs
        p = 100 * Float64(p0)
        if abs(p - _round0(p)) < 1e-8
            push!(out, @sprintf("q%02d", Int(_round0(p))))
            continue
        end
        d = 1
        while d < 8 && abs(p - round(p; digits = d)) >= 1e-8
            d += 1
        end
        push!(out, "q" * Printf.format(Printf.Format("%0$(d + 3).$(d)f"), p))
    end
    return out
end

"probs der Zusammenfassungen (seit 1.6.5; R `.check_probs`): Zahlen von 0 bis 1 ohne NA, doppelte einmal."
function _check_probs(probs, fn)
    vals = probs isa Union{AbstractVector,Tuple} ? collect(Any, probs) : Any[probs]
    ok = !isempty(vals) && all(v -> v isa Real && !(v isa Bool) && !isnan(Float64(v)) && 0 <= Float64(v) <= 1, vals)
    ok || chk_stop("b1.probs", fn)
    out = Float64[]
    for v in vals
        Float64(v) in out || push!(out, Float64(v))
    end
    return out
end

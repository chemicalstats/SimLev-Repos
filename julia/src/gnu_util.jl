# ─────────────────────────────────────────────────────────────────────────────
# Interne Hilfen mehrerer Module (seit 1.6.1; bis 1.6.0 je Modul eine Kopie oder Variante): R's
# `match.arg`, `which.max`, `which.min`; seit 1.6.3 auch die wortgleichen kleinen R-Hilfen von Optimize und Tactical
# (`_sprintf`, `_fmt1`, `_ldsum`, `_colmeans`, `_rowsums`, `_mean_lgl`, `_unique`, `_setdiff`, `_strip_nl`).
# Gegenstück python/simlev/_kon_util.py.
# ─────────────────────────────────────────────────────────────────────────────

"""
    _regel_fang(f, fn, txt, i = nothing)

`f()`; ein Fehler beim Zerlegen oder Auswerten eines Ausdrucks als Text wird zur Paketmeldung mit Funktion,
Regelnummer (`regel_text`) bzw. ohne (`ausdruck_text`), dem Ausdruck und der Ursache (seit 1.7.0; R `.regel_fang`).
"""
function _regel_fang(f, fn, txt, i = nothing)
    try
        return f()
    catch e
        e isa InterruptException && rethrow()
        u = e isa ErrorException ? e.msg : sprint(showerror, e)
        i === nothing ? chk_stop("ausdruck_text", fn, txt, u) : chk_stop("regel_text", fn, Int(i), txt, u)
    end
end

"Zahl als Skalar, kein Wahrheitswert (seit 1.6.4 eine Fassung für DataPrep, DeepAnalysis und Scenarios)."
_isnum(x) = x isa Real && !(x isa Bool)

"""Element `k` (Text) eines Dict, NamedTuple oder Objekts (Ergebnis einer Hülle). Seit 1.6.4 eine Fassung für Backcast
und Optimize (bis 1.6.3 `_getel` bzw. `_getf`)."""
_getel(r, k) = r isa AbstractDict ? r[k] : r isa NamedTuple ? getfield(r, Symbol(k)) : getproperty(r, Symbol(k))

"R's `is.na()` für einen Eintrag (`missing`, `nothing`, NA und NaN); seit 1.6.3 eine Fassung für die damaligen Dateien data, data_prep,
dependence, optimize, overfitting, tactical, RFmt und RStats (bis 1.6.2 acht gleiche Kopien; RExpr bleibt eigen)."
_isna(v) = v === missing || v === nothing || (v isa AbstractFloat && isnan(v))

"""Rechnungen von deep_analysis, data_prep und den gemeinsamen Hilfen im Kern (seit 1.7.0; `research_vec` op 59, Arten
in `core/slk_iba_verteiler.h`; SignalsCore ist erst zur Laufzeit geladen)."""
_da_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(59, Float64[Float64(v) for v in x],
                                                            Float64[Float64(art); Float64[Float64(v) for v in par]], nout)

_setdiff(a, b) = _unique([x for x in a if !(x in b)])

"`unique` mit erster Reihenfolge (Vergleich mit `in`)."
_unique(v) = (out = similar(v, 0); for s in v; s in out || push!(out, s); end; out)

"is.na() für einen Spalteneintrag."
const _isna_val = _isna   # seit 1.6.3

const _EPOCH_D = Date(1970, 1, 1)

_dday(d::Date) = Float64(Dates.value(d - _EPOCH_D))

function _classify_values(vals::AbstractVector)
    n = length(vals)
    ok = [v for v in vals if !_isna_val(v)]
    isempty(ok) && return (:logical, Vector{Union{Missing,Bool}}(fill(missing, n)))
    all(v -> v isa Bool, ok) && return (:logical, Union{Missing,Bool}[_isna_val(v) ? missing : Bool(v) for v in vals])
    all(v -> v isa Real, ok) && return (:numeric, Float64[_isna_val(v) ? NA : Float64(v) for v in vals])
    all(v -> v isa AbstractString, ok) && return (:character, Union{Missing,String}[_isna_val(v) ? missing : String(v) for v in vals])
    if all(v -> v isa Date, ok)
        return (:date, Float64[_isna_val(v) ? NA : _dday(v) for v in vals])
    end
    if all(v -> v isa Union{Date,DateTime}, ok)
        return (:posixct, Float64[_isna_val(v) ? NA : _dday(Date(v)) for v in vals])
    end
    return (:other, Any[v for v in vals])
end

"Eine Spalte in (Art, Vektor) umwandeln."
function _column(v)
    v isa RVector && (v = v.values)
    # Kategorie (R-Faktor) als eigene Art wie in R (seit 1.6.4; bis 1.6.3 still als Text)
    v isa RFmt.RFactor && return (:factor, Union{Missing,String}[x for x in v])
    v isa AbstractVector || (v = [v])
    T = eltype(v)
    S = Base.nonmissingtype(T)
    if S === Bool
        return (:logical, Vector{Union{Missing,Bool}}(v))
    elseif S <: Real && S !== Union{}
        return (:numeric, Float64[x === missing ? NA : Float64(x) for x in v])
    elseif S <: AbstractString && S !== Union{}   # seit 1.6.4 Vector{Missing} wie R NA (logisch)
        return (:character, Union{Missing,String}[x === missing ? missing : String(x) for x in v])
    elseif S === Date
        return (:date, Float64[x === missing ? NA : _dday(x) for x in v])
    elseif S === DateTime
        return (:posixct, Float64[x === missing ? NA : _dday(Date(x)) for x in v])
    end
    return _classify_values(collect(Any, v))
end

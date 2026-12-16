# DeepAnalysis – Gegenstück zu r/R/aus_deep_analysis.R und python/simlev/_aus_deep_analysis.py
#
# result_analysis() analysiert ein oder mehrere Ergebnisse von simulation()
# (oder beliebige Kursreihen) nachträglich: Benchmark-Kennzahlen (Alpha, Beta,
# Capture, Tracking Error, Information Ratio, M²), VaR/CVaR, Rendite- und
# Monatstabellen, Saisonalität, Drawdown-Tabelle, rollierende Kennzahlen und
# geldgewichtete Rendite (MWRR).
#
# Die Hilfen im ersten Abschnitt (Datum, Schlüssel, Statistik-/Formatierungs-
# aufrufe, SVG) nutzen auch Planning und AnalysisTests.

"R's `max()` für Doubles (NA vor NaN, erstes Maximum bei Gleichstand)."
function _rmax(x)
    s = -Inf; upd = false
    for v in x
        v = Float64(v)
        if isnan(v)
            (!upd || !SimLev.isna_strict(s)) && (s = v)
            upd = true
        elseif !upd || v > s
            s = v; upd = true
        end
    end
    upd || @warn "no non-missing arguments to max; returning -Inf"
    s
end
"R's `min()` für Doubles."
function _rmin(x)
    s = Inf; upd = false
    for v in x
        v = Float64(v)
        if isnan(v)
            (!upd || !SimLev.isna_strict(s)) && (s = v)
            upd = true
        elseif !upd || v < s
            s = v; upd = true
        end
    end
    upd || @warn "no non-missing arguments to min; returning Inf"
    s
end

"Schlüssel `format(date, \"%Y\")`."
_key_year(days) = Int[Dates.year(_date1(v)) for v in days]

# ── Statistik / Formatierung (Infrastruktur) ────────────────────────────────

_vecf(x) = x isa AbstractArray ? Float64[Float64(e) for e in vec(collect(x isa SimLev.RVector ? x.values : x))] :
           x isa Real ? [Float64(x)] : _f64(collect(x))

"`print(<matrix>)`."
_print_matrix(io::IO, M) = print(io, _print_txt(SimLev.RFmt.print_matrix, M))

"`message()`: Hinweis auf stderr."
_message(text::AbstractString) = (println(SimLev.RParallel.r_stderr(), text); nothing)

"R-Fehler (`stop(text)`)."
_stop(text::AbstractString) = error(text)

"Erstes Element (Skalar bleibt Skalar)."
_first(x) = x isa AbstractVector || x isa Tuple ? first(x) : x

_str1(x) = x isa AbstractString ? String(x) : String(first(x))

"Tage → Date-Vektor (NaN → missing)."
function _dates(d::AbstractVector)
    any(isnan, d) && return Union{Missing,Date}[isnan(v) ? missing : _EPOCH + Day(Int(v)) for v in d]
    Date[_EPOCH + Day(Int(v)) for v in d]
end
_date1(v::Real) = _EPOCH + Day(Int(v))

"Element eines Ergebnisobjekts (Feld oder Schlüssel; fehlt → nothing)."
function _rget(x, name::AbstractString, default = nothing)
    x === nothing && return default
    if x isa AbstractDict
        return haskey(x, name) ? x[name] : default
    elseif x isa NamedTuple
        return haskey(x, Symbol(name)) ? getfield(x, Symbol(name)) : default
    end
    s = Symbol(name)
    hasproperty(x, s) || return default
    v = try
        getproperty(x, s)
    catch
        return default
    end
    v
end

"`sprintf(fmt, ...)` mit skalaren Argumenten (R-Regeln)."
_sp(fmt::AbstractString, args...) = _str1(SimLev.RFmt.r_sprintf(fmt, args...))

"`print(<data.frame>, row.names = FALSE)`."
_print_df(io::IO, df; row_names::Bool = true) = print(io, _print_txt(SimLev.RFmt.print_data_frame, df; row_names = row_names))

"`round(x, digits)` elementweise (Matrix/Vektor/NamedMat)."
_rround(x::Real, d = 0) = Float64(SimLev.RFmt.r_round(Float64(x), d))
function _rround(M::SimLev.NamedMat, d = 0)
    SimLev.NamedMat(map(v -> _rround(v, d), M.data); rownames = M.rownames, colnames = M.colnames)
end
_rround(M::AbstractArray, d = 0) = map(v -> _rround(v, d), M)

"Druckausgabe (Text von `print()`, RFmt.print_*) mit abschließendem Zeilenumbruch."
_print_txt(f::Function, args...; kw...) = String(f(args...; kw...)) * "\n"

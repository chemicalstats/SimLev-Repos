# Dependence – Gegenstück zu r/R/abh_dependence.R und python/simlev/_abh_dependence.py
#
#   dependence_analysis()   Korrelationen (Pearson, Spearman, Kendall), empirische
#                           Tail-Abhängigkeit, Exceedance-Korrelationen, Copula-Fits,
#                           rollierende Korrelation, DCC(1,1), bedingte Analyse nach
#                           Regimen von Drittvariablen mit Block-Bootstrap
#   copula_fit()            Gauss, t, Clayton, Gumbel, Frank inkl. Rotationen
#   tail_dependence()       empirische Tail-Koeffizienten und Exceedance-Korrelationen
#   dependence_dcc()               DCC(1,1) nach Engle (2002)
#   quantile_regression()          lineare Quantilsregression (exakt, mit Optimalitätsnachweis)
#   tail_regression()       Renditequantile in Abhängigkeit von Drittvariablen
#   tail_covar()        CoVaR / Delta-CoVaR (Adrian & Brunnermeier 2016)
#   dependence_validate()   erhalten Bootstrap-Pfade die Abhängigkeitsstruktur?
#   regime_subset()         Zeilen eines Regimes für Stress-Bootstraps
#
# Drittvariablen gehen immer verzögert ein: Die Rendite der Periode t wird dem
# Zustand zugeordnet, der am Ende der Periode t - 1 bekannt war.
#
# Bedingungen als Text (`regime_subset(condition = "infl >= 4 & us > 1")`,
# `view_prob(expr)` in Scenarios) werden wie in R über den Spalten ausgewertet,
# siehe `_eval_condition`.

const _NA = SimLev.NA
const RFrame = SimLev.RFrame
const RList = SimLev.RList
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# ipr_pruefen.jl, Bausteine e4.* der Tabelle eingabe). Gegenstücke in abh_dependence.R und _abh_dependence.py.
# ═════════════════════════════════════════════════════════════════════════════

using ..SimLev: chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1, chk_max, chk_msg,
                chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop


_e4_isfactor(@nospecialize(x)) = x isa SimLev.RFmt.RFactor

"R-`message()`: Text mit Zeilenumbruch auf `stderr`."
const message = SimLev.DataPrep.message   # seit 1.6.3 eine Fassung

_r_round(x::Real) = Float64(SimLev.RFmt.r_round(Float64(x)))
_r_round(x::AbstractArray, d) = map(v -> Float64(SimLev.RFmt.r_round(Float64(v), d)), x)

function _days(d)
    Float64[v === missing ? _NA : Float64(SimLev.to_days(v)) for v in (d isa AbstractVector ? d : [d])]
end

_is_frame(x) = x isa RFrame || x isa NamedTuple || (x isa AbstractDict && !(x isa RList)) || (x isa AbstractVector{<:Pair} && SimLev.as_rframe(x) isa RFrame)

_getopt(x::Nothing, k) = nothing
_getopt(x::NamedTuple, k) = haskey(x, Symbol(k)) ? getfield(x, Symbol(k)) : nothing
_getopt(x::AbstractDict, k) = haskey(x, k) ? x[k] : (haskey(x, Symbol(k)) ? x[Symbol(k)] : nothing)
# seit 1.6.5: Vektor von Paaren wie in _e4_breaks angenommen (bis 1.6.4 still übergangen)
function _getopt(x::AbstractVector{<:Pair}, k)
    for p in x
        string(p.first) == string(k) && return p.second
    end
    nothing
end
_getopt(x, k) = nothing

"Kursspalte prüfen: vorhandene Werte müssen positiv und endlich sein (`.dep_check_prices`)."
function _dep_check_prices(v, a, d)
    v = _fvec(v)
    bad = findall(x -> !isnan(x) && (!isfinite(x) || x <= 0), v)
    if !isempty(bad)
        dd = d isa AbstractVector ? d[bad[1]] : d
        more = length(bad) > 1 ? " und $(length(bad) - 1) weitere Werte" : ""
        # seit 1.6.4 ohne den Wert, mit dem Datum als Ort in data
        error(chk_msg("c.m_dep_check_prices", a, _date_str(dd), more))
    end
    v
end

"Kriterium im Druck."
_cop_crit_text(crit) = crit == "bic_aic" ? "AIC, Unabhängigkeit nach BIC" : uppercase(crit)

# ── Druck ────────────────────────────────────────────────────────────────

"Matrix mit dimnames wie `print(m)` (über RFmt)."
function _print_matrix(M, rn, cn)
    s = SimLev.RFmt.print_matrix(NamedMat(M; rownames = rn, colnames = cn))
    String(s)
end

# ── Bedingungen als Text ─────────────────────────────────────────────────

"""
    _eval_condition(expr, data; env = Main)

Bedingung als Text über den Spalten von `data` auswerten (wie
`eval(parse(text = expr), data, parent.frame())` in R) mit dem gemeinsamen
Auswerter `SimLev.RExpr` (R-Syntax, Vorrang und NA-Logik wie in R); freie
Variablen aus `env` (bei einem Modul seit 1.6.4 nur dessen eigene Namen, `SimLev._UserEnv`). Eine Julia-Funktion
`f` wird als `f(data)` aufgerufen.
"""
function _eval_condition(expr, data; env = Main, fn = nothing)
    expr isa Function && return expr(data)
    # seit 1.6.4 nur die eigenen Namen von env wie tactical_rules (bis 1.6.3 auch Base und
    # Paketfunktionen, z. B. minimum, first, nrow)
    f() = SimLev.RExpr.eval_r(String(expr), _as_frame(data); env = env isa Module ? SimLev._UserEnv(env) : env, kurz = true)
    # seit 1.7.0 mit fn: Fehler als Paketmeldung ausdruck_text mit Funktion, Ausdruck und Ursache (R .regel_fang)
    fn === nothing ? f() : SimLev._regel_fang(f, fn, String(expr))
end

"""Episode je Zeile aus dem Attribut `episodes` von `regime_subset()` (R `.sl_abschnitt`; seit 1.7.0: Funktionen mit
Kurs-Eingabe lassen Renditen über die Nahtstellen weg): Nummer der Episode je Zeile, wenn das Attribut zur Tabelle passt
(mindestens zwei Episoden, Längen ganze Zahlen >= 1 mit Summe nrow(data)), sonst `nothing`."""
function _sl_abschnitt(data)
    data isa SimLev.RFrame || return nothing
    ep = get(SimLev.attrs(data), "episodes", nothing)
    (ep isa SimLev.RFrame && haskey(ep, "length") && SimLev.nrow(ep) >= 2) || return nothing
    lc = ep["length"]
    T = Base.nonmissingtype(eltype(lc))
    (T !== Union{} && T <: Real && !(T <: Bool)) || return nothing
    any(v -> v === missing || isnan(Float64(v)), lc) && return nothing
    l = Float64[Float64(v) for v in lc]
    (all(>=(1), l) && all(v -> v == trunc(v), l) && sum(l) == SimLev.nrow(data)) || return nothing
    return reduce(vcat, [fill(i, Int(l[i])) for i in eachindex(l)])
end

"""Nahtstellen der Episoden (true: hier beginnt eine andere Episode als in der Vorzeile) mit Hinweis (R `.sl_grenze`);
`nothing` ohne Episoden."""
function _sl_grenze(ab)
    (ab === nothing || length(ab) < 2) && return nothing
    g = Bool[false; [ab[i] != ab[i-1] for i in 2:length(ab)]]
    message(SimLev.chk_msg("kal.episoden", length(unique(ab)), count(g)))
    return g
end

_date_str(d) = d === missing ? "NA" : Dates.format(d isa Date ? d : SimLev.from_days(Int(d)), "yyyy-mm-dd")

_fmat(X::NamedMat) = Matrix{Float64}(X.data)
_fmat(X::AbstractMatrix) = Matrix{Float64}(X)
_fmat(X::AbstractVector) = reshape(_fvec(X), :, 1)
_fmat(X::Real) = fill(Float64(X), 1, 1)
_fmat(X::RFrame) = isempty(X.cols) ? zeros(SimLev.nrow(X), 0) : reduce(hcat, [_fvec(c) for c in X.cols])
_fvec(x::AbstractVector{Float64}) = Vector{Float64}(x)
_fvec(x::RVector) = _fvec(x.values)
_fvec(x::AbstractVector) = Float64[_num1(v) for v in x]
_fvec(x::AbstractMatrix) = _fvec(vec(x isa NamedMat ? x.data : x))
_fvec(x::Tuple) = _fvec(collect(x))
_fvec(x::Real) = [Float64(x)]
_fvec(::Nothing) = Float64[]
_fvec(::Missing) = [_NA]

_num1(v::Real) = Float64(v)
_num1(::Missing) = _NA
_num1(::Nothing) = _NA
_num1(v::Date) = Float64(SimLev.to_days(v))
function _num1(v::AbstractString)
    x = tryparse(Float64, strip(v))
    x === nothing ? _NA : x
end
_num1(v) = _NA

"Datenrahmen aus RFrame, NamedTuple oder Dict."
_as_frame(data::RFrame) = data
_as_frame(data::NamedTuple) = RFrame((String(k) => v for (k, v) in pairs(data))...)
_as_frame(data::AbstractDict) = RFrame((String(k) => v for (k, v) in data)...)
_as_frame(data::AbstractVector{<:Pair}) = (f = SimLev.as_rframe(data); f isa RFrame ? f : chk_stop("c.m_dep_returns"))
_as_frame(data) = chk_stop("c.m_dep_returns")

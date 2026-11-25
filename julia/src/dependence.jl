# Dependence – Gegenstück zu r/R/dependence.R und python/simlev/dependence.py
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
module Dependence

import ..SimLev
using ..SimLev: _match_arg   # util.jl (seit 1.6.1 eine Fassung)
using ..SimLev: _grid_bars!, _grid_lines!, _grid_scatter!, _grid_svg
using Dates

export copula_fit, tail_dependence, dependence_dcc, dependence_analysis, quantile_regression, tail_regression,
       tail_covar, dependence_validate, regime_subset

const _NA = SimLev.NA
const RFrame = SimLev.RFrame
const RList = SimLev.RList
const RVector = SimLev.RVector
const NamedMat = SimLev.NamedMat

# ═════════════════════════════════════════════════════════════════════════════
# Eingabeprüfung Abhängigkeit, Regime, Optimierung, Backcast, Szenarien (seit 1.6.4; Hilfen in
# pruefen.jl, Bausteine e4.* der Tabelle eingabe). Gegenstücke in dependence.R und dependence.py.
# ═════════════════════════════════════════════════════════════════════════════

using ..SimLev: chk_bool1, chk_choice, chk_cols, chk_col_nofactor, chk_df, chk_fmt, chk_int1, chk_max, chk_msg,
                chk_name1, chk_nofactor, chk_num1, chk_scalar, chk_stop


_e4_isfactor(@nospecialize(x)) = x isa SimLev.RFmt.RFactor
_e4_isna(@nospecialize(v)) = v === missing || v === nothing || (v isa AbstractFloat && isnan(v))
_e4_numscalar(@nospecialize(v)) = v isa Real && !(v isa Bool)
_e4_col(@nospecialize(data), nm) = data isa RFrame ? data[nm] : error("data")

"""Vektor nicht leerer Namen (Spalten) ohne NA und ohne doppelte, mindestens einer; mit `no_date` nicht `"date"` (R
`.e4_names`). Ergebnis als `Vector{String}`."""
function _e4_names(@nospecialize(x), fn, arg; null_ok::Bool = false, no_date::Bool = true)
    x === nothing && null_ok && return nothing
    chk_nofactor(x, fn, arg)
    v = x isa Union{AbstractString,Symbol} ? Any[x] : x isa Union{AbstractVector,Tuple} ? Any[e for e in x] : nothing
    (v === nothing || isempty(v) || !all(c -> (c isa AbstractString || c isa Symbol) && !isempty(string(c)), v)) &&
        chk_stop("e3.namen", fn, arg)
    out = String[string(c) for c in v]
    length(unique(out)) < length(out) && chk_stop("e2.doppelt", fn, arg)
    no_date && "date" in out && chk_stop("e4.date", fn, arg)
    return out
end

"""Numerischer Vektor (keine Matrix, Tabelle, kein Text, keine Wahrheitswerte, kein Faktor); NA erlaubt; eine
einzelne Zahl zählt als Vektor der Länge 1 (R `.e4_vec`)."""
function _e4_vec(@nospecialize(x), fn, arg)
    chk_nofactor(x, fn, arg)
    xv = x isa RVector ? x.values : x isa Tuple ? collect(Any, x) : x
    ok = _e4_numscalar(xv) || (xv isa AbstractVector && !(xv isa AbstractMatrix) && !isempty(xv) &&
                               all(v -> _e4_numscalar(v) || _e4_isna(v), xv) && any(_e4_numscalar, xv))
    ok || chk_stop("zahlen", fn, arg)
    return x
end

"""Zahlenspalte (kein Faktor, kein Text, keine Wahrheitswerte); eine Spalte nur aus NA gilt als Zahlenspalte
(R `.e4_numcol`)."""
function _e4_numcol(@nospecialize(data), col, fn)
    v = _e4_col(data, col)
    v isa SimLev.RFmt.RFactor && chk_stop("spalte_faktor", fn, col)
    k, a = SimLev._column(v)
    k == :factor && chk_stop("spalte_faktor", fn, col)
    (k == :numeric || all(_e4_isna, a)) || chk_stop("spalte_typ", fn, col, chk_msg("typ.numerisch"))
    return data
end

"""Kursdaten: Tabelle mit Spalte `date` (kein Faktor) und den Zahlenspalten `cols` (R `.e4_data`).
"""
function _e4_data(@nospecialize(data), cols, fn)
    chk_df(data, fn, "data")
    chk_cols(data, vcat(["date"], collect(String, cols)), fn)
    chk_col_nofactor(data, "date", fn)
    for k in cols
        _e4_numcol(data, k, fn)
    end
    return data
end

"Keine gemeinsame Spalte in `a` und `b` (R `.e4_disjoint`)."
function _e4_disjoint(a, b, fn, arg_a, arg_b)
    (a === nothing || b === nothing) && return a
    isempty(intersect(a, b)) || chk_stop("e4.gemeinsam", fn, arg_a, arg_b)
    return a
end

"Anzahl: ganze Zahl ≥ lo, höchstens hi (R `.e4_count`). Ergebnis: Einzelwert."
function _e4_count(@nospecialize(x), fn, arg; lo = 1, hi = SimLev.SL_MAX_N, null_ok::Bool = false)
    x = chk_scalar(x)
    x === nothing && null_ok && return x
    chk_int1(x, fn, arg; lo = lo)
    chk_max(x, hi, fn, arg)
    return x
end

"Vektor von Anteilen echt zwischen 0 und 1 ohne doppelte Werte (R `.e4_probs`). Ergebnis: `Vector{Float64}`."
function _e4_probs(@nospecialize(x), fn, arg)
    chk_nofactor(x, fn, arg)
    xv = x isa RVector ? x.values : x isa Tuple ? collect(Any, x) : x
    ok = _e4_numscalar(xv) || (xv isa AbstractVector && !(xv isa AbstractMatrix) && !isempty(xv) && all(_e4_numscalar, xv))
    a = ok ? Float64[Float64(v) for v in (xv isa AbstractVector ? xv : [xv])] : Float64[]
    (ok && all(isfinite, a) && all(v -> 0 < v < 1, a) && length(unique(a)) == length(a)) || chk_stop("e4.anteile", fn, arg)
    return a
end

"""breaks: `nothing` oder nach Spalten aus `conditions` benannte Liste (Dict, NamedTuple, Paare) streng steigender
Zahlengrenzen ohne NA (Länge ≥ 2; R `.e4_breaks`)."""
function _e4_breaks(@nospecialize(breaks), conditions, fn)
    breaks === nothing && return breaks
    pr = breaks isa NamedTuple ? [String(k) => v for (k, v) in pairs(breaks)] :
         breaks isa AbstractDict ? [string(k) => v for (k, v) in breaks] :
         breaks isa AbstractVector{<:Pair} ? [string(p.first) => p.second for p in breaks] : nothing
    (pr === nothing || any(p -> isempty(p.first), pr) || length(unique(first.(pr))) < length(pr)) && chk_stop("e4.breaks", fn)
    for (k, b) in pr
        (conditions !== nothing && k in conditions) || chk_stop("e4.breaks_name", fn, k)
        ok = !_e4_isfactor(b) && (b isa AbstractVector && !(b isa AbstractMatrix)) && length(b) >= 2 &&
             all(_e4_numscalar, b) && all(v -> !isnan(Float64(v)), b) && all(i -> Float64(b[i]) > Float64(b[i-1]), 2:length(b))
        ok || chk_stop("e4.breaks", fn)
    end
    return breaks
end

"Auswahl als Name aus `nm` oder ganze Zahl 1 bis length(nm) (R `.e4_pick`). Ergebnis: Einzelwert."
function _e4_pick(@nospecialize(v), nm, fn, arg)
    v = chk_scalar(v)
    if v isa AbstractString
        v in nm || chk_stop("auswahl", fn, arg, join(("\"$c\"" for c in nm), ", "))
    else
        chk_int1(v, fn, arg; lo = 1, hi = length(nm))
    end
    return v
end

"""Bedingung als Wahrheitswerte wie R `as.logical` (Text "TRUE"/"FALSE" usw., Zahlen ungleich 0 = wahr, anderer Text
NA), NA = false (mildere Regel); Faktor, Datum, Matrix und andere Objekte sind ein
Fehler (R `.e4_cond`). Ergebnis: `Vector{Bool}`."""
function _e4_cond(@nospecialize(cond), fn)
    _e4_isfactor(cond) && chk_stop("e4.bedingung", fn)
    cv = cond isa RVector ? cond.values : cond
    cv isa AbstractMatrix && chk_stop("e4.bedingung", fn)
    cv = cv isa AbstractVector ? cv : Any[cv]
    out = falses(length(cv))
    for (i, v) in enumerate(cv)
        _e4_isna(v) && continue
        if v isa Bool
            out[i] = v
        elseif _e4_numscalar(v)
            out[i] = Float64(v) != 0.0
        elseif v isa AbstractString
            v in ("T", "TRUE", "true", "True", "F", "FALSE", "false", "False") ||
                chk_stop("e4.bedingung_text", fn)              # nicht lesbarer Text ist ein Fehler
            out[i] = v in ("T", "TRUE", "true", "True")
        else
            chk_stop("e4.bedingung", fn)
        end
    end
    return Vector{Bool}(out)
end

# ═════════════════════════════════════════════════════════════════════════════
# Aufrufe gemeinsamer Bausteine (andere Bearbeiter; erst beim Aufruf aufgelöst)
# ═════════════════════════════════════════════════════════════════════════════

"Element `k` eines Ergebnisses (RList, Dict, NamedTuple, Objekt mit Feld)."
function _el(o, k::AbstractString)
    o isa NamedTuple && return getfield(o, Symbol(k))
    o isa AbstractDict && return haskey(o, k) ? o[k] : o[Symbol(k)]
    o isa RVector && return o[k]
    return getproperty(o, Symbol(k))
end

_to_date(x, what) = SimLev.DataPrep._to_date(x, String(what))
_fill_na(x, method; keep_leading = false) =
    _fvec(SimLev.Backcast._fill_na(x, method; keep_leading = keep_leading))
_roll_var(x, n) = _fvec_r(SimLev.Signals._roll_var(x, n))
_roll_cov(x, y, n) = _fvec_r(SimLev.Signals._roll_cov(x, y, n))
_roll_mean(x, n) = _fvec_r(SimLev.Signals._roll_mean(x, n))
"Zufall der C-Bibliothek slc."
_SL() = SimLev.SLib
_boot_idx_stationary(n_src, n_out, L, stream) = Vector{Int}(SimLev.SLib.boot_idx_stationary(n_src, n_out, L; stream = stream))
_pw_block_stationary(x) = Float64(_el(SimLev.Bootstrap._pw_block(x), "stationary"))

_errmsg(e) = e isa ErrorException ? e.msg : sprint(showerror, e)

"R-`message()`: Text mit Zeilenumbruch auf `stderr`."
const message = SimLev.DataPrep.message   # seit 1.6.3 eine Fassung

"Warnungen unterdrücken (`suppressWarnings`)."
const _quietly = SimLev.Bootstrap._quiet   # seit 1.6.3 eine Fassung

# ── Statistik-Bausteine (RStats, RLinalg, RFmt, RLibm, SLib) ──────────────

_quantile(x, probs; na_rm = false) =
    _fvec_r(SimLev.RStats.quantile(_fvec_r(x), _fvec_r(probs); na_rm = na_rm, names = false))
_q1(x, p; na_rm = false) = _quantile(x, [Float64(p)]; na_rm = na_rm)[1]
_cor_raw(x, y = nothing; method = "pearson") =
    y === nothing ? SimLev.RStats.cor(x; method = method) : SimLev.RStats.cor(x, y; method = method)
_cor1(x, y; method = "pearson") = _fvec_r(_cor_raw(_fvec_r(x), _fvec_r(y); method = method))[1]
_cormat(X; method = "pearson") = _fmat_r(_cor_raw(_fmat_r(X); method = method))
_median(x; na_rm = false) = Float64(SimLev.RStats.median(_fvec_r(x); na_rm = na_rm))
"`A %m% B` (slc-Matrixprodukt); Vektor B als Spalte."
_matprod(A, B) = _fmat_r(SimLev.SLib.matmul(_fmat_r(A), B isa AbstractVector ? reshape(_fvec_r(B), :, 1) : _fmat_r(B)))
_matvec(A, b) = vec(_matprod(A, reshape(_fvec_r(b), :, 1)))

"`sprintf` für einen Satz Skalare (über RFmt)."
function _sprintf(fmt::AbstractString, args...)
    r = SimLev.RFmt.sprintf(fmt, args...)
    r isa AbstractString ? String(r) : String(first(r))
end
"`sprintf` vektorisiert (R-Recycling über die längste Eingabe)."
function _sprintf_vec(fmt::AbstractString, args...)
    vs = [a isa AbstractVector ? a : [a] for a in args]
    n = isempty(vs) ? 1 : maximum(length, vs)
    any(v -> length(v) == 0, vs) && return String[]
    String[_sprintf(fmt, (v[(i-1)%length(v)+1] for v in vs)...) for i in 1:n]
end
"`paste(format(x), collapse = \", \")` (R's `format` über RFmt)."
function _fmt1(x)
    x === nothing && return ""
    x isa Tuple && (x = collect(x))
    r = SimLev.RFmt.format(x)
    r isa AbstractString && return String(r)
    join(String.(collect(r)), ", ")
end
_date_str(d) = d === missing ? "NA" : Dates.format(d isa Date ? d : SimLev.from_days(Int(d)), "yyyy-mm-dd")
function _signif_str(x, dg::Int = 3)
    v = Float64(SimLev.RFmt.signif(Float64(x), dg))
    dg <= 7 && return _fmt1(v)
    r = SimLev.RFmt.format(v; digits = dg)
    r isa AbstractString ? String(r) : join(String.(collect(r)), ", ")
end
_r_round(x::Real) = Float64(SimLev.RFmt.r_round(Float64(x)))
_r_round(x::AbstractArray, d) = map(v -> Float64(SimLev.RFmt.r_round(Float64(v), d)), x)

# ═════════════════════════════════════════════════════════════════════════════
# Kleine R-Hilfen (base-Semantik)
# ═════════════════════════════════════════════════════════════════════════════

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
# seit 1.6.4: wie _fvec/_fmat, aber ohne Kopie, wenn die Eingabe schon ein Vector{Float64} bzw. Matrix{Float64}
# ist. Nur, wo das Ergebnis sicher nur gelesen wird (nicht verändert, nicht zurückgegeben oder gespeichert) oder ein
# frisch berechnetes Feld ist, auf das sonst niemand verweist; sonst _fvec/_fmat (Kopie). Gleiche Werte.
_fvec_r(x::Vector{Float64}) = x
_fvec_r(x) = _fvec(x)
_fmat_r(X::Matrix{Float64}) = X
_fmat_r(X::NamedMat) = X.data isa Matrix{Float64} ? X.data : _fmat(X)
_fmat_r(X::AbstractVector) = reshape(_fvec_r(X), :, 1)
_fmat_r(X) = _fmat(X)
_num1(v::Real) = Float64(v)
_num1(::Missing) = _NA
_num1(::Nothing) = _NA
_num1(v::Date) = Float64(SimLev.to_days(v))
function _num1(v::AbstractString)
    x = tryparse(Float64, strip(v))
    x === nothing ? _NA : x
end
_num1(v) = _NA

"`as.numeric(x)` (nicht Zahlen → NA)."
_num(x) = _fvec(x)

"""Rechnungen von dependence, regimes und vine im Kern (seit 1.6.7; `research_vec` op 58, Arten in
`core/research_core_impl.h`)."""
_dep_rv(art, x, par, nout) = SimLev.SignalsCore.research_vec(58, Float64[Float64(v) for v in x],
                                                             Float64[Float64(art); Float64[Float64(v) for v in par]], nout)

"R `min()` (NA vor NaN, sonst NaN pflanzt sich fort; leer = Inf; seit 1.6.7 im Kern, op 58 Art 13)."
_rmin(xs...) = _dep_rv(13, Float64[v for x in xs for v in _fvec_r(x)], [0], 1)[1]
"R `max()` (seit 1.6.7 im Kern, op 58 Art 13)."
_rmax(xs...) = _dep_rv(13, Float64[v for x in xs for v in _fvec_r(x)], [1], 1)[1]

"`pmax(a, b)` für Vektor und Skalar (R-Regeln: NaN in `b` gewinnt, NaN in `a` bleibt)."
_pmax(a::AbstractVector, b::Real) = Float64[(b > v || isnan(b)) ? Float64(b) : v for v in a]

"`rank(x, ties.method = \"average\")` (`RStats.r_rank`, -0 und 0 gleichrangig)."
function _rank_avg(x)
    r = SimLev.RStats.r_rank(_fvec_r(x))
    Float64[Float64(t) for t in (r isa RVector ? r.values : r isa AbstractVector ? r : [r])]
end

"Pseudo-Beobachtungen (Ränge / (n + 1); seit 1.6.7 im Kern, op 58 Art 0)."
_pobs(x) = (v = _fvec_r(x); _dep_rv(0, v, Float64[], length(v)))

"`combn(k, 2)` als Liste von (i, j) in R-Reihenfolge."
# combn(k, 2) als Liste (i, j) in R-Reihenfolge (seit 1.6.7 über sl_r_combn)
function _combn2(k::Integer)
    k < 2 && return Tuple{Int,Int}[]
    c = SimLev._rb_combn(Int(k), 2)
    [(Int(c[1, t]), Int(c[2, t])) for t in 1:size(c, 2)]
end
_i32(v) = Int32[Int32(x) for x in v]
_pairs_cols(pidx) = (Int32[Int32(i) for (i, _) in pidx], Int32[Int32(j) for (_, j) in pidx])

"`colMeans` (long-double-Summe / n; C-Kern)."
_colmeans(X) = (A = _fmat_r(X); SimLev._ld_colsums(A; mean = true))

"`rowSums` (long double)."
function _rowsums(X)
    X = _fmat_r(X)
    size(X, 2) == 0 && return zeros(size(X, 1))
    _fvec_r(SimLev.r_rowsums([X[:, j] for j in 1:size(X, 2)]))
end

"Stabile Reihenfolge wie `order()` (NA/NaN zuletzt, -0 == 0; seit 1.6.7 im Kern, op 58 Art 12 über `sl_r_order`)."
_order(v) = (x = _fvec_r(v); Int[Int(i) for i in _dep_rv(12, x, Float64[], length(x))])

const _isna_el = SimLev._isna   # r/rnum.jl (seit 1.6.3)
"`complete.cases` über Spalten."
function _complete_rows(cols...)
    isempty(cols) && return Bool[]
    ok = trues(length(cols[1]))
    for c in cols, i in eachindex(ok)
        _isna_el(c[i]) && (ok[i] = false)
    end
    collect(ok)
end

function _days(d)
    Float64[v === missing ? _NA : Float64(SimLev.to_days(v)) for v in (d isa AbstractVector ? d : [d])]
end

"`seq(a, b, length.out = n)` (seq.default; seit 1.6.7 C-Kern `sl_r_seq_out` über `RStats.seq_out`)."
_seq_len_out(a::Float64, b::Float64, n::Int) = SimLev.RStats.seq_out(a, b, n)

"`.bincode` (Intervallnummern 1..; 0 = NA; seit 1.6.0 C-Kern sl_r_bincode)."
_bincode(x, breaks; right = true, include_lowest = false) =
    SimLev._rb_bincode(collect(Float64, _fvec_r(x)), collect(Float64, _fvec_r(breaks)), right, include_lowest)

"`cut(x, k, labels = FALSE)` mit einer Intervallanzahl `k` (Codes 1..k, 0 = NA; seit 1.6.7 C-Kern `sl_r_cut_n` über
`RStats.cut`)."
function _cut_n(x, k::Integer)
    code = SimLev.RStats.cut(collect(Float64, _fvec_r(x)), Int(k); labels = false)
    Int[c === missing ? 0 : Int(c) for c in (code isa AbstractVector ? code : [code])]
end

"Matrix und Spaltennamen (`as.matrix`)."
function _as_matrix(X)
    # seit 1.6.4 ohne Kopie: alle Aufrufer (_kendall, dependence_dcc, quantile_regression) lesen nur
    X isa NamedMat && return _fmat_r(X), X.colnames
    X isa RFrame && return _fmat(X), names(X)
    X isa AbstractMatrix && return _fmat_r(X), nothing
    return _fmat_r(X), nothing
end

_as_names(::Nothing) = String[]
_as_names(x::AbstractString) = [String(x)]
_as_names(x::Symbol) = [String(x)]
_as_names(x) = String[string(v) for v in x]

"Datenrahmen aus RFrame, NamedTuple oder Dict."
_as_frame(data::RFrame) = data
_as_frame(data::NamedTuple) = RFrame((String(k) => v for (k, v) in pairs(data))...)
_as_frame(data::AbstractDict) = RFrame((String(k) => v for (k, v) in data)...)
_as_frame(data::AbstractVector{<:Pair}) = (f = SimLev.as_rframe(data); f isa RFrame ? f : chk_stop("c.m_dep_returns"))
_as_frame(data) = chk_stop("c.m_dep_returns")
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

# ═════════════════════════════════════════════════════════════════════════════
# Renditen und Pseudo-Beobachtungen
# ═════════════════════════════════════════════════════════════════════════════

"""
    _dep_sort_dates(data, what = "data")

Zeilen nach Datum ordnen (`.dep_sort_dates`): fehlende oder doppelte Daten sind
ein Fehler, unsortierte Zeilen werden mit Hinweis aufsteigend sortiert; `date`
wird per `DataPrep._to_date` in `Date` gewandelt.
"""
function _dep_sort_dates(data, what::AbstractString = "data")
    data = copy(_as_frame(data))
    d = _to_date(data["date"], "$what: Spalte 'date'")
    d = collect(d)
    data["date"] = d
    na = findall(v -> v === missing, d)
    if !isempty(na)
        chk_stop("c.m_dep_sort_dates", what, join(string.(first(na, 5)), ", "))
    end
    days = _days(d)
    if length(unique(days)) < length(days)
        seen = Set{Float64}(); dset = Set{Float64}(); dup = Float64[]
        for v in days
            if v in seen && !(v in dset)
                push!(dup, v); push!(dset, v)
            end
            push!(seen, v)
        end
        txt = join([_date_str(SimLev.from_days(Int(v))) for v in first(dup, 5)], ", ")
        more = length(dup) > 5 ? " und $(length(dup) - 5) weitere" : ""
        chk_stop("c.m_dep_sort_dates_2", what, txt, more)
    end
    if any(i -> days[i+1] < days[i], 1:(length(days)-1))
        message(SimLev.chk_msg("bs.sortiert", what))
        o = sortperm(days)
        f = get(SimLev.attrs(data), "filled", nothing)
        data = SimLev.rows(data, o)
        # seit 1.6.6 mit dem Attribut filled in derselben Ordnung (bis dahin ließ Julia es weg, R las es falsch)
        (f isa SimLev.RFrame && SimLev.nrow(f) == length(o)) && (SimLev.attrs(data)["filled"] = SimLev.rows(f, o))
    end
    data
end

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

"""
Gemeinsame Handelstage mehrerer Kursspalten (R `.dep_trading`; seit 1.6.6): eine Zeile zählt,
wenn sie für jede Anlage ein Handelstag ist (Kern `trading_mask`, Modus "auto") und jede Anlage einen Kurs hat (seit
1.6.7 beides im Kern, Mehrspaltenmaske mit Regel "wert").
"""
function _dep_trading(data, assets, day::Vector{Float64})
    IN = SimLev.Indicators
    return IN._mask_gemeinsam(length(day), [Vector{Float64}(_num(data[a])) for a in assets],
                              Any[IN._filled(data, a, day) for a in assets], day, IN._MASK["auto"], IN._HANDEL["wert"])
end

"""
Eingaben der Periodenrenditen (R `.dep_inputs`; seit 1.6.7 eine Stelle für `_dep_returns` und `Optimize._opt_returns`):
Tabelle nach Datum sortiert, Daten und Tage, bei "day" die gemeinsamen Handelstage, Kurse je Anlage geprüft (Meldung)
als Matrix, Zustandsspalten.
"""
function _dep_inputs(data, assets, conditions, frequency)
    data, grenze = _dep_sort_naht(data)   # seit 1.6.7 mit den Nahtstellen der Episoden
    d = collect(data["date"])
    nr = length(d)
    dd = SimLev.Indicators._tage(d)
    # seit 1.6.6: bei "day" nur gemeinsame Handelstage (bis 1.6.5 jede Zeile)
    hd = frequency == "day" ? Vector{Bool}(_dep_trading(data, assets, dd)) : nothing
    X = zeros(nr, length(assets))
    for (j, a) in enumerate(assets)
        X[:, j] = _dep_check_prices(_num(data[a]), a, d)
    end
    # seit 1.6.7 (Lückenregel): aufgefüllte Tage (Attribut filled) zählen nicht als eigener Kurs
    fm = data isa SimLev.RFrame ? get(SimLev.attrs(data), "filled", nothing) : nothing
    if fm isa SimLev.RFrame && SimLev.nrow(fm) == nr
        for (j, a) in enumerate(assets)
            a in names(fm) || continue
            fv = fm[a]
            for i in 1:nr
                fv[i] === true && (X[i, j] = NaN)
            end
        end
    end
    Z = zeros(nr, length(conditions))
    for (j, cn) in enumerate(conditions)
        Z[:, j] = _num(data[cn])
    end
    d, dd, hd, X, Z, grenze
end

"""
    _dep_returns(data, assets, conditions = nothing, frequency = "week"; drop_flat = true)

Periodenrenditen (log) und verzögerte Zustandsvariablen (`.dep_returns`).
"""
function _dep_returns(data, assets, conditions = nothing, frequency = "week"; drop_flat::Bool = true)
    (_is_frame(data) && haskey(_as_frame(data), "date")) || chk_stop("c.m_dep_returns")
    data = _as_frame(data)
    assets = _as_names(assets)
    conditions = _as_names(conditions)
    miss = [c for c in unique(vcat(assets, conditions)) if !haskey(data, c)]
    isempty(miss) || error(chk_msg("m.dep_returns", join(miss, ", ")))
    d, dd, hd, X, Z, grenze = _dep_inputs(data, assets, conditions, frequency)
    # seit 1.6.7 im Kern (core/slc_ret.cpp, sl_ret_dep): Periodenenden, Fortschreiben (führende Lücken bleiben),
    # Log-Renditen, Zustand am Ende der Vorperiode, Zeilen ohne fehlende Rendite (bei "day" mit Bewegung)
    # seit 1.6.7 Lückenregel (Regel 1): keine Rendite über eine Periode ohne eigenen Kurs, mit Hinweis je Spalte
    rows, R, Zo, code, gap = SimLev.SLib.ret_dep(dd, findfirst(==(frequency), ("day", "week", "month")) - 1, hd, X, Z,
                                                 drop_flat; regel = 1, grenze = grenze)
    code == 1 && error("subscript out of bounds")      # Tabelle ohne Zeilen bei "week"/"month" (wie R)
    for (j, a) in enumerate(assets)
        gap[j] > 0 && SimLev.DataPrep.message(chk_msg("kal.luecke_rendite", a, gap[j]))
    end
    cols = Pair{String,Any}["date" => Vector{Date}(d[rows])]
    for (j, a) in enumerate(assets)
        push!(cols, a => R[:, j])
    end
    for (j, cn) in enumerate(conditions)
        push!(cols, cn => Zo[:, j])
    end
    RFrame(cols...; nrow = length(rows))
end

"""
    _kendall(x, y = nothing)

Kendalls Tau-b; für eine Matrix die Korrelationsmatrix (`.kendall`). Bei nicht
endlichen Werten wie `stats::cor(method = "kendall")`.
"""
function _kendall(x, y = nothing)
    if y === nothing && (x isa AbstractMatrix || x isa RFrame)
        A, nm = _as_matrix(x)
        if !all(isfinite, A)
            r = _cor_raw(x isa RFrame ? NamedMat(A; colnames = nm) : x; method = "kendall")
            return r
        end
        k = size(A, 2)
        M = zeros(k, k)
        for i in 1:k
            M[i, i] = 1.0
        end
        for i in 1:(k-1), j in (i+1):k
            M[i, j] = M[j, i] = SimLev.DependenceCore.kendall_tau_core(A[:, i], A[:, j])
        end
        return nm === nothing ? M : NamedMat(M; rownames = nm, colnames = nm)
    end
    xa = _num(x); ya = _num(y)
    (!all(isfinite, xa) || !all(isfinite, ya)) && return _cor1(xa, ya; method = "kendall")
    SimLev.DependenceCore.kendall_tau_core(xa, ya)
end

# ═════════════════════════════════════════════════════════════════════════════
# Copulas
# ═════════════════════════════════════════════════════════════════════════════

"""Log-Dichte einer Copula (Summe) der fünf alten Familien inkl. Rotationen (`.cop_ll`); seit 1.6.7 im Kern
(`sl_cop_loglik`): nicht endlich oder Parameter außerhalb des Bereichs -1e10."""
function _cop_ll(family::AbstractString, par, u, v)
    (split(family, "_"; limit = 2)[1] in ("gaussian", "t", "clayton", "gumbel", "frank") && _cop_name_ok(family)) ||
        error(chk_msg("m.cop_ll", family))
    c = _cop_code(family)
    return SimLev.SLib.cop_loglik(c[1], c[2], _cop_par2(par), _cop_vec(u), _cop_vec(v))
end

"Tail-Koeffizienten einer Copula (unten, oben) als benannter Vektor (`.cop_lambda`); seit 1.6.7 im Kern (`sl_cop_tail`)."
_cop_lambda(family::AbstractString, par) = RVector(_cop_tail(family, par); names = ["lower", "upper"])

function _finite_pairs(x, y)
    x = _num(x); y = _num(y)
    ok = isfinite.(x) .& isfinite.(y)
    x[ok], y[ok]
end

_len(x) = x === nothing ? 0 : x isa AbstractString ? 1 : x isa Union{AbstractVector,Tuple} ? length(x) : 1

"""
    copula_fit(x, y, families = nothing; criterion = ("aic", "bic"))

Copulas an zwei Reihen anpassen (Pseudo-ML auf Rängen, Auswahl per AIC oder BIC).

Passt mehrere bivariate Copula-Familien an zwei Reihen (z. B. Periodenrenditen zweier Anlagen) an und
vergleicht sie per AIC. Pseudo-Maximum-Likelihood auf Rängen (Genest, Ghoudi & Rivest 1995): Die Reihen werden
in Pseudo-Beobachtungen Rang / (n + 1) umgerechnet, die Ränder gehen also nicht ein. Familien: Gauß-, t-,
Clayton-, Gumbel- und Frank-Copula, seit 1.6.6 auch Joe-, Galambos- und Tawn-Copula. Clayton, Gumbel, Joe,
Galambos und Tawn erfassen asymmetrische Tails: Clayton die gemeinsamen Abstürze (unterer Tail), die übrigen
gemeinsame Anstiege; die um 180 Grad rotierten Varianten jeweils umgekehrt.
Bei negativer Abhängigkeit (z. B. Aktien und Anleihen in Deflationsphasen) werden die um 90/270 Grad rotierten
Varianten verwendet. Kendalls Tau wird intern in O(n log n) berechnet (gleiches Ergebnis wie
`stats::cor(method = "kendall")`).

# Argumente
- `x`, `y`: Numerische Vektoren gleicher Länge (z. B. Renditen; nur die Ränge zählen). Paare mit nicht
  endlichen Werten werden entfernt; mindestens 20 Paare nötig.
  Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
- `families`: Zeichenvektor der Familien: `"gaussian"`, `"t"`, `"frank"` sowie `"clayton"`, `"gumbel"`, `"joe"`,
  `"galambos"`, `"tawn1"`, `"tawn2"` (die letzten vier seit 1.6.6), diese jeweils optional mit Rotation `"_90"`,
  `"_180"` oder `"_270"` (z. B. `"clayton_180"`). Namen gelten wörtlich (`"joe"` ist nur die ungedrehte
  Joe-Copula). `nothing` (Standard) = Auswahl nach dem Vorzeichen von Kendalls Tau: bei Tau >= 0 `gaussian`, `t`,
  `clayton`, `gumbel`, `frank`, `joe`, `galambos`, `tawn1`, `tawn2`, `clayton_180`, `gumbel_180`, `joe_180`,
  `galambos_180`, `tawn1_180`, `tawn2_180`; sonst `gaussian`, `t`, `frank` und `clayton`, `gumbel`, `joe`,
  `galambos`, `tawn1`, `tawn2` je mit `_90` und `_270`. `"all"` (allein) ist dieselbe Liste. Bis 1.6.5 enthielt die
  Standardliste nur die ersten sieben Namen (ohne Joe, Galambos, Tawn); deren Zeilen sind unverändert. Rotationen
  gibt es nicht für die radialsymmetrischen Gauß-, t- und Frank-Copulas; andere Namen sind ein Fehler, ebenso eine
  konstante Reihe.
  Seit 1.6.4 nicht leer.
- `criterion`: Sortierung der Tabelle (seit 1.6.6): `"aic"` (Standard, wie bisher) oder `"bic"`. Die Spalten `aic`
  und `bic` stehen immer beide in der Tabelle.

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Familie, aufsteigend nach `criterion` sortiert (erste Zeile = beste Familie;
Gleichstand: die Reihenfolge von `families`): `family`, `par1` (Korrelation bei Gauß/t, sonst θ bzw. δ bei
Galambos), `par2` (Freiheitsgrade der t-Copula, höchstens 500; ψ bei `tawn1`/`tawn2`; sonst `NA`), `loglik`, `aic`,
`bic`, `lambda_lower`, `lambda_upper` (implizite Tail-Koeffizienten der Copula, Anteile 0 bis 1; für die um 90/270
Grad rotierten Familien 0). Attribute `tau` (Kendalls Tau) und `n` (Anzahl Paare).

# Details
Die t-Copula wird über die Profil-Likelihood in den Freiheitsgraden ν geschätzt, weil die Likelihood in ν sehr
flach ist: für jedes ν eines Rasters (ν = 2 + 2^k, k = -4, …, 12, und ν = ∞, der Grenzfall Gauß-Copula) das
Maximum in der Korrelation, danach eine eindimensionale Suche um den besten Rasterpunkt. Liegt das Maximum bei
ν > 500 (auch ν = ∞), steht in `par2` 500; seit 1.6.6 gelten `loglik`, `aic` und `bic` dann für die gezeigten
Parameter (ρ, 500) (bis 1.6.5 für das gefundene ν).
Die Gauß-Copula wird seit 1.6.5 wie die t-Copula über atanh ρ geschätzt (ohne die frühere Schranke |ρ| ≤ 0.995).
Die Log-Dichte der Frank-Copula rechnet seit 1.6.5 ohne Auslöschung (bis 1.6.4 blieb die Schätzung bei starker
positiver Abhängigkeit bei θ ≈ 37 stehen). Liegt der Parameter von Clayton, Gumbel oder Frank am Rand starker
Abhängigkeit des Suchbereichs (θ bis 60 bzw. ±60), gibt die Funktion einen Hinweis; Schätzung, Log-Likelihood und
AIC dieser Familie sind dann unzuverlässig. Andere Programme begrenzen die Parameter früher (VineCopula: Clayton
28, Gumbel 17, Frank ±35, Joe 30), weil ihre Formeln darüber überlaufen; SimLev rechnet Dichten und h-Funktionen im
Logarithmus und bleibt bis 60 stabil. Bei so starker Abhängigkeit sind die Reihen fast gleich (Clayton θ = 28
entspricht Kendalls τ ≈ 0,93, θ = 60 τ ≈ 0,97); liegt das Maximum der Likelihood über der Grenze eines anderen
Programms, bleibt dieses an seiner Grenze stehen, SimLev findet es. Ebenso seit 1.6.5 für Gauß und t bei nahezu
vollständiger Abhängigkeit
(1 - |ρ| ≤ 1e-12, z. B. ein Index gegen seinen eigenen Hebelindex): die Log-Likelihood wächst dort unbeschränkt, ihr
Wert hängt nur von der Rundung ab und gewinnt den AIC-Vergleich ohne Aussage.

Neue Familien seit 1.6.6 (Rechnung im gemeinsamen C++-Kern): Joe C = 1 - (ū^θ + v̄^θ - ū^θ v̄^θ)^(1/θ), ū = 1 - u, θ
≥ 1 (Joe 2014); Galambos C = u v exp((x^-δ + y^-δ)^(-1/δ)), x = -log u, y = -log v, δ > 0 (Galambos 1975); Tawn
(asymmetrisches logistisches Modell, Tawn 1988) C = exp(-(1 - ψ₁) x - (1 - ψ₂) y - ((ψ₁ x)^θ + (ψ₂ y)^θ)^(1/θ)), θ ≥
1, mit ψ₂ = 1 und ψ = ψ₁ ∈ [0, 1] bei `tawn1` (die erste Reihe nimmt nur zum Anteil ψ an gemeinsamen Extremen teil)
bzw. ψ₁ = 1, ψ = ψ₂ bei `tawn2`; ψ = 1 ist die Gumbel-Copula. Tail-Koeffizienten: Joe λ_U = 2 - 2^(1/θ), Galambos
2^(-1/δ), Tawn ψ + 1 - (ψ^θ + 1)^(1/θ). Schätzung: Joe in log(θ - 1) auf [log 1e-5, log 60] und Galambos in log δ
auf [log 0.01, log 60] mit Brent wie die übrigen Familien; Tawn mit einem projizierten BFGS in (log(θ - 1), ψ) auf
[log 1e-5, log 60] × [0.05, 1] (untere Grenze: darunter passt sich die Tawn-Copula an einzelne
Randbeobachtungen an) mit zwei Starts aus der Gumbel-Copula derselben Rotation (der bessere Endpunkt zählt; die
Gumbel-Lösung mit ψ = 1, wenn sie besser ist). Galambos und Gumbel liegen im AIC oft dicht beieinander (beide
Extremwert-Copulas). Der Randhinweis gilt auch für diese Familien. `tawn1`/`tawn2` entsprechen den Tawn-Typen 1/2
des R-Pakets VineCopula (am Paket geprüft, Familien 104/204); rvinecopulib und pyvinecopulib schätzen eine Tawn-Copula
mit drei Parametern.

Suchbereiche aller Parameter (seit 1.7.0 vollständig genannt): Gauß und t atanh ρ ∈ [-20, 20]; t ν ≥ 2 (Raster
und Suche wie oben, gezeigt höchstens 500); Clayton θ ∈ [1e-4, 60]; Gumbel und Joe θ - 1 ∈ [1e-5, 60]; Frank
θ ∈ [-60, 60]; Galambos δ ∈ [0.01, 60]; Tawn θ - 1 ∈ [1e-5, 60] und ψ ∈ [0.05, 1]. Seit 1.7.0 gibt es den
Randhinweis auch für den zweiten Parameter: ν der t-Copula an der Untergrenze 2 (das Maximum der Likelihood liegt
dann bei noch schwereren Rändern; Schätzung und AIC der t-Zeile sind dort unzuverlässig) und ψ der Tawn-Copula an
0.05 (die wahre Abhängigkeit ist dann schwächer, als die Untergrenze zulässt).
Die Tabelle vergleicht nur Familien; eine Unabhängigkeits-Zeile gibt es nicht, auch bei unabhängigen Reihen steht
oben eine (schwach abhängige) Familie. Ob überhaupt Abhängigkeit vorliegt, zeigt Kendalls Tau (Attribut `tau`) bzw.
der Unabhängigkeitstest in `copula_vine_fit()` (`independence`).

# Literatur
Genest, C., Ghoudi, K. & Rivest, L.-P. (1995), Biometrika 82(3); Joe, H. (2014), Dependence Modeling with
Copulas; Galambos, J. (1975), Journal of the American Statistical Association 70(351), 674–680; Tawn, J. A.
(1988), Biometrika 75(3), 397–415.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
z = randn(rng, 1000, 2) * [1 0.6; 0 0.8]
w = sqrt.(sum(randn(rng, 1000, 4) .^ 2; dims = 2)[:, 1] ./ 4)
println(copula_fit(z[:, 1] ./ w, z[:, 2] ./ w))
```
"""
function copula_fit(x, y, families_pos = nothing; families = families_pos, criterion = ("aic", "bic"))
    _e4_vec(x, "copula_fit", "x"); _e4_vec(y, "copula_fit", "y")   # seit 1.6.4
    families === nothing || (families = _e4_names(families, "copula_fit", "families"; no_date = false))
    lx, ly = _len(x), _len(y)
    lx != ly && chk_stop("m.copula_fit", lx, ly)
    x, y = _finite_pairs(x, y)
    n = length(x)
    n < 20 && chk_stop("c.m_copula_fit")
    # seit 1.6.6: Joe, Galambos, tawn1, tawn2 mit Rotationen; "all" allein =
    # Liste nach dem Vorzeichen von tau (wie nothing); criterion sortiert die Tabelle
    crit = _cop_criterion(criterion, "copula_fit")
    families === nothing || (families = _as_names(families))
    alle = families !== nothing && families == ["all"]
    if families !== nothing && !alle
        "all" in families && chk_stop("co1.copula_fit_all")
        bad = [f for f in families if !_cop_name_ok(f)]
        isempty(bad) || error(chk_msg("co1.copula_fit_familie", join(["'$b'" for b in bad], ", ")))
    end
    u = _pobs(x); v = _pobs(y)
    tau = _kendall(x, y)
    isfinite(tau) || chk_stop("c.m_copula_fit_3")
    (families === nothing || alle) && (families = _cop_default(tau))
    # seit 1.6.7 alle Familien im Kern (core/slc_cop.cpp, sl_cop_fit); Güte an den gezeigten Parametern (t mit nu > 500:
    # Zeile an (rho, 500), seit 1.6.6); Randhinweis aus Bit 0 von edge
    fam_c = String[]; p1 = Float64[]; p2 = Float64[]; llk = Float64[]; aic = Float64[]; bic = Float64[]
    ll_ = Float64[]; lu_ = Float64[]
    for fam in families
        base = split(fam, "_"; limit = 2)[1]
        r = _cop_fit_core(fam, u, v, 1)
        Int(r[7]) & 1 != 0 &&
            message(SimLev.chk_msg("c.cop_rand", "copula_fit", fam, SimLev.RFmt.format(r[1]; digits = 6)))
        Int(r[7]) & 2 != 0 &&                                          # seit 1.6.7 zweiter Parameter am Rand
            message(SimLev.chk_msg("c.cop_rand2", "copula_fit", fam, SimLev.RFmt.format(r[2]; digits = 6),
                                   base == "t" ? "2" : "0.05"))
        push!(fam_c, fam); push!(p1, r[1]); push!(p2, base in ("t", "tawn1", "tawn2") ? r[2] : _NA)
        push!(llk, -r[3]); push!(aic, r[5]); push!(bic, r[6]); push!(ll_, r[9]); push!(lu_, r[10])
    end
    o = _order(crit == "aic" ? aic : bic)
    out = RFrame("family" => fam_c[o], "par1" => p1[o], "par2" => p2[o], "loglik" => llk[o], "aic" => aic[o],
                 "bic" => bic[o], "lambda_lower" => ll_[o], "lambda_upper" => lu_[o])
    SimLev.attrs(out)["tau"] = tau
    SimLev.attrs(out)["n"] = n
    out
end

# ── Familien im Kern (seit 1.6.6; core/slc_cop.h), wie in R/dependence.R ──
const _COP_FAM = Dict("independence" => 0, "gaussian" => 1, "t" => 2, "clayton" => 3, "gumbel" => 4, "frank" => 5,
                      "joe" => 6, "galambos" => 7, "tawn1" => 8, "tawn2" => 9)

"Name \"<familie>[_<rotation>]\" -> (Nummer, Rotation) (Name vorher geprüft)."
function _cop_code(fam::AbstractString)
    sp = split(fam, "_"; limit = 2)
    return _COP_FAM[String(sp[1])], length(sp) == 2 ? parse(Int, sp[2]) : 0
end

function _cop_name_ok(f::AbstractString)
    sp = split(f, "_"; limit = 2)
    base = String(sp[1]); rot = length(sp) == 2 ? String(sp[2]) : ""
    return haskey(_COP_FAM, base) && base != "independence" && rot in ("", "90", "180", "270") &&
           !(base in ("gaussian", "t", "frank") && rot != "")
end

"Standardliste nach dem Vorzeichen von tau (seit 1.6.6 mit Joe, Galambos, tawn1, tawn2; Vorzeichen seit 1.6.7 im
Kern, op 58 Art 1)."
_cop_default(tau) = _dep_rv(1, [tau], [0, 0], 1)[1] == 1 ?
    ["gaussian", "t", "clayton", "gumbel", "frank", "joe", "galambos", "tawn1", "tawn2",
     "clayton_180", "gumbel_180", "joe_180", "galambos_180", "tawn1_180", "tawn2_180"] :
    ["gaussian", "t", "frank", "clayton_90", "clayton_270", "gumbel_90", "gumbel_270", "joe_90", "joe_270",
     "galambos_90", "galambos_270", "tawn1_90", "tawn1_270", "tawn2_90", "tawn2_270"]

"Auswahlkriterium \"aic\" (Standard) oder \"bic\"."
function _cop_criterion(criterion, fn)
    (criterion isa Union{Tuple,AbstractVector} && collect(criterion) == ["aic", "bic"]) && return "aic"
    return String(chk_choice(criterion, fn, "criterion", ["aic", "bic"]))
end

function _cop_par2(par)
    p = zeros(Float64, 2)
    for (i, z) in enumerate(par)
        i <= 2 && !isnan(Float64(z)) && (p[i] = Float64(z))
    end
    return p
end
"Kern-Auswertung (what: 0 Log-Dichte, 1 h1(u | v), 2 h2(v | u), 3 h1⁻¹, 4 h2⁻¹, 5 Verteilung) wie .cop_eval in R."
_cop_vec(x) = x isa Number ? [Float64(x)] : Float64.(vec(collect(x)))
function _cop_eval(family, par, u, v, what)
    c = _cop_code(family)
    return first(SimLev.SLib.cop_eval(c[1], c[2], _cop_par2(par), _cop_vec(u), _cop_vec(v), what))
end
_cop_tau(family, par) = (c = _cop_code(family); SimLev.SLib.cop_tau(c[1], c[2], _cop_par2(par)))
function _cop_tau_par(family, tau, par2 = 0.0)
    c = _cop_code(family)
    return SimLev.SLib.cop_tau_par(c[1], c[2], tau, _cop_par2([0.0, par2]))
end
_cop_tail(family, par) = (c = _cop_code(family); SimLev.SLib.cop_tail(c[1], c[2], _cop_par2(par)))
"Anpassung im Kern: 8 Felder (par1, par2, nll, k, aic, bic, edge, flag) und Tail unten, oben."
# opt: Schalter SL_COP_FIT_* (core/slc_cop.h; 1 = Güte an den gezeigten Parametern, wie copula_fit)
_cop_fit_core(family, u, v, opt = 0) =
    (c = _cop_code(family); SimLev.SLib.cop_fit(c[1], c[2], _cop_vec(u), _cop_vec(v); opt = opt))
_cop_indep_test(n, tau) = collect(SimLev.SLib.cop_indep_test(n, tau))
"Auswahl im Kern (sl_cop_select): `[Matrix je Kandidat (par1, par2, nll, k, aic, bic, edge, flag), best 1-basiert]`."
function _cop_select(families, u, v, criterion = "aic")
    cd = [_cop_code(f) for f in families]
    m, b = SimLev.SLib.cop_select([c[1] for c in cd], [c[2] for c in cd], criterion == "aic" ? 0 : 1, _cop_vec(u),
                                  _cop_vec(v))
    return Any[m, b]
end

_isnumvec(q) = (q isa Real && !(q isa Bool)) || (q isa AbstractVector && all(v -> v isa Real && !(v isa Bool), q)) ||
               (q isa Tuple && all(v -> v isa Real && !(v isa Bool), q))

"""
    tail_dependence(x, y, q = [0.01, 0.025, 0.05, 0.10, 0.20])

Empirische Tail-Abhängigkeit und Exceedance-Korrelationen.

Misst für zwei Reihen (z. B. Periodenrenditen), wie oft extreme Werte gemeinsam auftreten, ohne ein
Copula-Modell anzunehmen: λ_L(q) = #{R_i ≤ q (n + 1), S_i ≤ q (n + 1)} / k und λ_U(q) = #{n + 1 - R_i ≤
q (n + 1), n + 1 - S_i ≤ q (n + 1)} / k mit den Rängen R_i, S_i (Mittel bei Bindungen; seit 1.6.5 beide
Ränder spiegelbildlich, bis 1.6.4 oben u_i > 1 - q mit u_i = R_i / (n + 1)) und der Zahl der Ränge im Rand
k = floor(q (n + 1)). Seit 1.7.0 ist der Teiler k (bis 1.6.6 n q): Bei vollständiger Abhängigkeit (y = x) ergibt
sich genau 1, und Werte verschieden langer Reihen oder Regime sind vergleichbar; bei q (n + 1) < 1 (kein Rang im
Rand) sind beide NA (bis 1.6.6 0). Unter Unabhängigkeit ist λ(q) ≈ q, bei
Gauß-Abhängigkeit fällt es für q → 0 gegen 0, bei echter Tail-Abhängigkeit bleibt es positiv. Die
Exceedance-Korrelation (Longin & Solnik 2001) ist die Pearson-Korrelation der Beobachtungen, in denen beide
Reihen höchstens auf ihrem empirischen q-Quantil (bzw. mindestens auf ihrem (1 - q)-Quantil) liegen.

# Argumente
- `x`, `y`: Numerische Vektoren gleicher Länge (z. B. Periodenrenditen). Paare mit nicht endlichen Werten
  werden entfernt.
  Seit 1.6.4 nur Zahlenvektoren (keine Matrix, Liste, Wahrheitswerte, Faktor oder Text).
- `q`: Numerischer Vektor von Tail-Wahrscheinlichkeiten als Anteil echt zwischen 0 und 1 (0.05 = die unteren
  bzw. oberen 5 % der Beobachtungen).

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Wert von `q`: `q`, `lower`, `upper` (λ_L(q), λ_U(q)),
`exceed_lower`, `exceed_upper` (Exceedance-Korrelationen; `NA` bei weniger als 8 gemeinsamen Überschreitungen
oder Streuung 0), `n_lower`, `n_upper` (Anzahl der Paare, die gemeinsam im unteren bzw. oberen Tail liegen).

# Literatur
Longin, F. & Solnik, B. (2001), Journal of Finance 56(2).

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1); z = randn(rng, 2000)
println(tail_dependence(z .+ randn(rng, 2000), z .+ randn(rng, 2000), [0.05, 0.10]))
```
"""
function tail_dependence(x, y, q_pos = [0.01, 0.025, 0.05, 0.10, 0.20]; q = q_pos)
    _e4_vec(x, "tail_dependence", "x"); _e4_vec(y, "tail_dependence", "y")   # seit 1.6.4
    lx, ly = _len(x), _len(y)
    lx != ly && chk_stop("m.tail_dependence", lx, ly)
    chk_nofactor(q, "tail_dependence", "q")
    qv = q isa AbstractVector || q isa Tuple ? collect(q) : [q]
    if q isa AbstractMatrix || !_isnumvec(q) || isempty(qv) || any(v -> !isfinite(Float64(v)) || v <= 0 || v >= 1, qv)
        chk_stop("c.m_tail_dependence")   # seit 1.6.4 ohne Wert
    end
    qa = Float64.(qv)
    # seit 1.6.7 im Kern (core/slc_dep.cpp, sl_dep_tail: endliche Paare, Ränge, alle q in einem Aufruf)
    tb, _, code = SimLev.SLib.dep_tail(_num(x), _num(y), nothing, nothing, 0.0, qa; regel = 1)   # seit 1.6.7 Teiler k
    code == 1 && chk_stop("c.m_tail_dependence_2")
    _tail_frame(tb, qa)
end

# Tabelle von tail_dependence aus den Kernwerten tb (Zeile je q: lower, upper, exceed_lower, exceed_upper, n_lower,
# n_upper; auch für dependence_analysis)
_tail_frame(tb::AbstractMatrix, qa::Vector{Float64}) =
    RFrame("q" => qa, "lower" => tb[:, 1], "upper" => tb[:, 2], "exceed_lower" => tb[:, 3], "exceed_upper" => tb[:, 4],
           "n_lower" => Int.(tb[:, 5]), "n_upper" => Int.(tb[:, 6]))

# Kern von tail_dependence für ein p auf endlichen Paaren (seit 1.6.4; R `.tail_dep_core`): je Reihe ein
# Quantilaufruf für p und 1 - p (dieselben Ordnungsstatistiken; die Quantile gehen nur in Vergleiche ein).
# Ergebnis (lower, upper, exceed_lower, exceed_upper, n_lower, n_upper).
# Seit 1.6.7 Hülle auf sl_dep_tail mit gegebenen Rängen.
function _tail_dep_core(x, y, u, v, n, p::Float64)
    tb, _, _ = SimLev.SLib.dep_tail(_num(x), _num(y), _num(u), _num(v), Float64(n), [p]; regel = 1)
    return (tb[1], tb[2], tb[3], tb[4], Int(tb[5]), Int(tb[6]))
end

# tail_dependence(x, y, q)[lower, upper, exceed_lower] für ein mit chk_num1 geprüftes q in Schleifen
# (dependence_validate, dependence_analysis): gleiche Filterung und Meldung ohne RFrame (seit 1.6.4; R
# `.tail_dep_fun`); ein q, das dort nicht als Zahl in (0, 1) durchgeht, läuft wie bisher über tail_dependence.
function _tail_dep_fun(q)
    if !(q isa Real) || q isa Bool || !(isfinite(Float64(q)) && 0 < q < 1)
        return (x, y) -> (td = tail_dependence(x, y, q); (td["lower"][1], td["upper"][1], td["exceed_lower"][1]))
    end
    pa = [Float64(q)]
    return function (x, y)
        tb, _, code = SimLev.SLib.dep_tail(_num(x), _num(y), nothing, nothing, 0.0, pa; regel = 1)
        code == 1 && chk_stop("c.m_tail_dependence_2")
        (tb[1], tb[2], tb[3])
    end
end

# ═════════════════════════════════════════════════════════════════════════════
# DCC
# ═════════════════════════════════════════════════════════════════════════════

"""
    dependence_dcc(R)

DCC(1,1)-Modell (Engle 2002).

Schätzt zeitvariable Korrelationen zwischen mehreren Renditereihen. Zweistufige Schätzung: univariate
GARCH(1,1) mit Konstante je Reihe (wie im Bootstrap: Maximum Likelihood unter Normalverteilung mit der
C-Bibliothek von SimLev, notfalls Momentschätzer), danach die Korrelationsdynamik der standardisierten
Residuen z_t: Q_t = (1 - a - b) Q̄ + a z_(t-1) z_(t-1)' + b Q_(t-1) mit Q_1 = Q̄ (Stichproben-Korrelation der
z_t) und a, b > 0, a + b < 0.999, per Quasi-Maximum-Likelihood (BFGS mit analytischem Gradienten, ganz in der
C-Bibliothek von SimLev). Die bedingte Korrelation ist R_t = diag(Q_t)^(-1/2) Q_t diag(Q_t)^(-1/2). Die Schätzung
ist deterministisch: Den früheren zufälligen Rückfall der GARCH-Stufe (gosolnp mit Startwert aus der Uhrzeit)
gibt es nicht mehr; die GARCH-Stufe meldet `method = "ml"` statt `"rugarch"`/`"optim"` (seit 1.0.0).

Seit 1.7.0 mit Startraster: Die Likelihood hat oft mehrere lokale Maxima. Nach der Schätzung vom bisherigen Start
(a = 0.03, a + b = 0.98) wird sie auf einem Raster (a in 0.01, 0.03, 0.05, 0.1, 0.2, 0.3; b in 0.5, 0.7, 0.8, 0.9,
0.95, 0.97; a + b < 0.999) ausgewertet; ist ein Rasterpunkt besser, folgt eine zweite Schätzung von dort und das
bessere Ergebnis zählt (sonst bleibt die Schätzung unverändert). Dazu der Vergleich mit konstanter Korrelation
(a = b = 0, R_t = Q̄): Likelihood-Quotient LR = 2 (l - l_0) und p-Wert P(chi²_2 > LR) = exp(-LR/2). Der p-Wert ist
eine Näherung: Unter a = 0 ist b nicht bestimmt. Bei a nahe 0 (Korrelation praktisch konstant) hängt die
Likelihood kaum von b ab; b streut dann stark und ist nicht zu deuten.

# Argumente
- `R`: Numerische Renditematrix oder Tabelle (RFrame) (Zeilen = Zeit, Spalten = Reihen; mindestens zwei
  Spalten und 100 Zeilen, keine fehlenden Werte). Die Einheit ist frei (z. B. Log-Renditen als Anteil); die
  Korrelationen hängen nicht davon ab. Spaltennamen werden übernommen (sonst `V1`, `V2`, ...). Konstante oder
  (nahezu) perfekt korrelierte Reihen (singuläre Korrelationsmatrix der standardisierten Residuen, kleinster
  Eigenwert unter 1e-8) sind ein Fehler. Grenze der Einheit: eine Reihe mit Varianz unter 1e-16 (Streuung unter
  1e-8, z. B. Renditen mal 1e-8) gilt als konstant; die geschätzten DCC-Parameter hängen in den letzten Stellen
  (etwa ab der 7.) von der Einheit ab.
  Seit 1.6.4 geprüft: nur Zahlen, alle endlich.

# Rückgabe
Liste mit `a`, `b` (DCC-Parameter), `loglik` (Korrelationsteil der Quasi-Log-Likelihood), seit 1.7.0
`loglik_const` (derselbe Teil bei konstanter Korrelation, a = b = 0), `lr_stat` (2 (loglik - loglik_const),
mindestens 0) und `p_value` (Näherung exp(-lr_stat/2); klein: die Korrelation schwankt), `correlation`
(Matrix Zeit x Paare der bedingten Korrelationen R_t; Spaltennamen wie `pairs`), `pairs` (Paarnamen `"A ~
B"`), `garch` (Tabelle (RFrame) je Reihe: `series`, `alpha`, `beta`, `method` = Schätzweg der GARCH-Stufe:
`"ml"`, `"momente"` oder `"konstant"`), `z` (Matrix der standardisierten Residuen) und `Qbar`.

# Literatur
Engle, R. (2002), Journal of Business & Economic Statistics 20(3), 339-350.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
a = 0.01 .* randn(rng, 500); b = 0.5 .* a .+ sqrt(0.75) .* 0.01 .* randn(rng, 500)
fit = dependence_dcc([a b])
println(fit["a"], " ", fit["b"])
```
"""
function dependence_dcc(R)
    # seit 1.6.4: nur Zahlen (Matrix oder Tabelle mit Zahlenspalten), endlich (Doku: keine fehlenden Werte)
    if R isa RFrame
        for k in names(R)
            _e4_numcol(R, k, "dependence_dcc")
        end
    elseif !(R isa NamedMat || (R isa AbstractMatrix && all(_e4_numscalar, R)))
        chk_stop("e4.matrix", "dependence_dcc")
    end
    Rm, nm = _as_matrix(R)
    all(isfinite, Rm) || chk_stop("e3.werte", "dependence_dcc", "R")
    (size(Rm, 2) < 2 || size(Rm, 1) < 100) && chk_stop("c.m_dependence_dcc")
    nm === nothing && (nm = ["V$j" for j in 1:size(Rm, 2)])
    g = [SimLev.Bootstrap._fit_garch11(Rm[:, j]; quiet = true) for j in 1:size(Rm, 2)]
    Z = reduce(hcat, [_fvec_r(_el(gi, "z")) for gi in g])
    # seit 1.6.7 ab den Residuen im Kern (core/slc_dep.cpp, sl_dep_dcc): Streuung 0, Qbar, kleinster Eigenwert,
    # Schätzung (deterministisch) und Filter; seit 1.6.7 mit Startraster und Vergleich mit konstanter Korrelation
    # (Regeln 1 und 2 von sl_dep_dcc)
    Qb, a, b, oval, Rt, code, fz, ij, te = SimLev.SLib.dep_dcc(Matrix{Float64}(Z); regel = 3)
    code == 1 && error(chk_msg("c.m_dependence_dcc_2", join(["'$(nm[j])'" for j in eachindex(fz) if fz[j]], ", ")))
    code == 2 && error(chk_msg("c.m_dependence_dcc_4", nm[ij[1]], nm[ij[2]], _sprintf("%.6f", Qb[ij[1], ij[2]])))
    code == 3 && chk_stop("c.m_dependence_dcc_3")
    fl = Dict("R" => Rt)
    pn = ["$(nm[i]) ~ $(nm[j])" for (i, j) in _combn2(length(nm))]
    C = NamedMat(fl["R"]; colnames = pn)
    garch = RFrame("series" => nm, "alpha" => Float64[_el(gi, "alpha") for gi in g],
                   "beta" => Float64[_el(gi, "beta") for gi in g], "method" => String[string(_el(gi, "method")) for gi in g])
    RList("a" => a, "b" => b, "loglik" => -oval, "loglik_const" => te[1], "lr_stat" => te[2], "p_value" => te[3],
          "correlation" => C, "pairs" => pn, "garch" => garch, "z" => Z, "Qbar" => Qb)
end

# ═════════════════════════════════════════════════════════════════════════════
# Bedingte Analyse
# ═════════════════════════════════════════════════════════════════════════════

"""
    _dep_regimes(cv, breaks = nothing, n_regimes = 3) -> (code, labels, breaks)

Regime aus einer Zustandsvariable (`.dep_regimes`): Kategorien-Codes (1..; 0 = NA),
Beschriftungen und Grenzen.
"""
function _dep_regimes(cv, breaks = nothing, n_regimes = 3)
    cv = _fvec_r(cv)
    if breaks === nothing
        # seit 1.6.7 im Kern (core/slc_dep.cpp, sl_dep_regime_breaks)
        breaks = vcat([-Inf], SimLev.SLib.dep_regime_breaks(cv, Int(n_regimes)), [Inf])
    else
        breaks = _fvec(breaks)
    end
    # seit 1.6.5: so viele gültige Stellen (3 bis 15), dass die Grenzen verschieden lauten (R .dep_regimes)
    fb = Float64[v for v in breaks if isfinite(v)]
    dg = 3
    while dg < 15 && length(unique([_signif_str(v, dg) for v in fb])) < length(fb)
        dg += 1
    end
    lab = String[]
    for i in 1:(length(breaks)-1)
        a, b = breaks[i], breaks[i+1]
        if !isfinite(a)
            push!(lab, "< $(_signif_str(b, dg))")
        elseif !isfinite(b)
            push!(lab, ">= $(_signif_str(a, dg))")
        else
            push!(lab, "$(_signif_str(a, dg)) bis $(_signif_str(b, dg))")
        end
    end
    length(unique(breaks)) < length(breaks) && error("'breaks' are not unique")
    # Einteilung wie cut(cv, breaks, right = FALSE) im Kern (seit 1.6.7, op 58 Art 2; Code 0 = NA)
    code = Int[Int(c) for c in _dep_rv(2, vcat(cv, breaks), [length(cv), length(breaks), 0, 0], length(cv))]
    code, lab, breaks
end

"""
    _dep_reg_cor(X, reg, nlev, pairs; rank = false)

Korrelationen je Regime (Codes `reg` = 1..nlev) für alle Paare → Matrix Paare × Regime.
"""
function _dep_reg_cor(X, reg, nlev::Integer, pairs; rank::Bool = false)
    pi, pj = _pairs_cols(pairs)                               # seit 1.6.7 Hülle auf sl_dep_regime_cor
    SimLev.SLib.dep_regime_cor(Matrix{Float64}(_fmat_r(X)), _i32(reg), Int(nlev), pi, pj, rank)
end

"`do.call(rbind, <Liste von RFrames>)` (gleiche Spalten)."
function _rbind(dfs; rownames = nothing)
    isempty(dfs) && return nothing
    nms = names(dfs[1])
    cols = Pair{String,Any}[]
    for k in nms
        push!(cols, k => reduce(vcat, [collect(df[k]) for df in dfs]))
    end
    RFrame(cols...; rownames = rownames, nrow = sum(SimLev.nrow, dfs))
end

function _rbind_named(dfs, nms)
    rn = String[]
    for (nm, df) in zip(nms, dfs)
        if SimLev.nrow(df) == 1
            push!(rn, nm)
        else
            append!(rn, ["$nm.$k" for k in 1:SimLev.nrow(df)])
        end
    end
    _rbind(dfs; rownames = rn)
end


"""
    dependence_analysis(data, assets; conditions = nothing, frequency = "week",
                        quantiles = [0.05, 0.10], breaks = nothing, n_regimes = 3,
                        window = nothing, dcc = true, copulas = true, B = 499,
                        block = nothing, tail_q = 0.10, seed = nothing)

Abhängigkeitsanalyse mit Tail-Risiko und Drittvariablen.

Untersucht die Abhängigkeit zwischen Anlagen (Kursreihen) über die reine Korrelation hinaus:
Rangkorrelationen, empirische Tail-Abhängigkeit, Exceedance-Korrelationen, die am besten passende Copula je
Paar, rollierende Korrelation und DCC. Mit `conditions` wird zusätzlich gefragt, wie sich die Abhängigkeit mit
dem Zustand von Drittvariablen ändert - etwa die Aktien-Anleihen-Korrelation bei hoher gegenüber niedriger
Inflation oder bei steigenden gegenüber fallenden Zinsen. Unterschiede zwischen Regimen werden mit einem
stationären Block-Bootstrap abgesichert (Standardtests unterschätzen bei autokorrelierten Reihen die
Unsicherheit).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Klasse Date oder in Date umwandelbar), Kursspalten (Kursniveaus,
  keine Renditen) und Zustandsspalten (z. B. mit `series_align()` und `series_align_macro()` vorbereitet).
- `assets`: Zeichenvektor der Kursspalten (mindestens zwei).
  Seit 1.6.4 ohne doppelte Namen und ohne 'date'.
- `conditions`: Zeichenvektor der Zustandsspalten (Drittvariablen, in ihrer eigenen Einheit); gehen um eine
  Periode verzögert ein. `nothing` (Standard) = keine bedingte Analyse.
  Seit 1.6.4 ohne doppelte Namen und keine Spalte aus assets.
- `frequency`: Renditefrequenz: `"week"` (Standard; ISO-Woche, vermeidet Effekte unterschiedlicher
  Handelszeiten), `"day"` oder `"month"`.
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `quantiles`: Numerischer Vektor von Tail-Wahrscheinlichkeiten als Anteil (Standard `[0.05, 0.10]`) für die
  Tail-Kennzahlen über die ganze Stichprobe (siehe `tail_dependence()`).
  Seit 1.6.4 echt zwischen 0 und 1, ohne doppelte Werte.
- `breaks`: Optional benannte Liste von Grenzen je Zustandsvariable in deren Einheit, z. B. `(inflation =
  [-Inf, 2, 4, Inf],)`; Intervalle links geschlossen, rechts offen. `nothing` (Standard) bzw. fehlender
  Eintrag = `n_regimes` gleich besetzte Quantilsgruppen.
  Seit 1.6.4 nur Namen aus conditions, Grenzen streng steigend ohne NA.
- `n_regimes`: Anzahl Regime ohne `breaks` (ganze Zahl, Standard 3: niedrig, mittel, hoch). Fallen
  Quantilsgrenzen zusammen oder bliebe eine Quantilsgruppe leer (diskrete Zustände wie 1/2 aus
  `regime_states()`), entstehen weniger Regime. Leere Regime aus vorgegebenen `breaks` erscheinen mit `n = 0`
  und `NA`-Kennzahlen.
- `window`: Fenster der rollierenden Pearson-Korrelation in Perioden der gewählten Frequenz. `nothing`
  (Standard) = Anzahl Perioden je Jahr (aus den Daten ermittelt, mindestens 10).
  Seit 1.6.4 eine ganze Zahl ≥ 1.
- `dcc`: Logisch: DCC(1,1) mit `dependence_dcc()` schätzen (nur bei mindestens 100 Perioden; Fehler werden als
  Meldung ausgegeben).
- `copulas`: Logisch: Copula-Fits mit `copula_fit()` je Paar (und je Regime ab 40 Perioden). Die Anpassungen
  bestimmen die Laufzeit: sie wachsen mit Paaren mal Regimen (20 Anlagen = 190 Paare; in einer Messung mit 1043
  Wochen rund 93 % der Rechenzeit); `copulas = false` spart sie.
- `B`: Anzahl Bootstrap-Wiederholungen für die Regime-Vergleiche (ganze Zahl, Standard 499; 0 = aus).
  Seit 1.6.4 höchstens 10^8.
- `block`: Mittlere Blocklänge des stationären Bootstraps in Perioden. `nothing` (Standard) =
  Politis-White-Schätzung auf dem Produkt der standardisierten Renditen (Maximum über die Paare, begrenzt auf
  2 bis n / 10).
  Seit 1.6.4 eine Zahl ≥ 1.
- `tail_q`: Tail-Wahrscheinlichkeit als Anteil (Standard 0.10) für die Tail-Kennzahlen je Regime.
- `seed`: Startwert für den Bootstrap. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
  reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern
  dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevDependence`, eine Liste mit

- returns: Tabelle (RFrame) mit `date` (Periodenende), den Log-Renditen der Anlagen (Anteile je Periode) und
  den verzögerten Zustandsvariablen.
- correlation: Liste der Matrizen `pearson`, `spearman`, `kendall`.
- pairs: Tabelle (RFrame) je Paar: `pair`, `pearson`, `spearman`, `kendall`, je Wert von `quantiles`
  `lambda_lower_`q und `lambda_upper_`q (z. B. `lambda_lower_0.05`); mit `copulas = true` zusätzlich `copula`
  (beste Familie nach AIC), `copula_lambda_lower`, `copula_lambda_upper`, `t_rho`, `t_nu` (Parameter der
  t-Copula).
- tail: Ergebnis von `tail_dependence()` je Paar (Spalte `pair`) und Quantil.
- copulas: Benannte Liste der `copula_fit()`-Tabellen je Paar oder `nothing`.
- rolling: Tabelle (RFrame) mit `date` und der rollierenden Korrelation je Paar (`nothing`, wenn die Historie
  nicht länger als `window` ist).
- dcc: Ergebnis von `dependence_dcc()` oder `nothing`.
- conditional: Liste je Zustandsvariable: Tabelle (RFrame) je Paar und Regime mit `n`, `vol_1`, `vol_2`
  (annualisierte Volatilität der Log-Renditen als Anteil), `pearson`, `spearman`, `kendall`, `lambda_lower`,
  `lambda_upper`, `exceed_lower` (bei `tail_q`), `t_rho`, `t_nu`, `copula`, `copula_lambda_lower` und mit
  Bootstrap `pearson_lo`, `pearson_hi` (90-%-Intervall).
- regimes: Liste je Zustandsvariable: `regime`, `n`, `mean_state` (mittlerer Zustand im Regime).
- differences: Tabelle (RFrame) (oder `nothing`): oberstes minus unterstes Regime je Paar und
  Zustandsvariable, `diff_pearson`, `diff_spearman` mit 95-%-Bootstrap-Intervall (`lo_`, `hi_`;
  Perzentil-Intervall, eine Näherung, die die wahre Differenz etwas häufiger als in 5 % der Fälle verfehlt),
  zweiseitigem p-Wert (`p_`) und seit 1.7.0 `n_boot` (Zahl der gültigen Wiederholungen: in einer Ziehung kann ein
  Regime weniger als 10 Perioden haben, dann zählt sie nicht). Seit 1.7.0 ist p = min(1, 2 (m + 1) / (n_boot + 1))
  mit m der kleineren der Zahlen der Wiederholungen mit Differenz ≤ 0 bzw. ≥ 0 (nie 0; kleinster Wert
  2 / (n_boot + 1)); bis 1.6.6 ohne den Zuschlag 1. Sind weniger als die Hälfte der B Wiederholungen gültig oder
  fehlt der Schätzwert, sind Intervall und p-Wert NA (ersteres mit Warnung).

sowie `assets`, `conditions`, `frequency`, `ppy` (Perioden je Jahr, aus den Daten), `window`, `block`, `B`,
`tail_q`. Methoden `print` und `plot`.

# Details
Renditen: Die Zeilen werden nach `date` sortiert (mit Hinweis, falls nötig; fehlende oder doppelte Daten sind
ein Fehler, ebenso Kurse <= 0 oder nicht endliche Kurse). Die Kurse werden je Anlage mit dem letzten Wert
fortgeschrieben (führende Lücken bleiben leer), auf die letzte vorhandene Zeile jeder Periode reduziert
(`"week"`: ISO-Woche, `"month"`: Kalendermonat, `"day"`: jede Zeile) und in Log-Renditen log(P_t / P_t-1)
(Anteile, keine Prozent) umgerechnet. Zeilen mit fehlenden Renditen entfallen; bei `"day"` auch Zeilen, in
denen alle Anlagen die Rendite 0 haben (z. B. Feiertage). Zustandsvariablen werden ebenfalls fortgeschrieben
und gehen mit ihrem Wert am Ende der Vorperiode ein.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1500
d = RFrame("date" => Date(2010, 1, 1) .+ Day.(0:n-1))
infl = 2 .+ cumsum(0.05 .* randn(rng, n))
e1 = randn(rng, n); e2 = randn(rng, n)
rho = ifelse.(infl .> 2, 0.5, -0.3)
d["stocks"] = 100 .* exp.(cumsum(0.01 .* e1))
d["bonds"] = 100 .* exp.(cumsum(0.005 .* (rho .* e1 .+ sqrt.(1 .- rho .^ 2) .* e2)))
d["inflation"] = infl
da = dependence_analysis(d, ["stocks", "bonds"]; conditions = "inflation", B = 19, seed = 1)
println(da["correlation"])
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Reihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs oder
Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab. Fenster der rollierenden Korrelation, in denen eine der
beiden Reihen ohne Schwankung ist, ergeben NA mit einem Hinweis (bis 1.6.6 0).
"""
function dependence_analysis(data, assets; conditions = nothing, frequency = ("week", "day", "month"),
                             quantiles = [0.05, 0.10], breaks = nothing, n_regimes = 3, window = nothing,
                             dcc = true, copulas = true, B = 499, block = nothing, tail_q = 0.10,
                             seed = nothing)
    frequency = _match_arg(frequency, ("week", "day", "month"); fn = "dependence_analysis", arg = "frequency")
    fn = "dependence_analysis"                                 # seit 1.6.4 vor der Rechnung
    assets = _e4_names(assets, fn, "assets")
    length(assets) < 2 && error(chk_msg("m.dependence_analysis"))
    conditions = _e4_names(conditions, fn, "conditions"; null_ok = true)
    _e4_disjoint(assets, conditions, fn, "assets", "conditions")
    _e4_data(data, conditions === nothing ? assets : vcat(assets, conditions), fn)
    data = SimLev.as_rframe(data)
    quantiles = _e4_probs(quantiles, fn, "quantiles")
    _e4_breaks(breaks, conditions, fn)
    n_regimes = _e4_count(n_regimes, fn, "n_regimes")
    window = _e4_count(window, fn, "window"; null_ok = true)
    dcc = chk_bool1(dcc, fn, "dcc")::Bool
    copulas = chk_bool1(copulas, fn, "copulas")::Bool
    B = _e4_count(B, fn, "B"; lo = 0)
    block = chk_num1(block, fn, "block"; lo = 1, null_ok = true)
    tail_q = chk_num1(tail_q, fn, "tail_q"; lo = 0, hi = 1, lo_open = true, hi_open = true)
    SimLev.nrow(data) < 2 && error(chk_msg("m.dependence_analysis_2"))   # wie R (0 oder 1 Zeile)
    rd = _dep_returns(data, assets, conditions, frequency)
    X = reduce(hcat, [_fvec_r(rd[a]) for a in assets])
    n = size(X, 1)
    n < 30 && error(chk_msg("m.dependence_analysis_3", n))
    SimLev.flach_stop(fn, X, assets)            # seit 1.6.7: Reihe ohne Schwankung -> Abbruch mit Spaltennamen
    quantiles = _fvec(quantiles)
    # seit 1.6.7 im Kern (core/slc_dep.cpp, sl_dep_basis): ppy (sl_kal_ppy, (n - 1) / Spanne in Jahren), Fenster
    # max(10, round(ppy)), Korrelationsmatrizen und Tail-Kennzahlen je Paar und Quantil
    ppy, wk, Cm, sd0, tl, pt = SimLev.SLib.dep_basis(Matrix{Float64}(X), Vector{Float64}(_days(rd["date"])),
                                                     window === nothing ? NaN : Float64(window), Vector{Float64}(quantiles);
                                                     regel = 1)
    window === nothing && (window = wk)
    for k in 1:3
        sd0[k] != 0 && @warn "the standard deviation is zero"
    end
    nmat(M) = NamedMat(M; rownames = assets, colnames = assets)
    cors = RList("pearson" => nmat(Cm[:, :, 1]), "spearman" => nmat(Cm[:, :, 2]), "kendall" => nmat(Cm[:, :, 3]))
    pidx = _combn2(length(assets))
    pn = ["$(assets[i]) ~ $(assets[j])" for (i, j) in pidx]
    tails = RFrame[]
    for k in eachindex(pidx)
        td = _tail_frame(tl[k, :, :], quantiles)
        push!(tails, RFrame(vcat(["pair"], names(td)), vcat(Any[fill(pn[k], SimLev.nrow(td))], Any[td[c] for c in names(td)])))
    end
    cops = nothing
    if copulas
        cops = RList()
        for (k, (i, j)) in enumerate(pidx)
            cops[pn[k]] = copula_fit(X[:, i], X[:, j])
        end
    end
    ptab = RFrame("pair" => pn, "pearson" => pt[:, 1], "spearman" => pt[:, 2], "kendall" => pt[:, 3])
    for (k, q) in enumerate(quantiles)
        qn = _sprintf("%g", q)
        ptab["lambda_lower_" * qn] = pt[:, 2 + 2k]
        ptab["lambda_upper_" * qn] = pt[:, 3 + 2k]
    end
    if cops !== nothing
        cl = collect(values(cops))
        ptab["copula"] = String[c["family"][1] for c in cl]
        ptab["copula_lambda_lower"] = Float64[c["lambda_lower"][1] for c in cl]
        ptab["copula_lambda_upper"] = Float64[c["lambda_upper"][1] for c in cl]
        ptab["t_rho"] = Float64[c["par1"][findfirst(==("t"), c["family"])] for c in cl]
        ptab["t_nu"] = Float64[c["par2"][findfirst(==("t"), c["family"])] for c in cl]
    end
    roll = nothing
    Xm = Matrix{Float64}(X)
    if n > window
        # seit 1.6.7 im Kern (research_vec op 48: cv / sqrt(pmax(vx vy, 1e-300)) je Paar); Fenster ohne Schwankung NA
        # mit Hinweis (regel 1)
        roll = RFrame("date" => collect(rd["date"]))
        rc = SimLev.SignalsCore.research_vec(48, vec(Xm), Float64[n, size(Xm, 2), Int(window), 1], n * length(pidx) + 1)
        for k in eachindex(pidx)
            roll[pn[k]] = rc[(k - 1) * n + 1:k * n]
        end
        nfl = Int(rc[n * length(pidx) + 1])
        nfl > 0 && SimLev.DataPrep.message(chk_msg("k.flach_fenster", fn, nfl, length(pidx) * (n - Int(window) + 1),
                                                   chk_msg("k.name_rollkor")))
    end
    dc = nothing
    if dcc && n >= 100
        dc = try
            dependence_dcc(NamedMat(X; colnames = assets))
        catch e
            e isa InterruptException && rethrow()
            message("DCC nicht geschätzt: " * _errmsg(e))
            nothing
        end
    end
    cond = diffs = regimes = nothing
    diff_names = String[]
    if conditions !== nothing && !isempty(conditions)
        if block === nothing
            # seit 1.6.5: Anlage ohne Schwankung -> klare Meldung (R dependence_analysis); seit 1.6.7 Prüfung und
            # Blocklänge im Kern (research_vec op 49)
            bk = SimLev.SignalsCore.research_vec(49, vec(Xm), Float64[n, size(Xm, 2), 0], size(Xm, 2) + 1)
            flat = String[assets[j] for j in eachindex(assets) if bk[j] != 0]
            isempty(flat) || chk_stop("c.dep_konstant", fn, join(["'" * a * "'" for a in flat], ", "))
            block = bk[length(assets) + 1]
        end
        cond = RList(); diffs = RFrame[]; regimes = RList(); td_fun = _tail_dep_fun(tail_q)
        td_slow = !(tail_q isa Real) || tail_q isa Bool || !(isfinite(Float64(tail_q)) && 0 < tail_q < 1)
        for cn in conditions
            cv = _fvec_r(rd[cn])
            keep = findall(isfinite, cv)
            if length(keep) < 30
                @warn chk_msg("c.m_dependence_analysis", cn)
                continue
            end
            code, lv, _ = _dep_regimes(cv[keep], _getopt(breaks, cn), n_regimes)
            Xk = Matrix{Float64}(X[keep, :])
            cvk = cv[keep]
            nlv = length(lv)
            pi1, pi2 = _pairs_cols(pidx)
            cd = _i32(code)
            # seit 1.6.7 Kennzahlen je Paar und Regime im Kern (core/slc_dep.cpp); die Copulas bleiben hier
            tb, ms, wr = SimLev.SLib.dep_cond_stats(Xk, Vector{Float64}(cvk), cd, nlv, pi1, pi2, Float64(ppy), Float64(tail_q);
                                                    regel = 1)
            td_slow && any(tb[:, 1] .>= 20) && td_fun([0.0], [0.0])   # tail_q nicht als Zahl: Meldung wie bisher
            # Zeilen je Regime und Vorzeichen für die Familienwahl im Kern (seit 1.6.7, op 58 Art 3 und 1)
            regimes[cn] = RFrame("regime" => lv, "n" => Int[Int(v) for v in _dep_rv(3, code, [nlv], nlv)], "mean_state" => ms;
                                 rownames = lv)
            neg = _dep_rv(1, tb[:, 10], [0, 1], size(tb, 1))
            rows = Dict{String,Any}[]
            for (k, (i, j)) in enumerate(pidx), (li, l) in enumerate(lv)
                r = (k - 1) * nlv + li
                ns = Int(tb[r, 1])
                fams = neg[r] == 1 ? ["t", "gaussian", "clayton_90", "clayton_270"] : ["t", "gaussian", "clayton", "gumbel"]
                tc = nothing
                if copulas && ns >= 40
                    s = findall(==(li), code)
                    tc = try
                        copula_fit(Xk[s, i], Xk[s, j], fams)
                    catch e
                        e isa InterruptException && rethrow()
                        nothing
                    end
                end
                ti = tc === nothing ? nothing : findfirst(==("t"), tc["family"])
                wr[r] & 1 != 0 && @warn "the standard deviation is zero"
                wr[r] & 2 != 0 && @warn "the standard deviation is zero"
                push!(rows, Dict{String,Any}(
                    "pair" => pn[k], "regime" => l, "n" => ns,
                    "vol_1" => tb[r, 2], "vol_2" => tb[r, 3], "pearson" => tb[r, 4], "spearman" => tb[r, 5],
                    "kendall" => tb[r, 6], "lambda_lower" => tb[r, 7], "lambda_upper" => tb[r, 8], "exceed_lower" => tb[r, 9],
                    "t_rho" => ti !== nothing ? tc["par1"][ti] : _NA,
                    "t_nu" => ti !== nothing ? tc["par2"][ti] : _NA,
                    "copula" => tc !== nothing ? tc["family"][1] : missing,
                    "copula_lambda_lower" => tc !== nothing ? tc["lambda_lower"][1] : _NA))
            end
            cnames = ["pair", "regime", "n", "vol_1", "vol_2", "pearson", "spearman", "kendall", "lambda_lower",
                      "lambda_upper", "exceed_lower", "t_rho", "t_nu", "copula", "copula_lambda_lower"]
            ct = RFrame((c => (c == "copula" ? Union{Missing,String}[r[c] for r in rows] :
                               c in ("pair", "regime") ? String[r[c] for r in rows] :
                               c == "n" ? Int[r[c] for r in rows] : Float64[r[c] for r in rows]) for c in cnames)...)
            if B > 0 && nlv >= 2
                # seed = nothing -> einmal k aus G (beim ersten Bootstrap), dann je Zustand wie seed = k
                seed === nothing && (seed = _SL().next_seed())
                S = _SL().main_stream(seed, "dependence_analysis")
                # seit 1.6.7 die Schleife über die Wiederholungen im Kern (core/slc_dep.cpp, sl_dep_boot); seit 1.6.7
                # p = min(1, 2 (Anzahl + 1) / (gültige + 1)) und NA bei weniger als B / 2 gültigen Wiederholungen
                ci, dif, nfin = SimLev.SLib.dep_boot(Xk, cd, nlv, pi1, pi2, Int(B), Float64(block), tb, S; regel = 3)
                nb = nfin[:, 1]                                         # gültige Wiederholungen (Pearson)
                nr = SimLev.nrow(ct)
                hi_ = fill(_NA, nr); lo_ = fill(_NA, nr)
                for r in 1:nr
                    i = findfirst(==(ct["pair"][r]), pn); j = findfirst(==(ct["regime"][r]), lv)
                    lo_[r] = ci[i, j, 1]; hi_[r] = ci[i, j, 2]
                end
                ct["pearson_hi"] = hi_
                ct["pearson_lo"] = lo_
                last = lv[end]; first_ = lv[1]
                dl = RFrame[]
                for i in eachindex(pn)
                    push!(dl, RFrame("pair" => [pn[i]], "condition" => [cn], "from" => [first_], "to" => [last],
                                     "diff_pearson" => [dif[i, 7]], "lo_pearson" => [dif[i, 1]],
                                     "hi_pearson" => [dif[i, 2]], "p_pearson" => [dif[i, 3]],
                                     "diff_spearman" => [dif[i, 8]], "lo_spearman" => [dif[i, 4]],
                                     "hi_spearman" => [dif[i, 5]], "p_spearman" => [dif[i, 6]], "n_boot" => [Int(nb[i])]))
                end
                for i in eachindex(pn)
                    nb[i] < B / 2 && @warn(chk_msg("c.dep_boot_wenige", fn, cn, pn[i], Int(nb[i]), Int(B)))
                end
                push!(diffs, _rbind(dl))
                push!(diff_names, cn)
            end
            cond[cn] = ct
        end
    end
    out = RList(; class = ["SimLevDependence"])
    out["returns"] = rd
    out["assets"] = assets
    out["conditions"] = conditions
    out["frequency"] = frequency
    out["ppy"] = ppy
    out["correlation"] = cors
    out["pairs"] = ptab
    out["tail"] = _rbind(tails)
    out["copulas"] = cops
    out["rolling"] = roll
    out["window"] = window
    out["dcc"] = dc
    out["conditional"] = cond
    out["regimes"] = regimes
    out["differences"] = (diffs === nothing || isempty(diffs)) ? nothing : _rbind_named(diffs, diff_names)
    out["block"] = block
    out["B"] = B
    out["tail_q"] = tail_q
    out
end

# ── Druck ────────────────────────────────────────────────────────────────

"Matrix mit dimnames wie `print(m)` (über RFmt)."
function _print_matrix(M, rn, cn)
    s = SimLev.RFmt.print_matrix(NamedMat(M; rownames = rn, colnames = cn))
    String(s)
end
"data.frame wie `print(df, row.names = FALSE)` (über RFmt)."
_print_df(df; types = nothing) = String(types === nothing ?
    SimLev.RFmt.print_data_frame(df; row_names = false) : SimLev.RFmt.print_data_frame(df; row_names = false, types = types))

_ln(io, s) = (print(io, s); endswith(s, "\n") || print(io, "\n"))

function _print_dependence(io::IO, x)
    rd = x["returns"]
    d = rd["date"]; nr = SimLev.nrow(rd)
    print(io, "SimLev Abhängigkeitsanalyse: $nr Perioden ($(x["frequency"])), $(_date_str(d[1])) bis $(_date_str(d[nr]))\n\n")
    print(io, "Korrelation (Pearson unten links, Kendall oben rechts)\n")
    P = x["correlation"]["pearson"]; K = _fmat_r(x["correlation"]["kendall"])
    M = _fmat(P)
    for j in 1:size(M, 2), i in 1:(j-1)
        M[i, j] = K[i, j]
    end
    _ln(io, _print_matrix(_r_round(M, 3), P.rownames, P.colnames))
    p = x["pairs"]
    print(io, "\nTail-Abhängigkeit je Paar\n")
    qs = [c for c in names(p) if startswith(c, "lambda_lower_")]
    y = RFrame("Paar" => collect(p["pair"]), "Kendall" => _sprintf_vec("%.3f", _fvec_r(p["kendall"])))
    for k in qs
        q = k[length("lambda_lower_")+1:end]
        y["lamL $q"] = _sprintf_vec("%.2f", _fvec_r(p[k]))
        y["lamU $q"] = _sprintf_vec("%.2f", _fvec_r(p[replace(k, "lower" => "upper"; count = 1)]))
    end
    if haskey(p, "copula")
        y["Copula"] = collect(p["copula"])
        y["Cop. lamL"] = _sprintf_vec("%.2f", _fvec_r(p["copula_lambda_lower"]))
        y["Cop. lamU"] = _sprintf_vec("%.2f", _fvec_r(p["copula_lambda_upper"]))
        y["t: rho/nu"] = _sprintf_vec("%.2f / %.1f", _fvec_r(p["t_rho"]), _fvec_r(p["t_nu"]))
    end
    _ln(io, _print_df(y))
    print(io, "  (Unabhängigkeit: lam(q) ~ q; Gauß-Abhängigkeit: lam -> 0 für kleine q)\n")
    dc = x["dcc"]
    if dc !== nothing
        C = _fmat_r(dc["correlation"])
        last = C[size(C, 1), :]
        txt = join(_sprintf_vec("%s %.2f", collect(dc["pairs"]), last), ", ")
        print(io, "\n" * _sprintf("DCC(1,1): a = %.4f, b = %.4f (Persistenz %.4f); Korrelation zuletzt: %s",
                                  dc["a"], dc["b"], dc["a"] + dc["b"], txt) * "\n")
        if haskey(dc, "p_value")                                       # seit 1.6.7
            print(io, _sprintf("  gegen konstante Korrelation: LR = %.2f, p = %.4f (Näherung)", Float64(dc["lr_stat"]),
                               Float64(dc["p_value"])) * "\n")
        end
    end
    diffs = x["differences"]
    cnd = x["conditional"]
    if cnd !== nothing
        for cn in keys(cnd)
            ct = cnd[cn]
            print(io, "\nBedingt auf '$cn' (Zustand am Ende der Vorperiode)\n")
            z = RFrame("Paar" => collect(ct["pair"]), "Regime" => collect(ct["regime"]), "n" => collect(ct["n"]),
                       "Pearson" => _sprintf_vec("%.2f", _fvec_r(ct["pearson"])))
            z["90%-KI"] = haskey(ct, "pearson_lo") ? _sprintf_vec("[%.2f, %.2f]", _fvec_r(ct["pearson_lo"]), _fvec_r(ct["pearson_hi"])) :
                                                     fill("", SimLev.nrow(ct))
            z["Kendall"] = _sprintf_vec("%.2f", _fvec_r(ct["kendall"]))
            z["lamL $(_sprintf("%g", x["tail_q"]))"] = _sprintf_vec("%.2f", _fvec_r(ct["lambda_lower"]))
            z["t-rho"] = _sprintf_vec("%.2f", _fvec_r(ct["t_rho"]))
            z["Copula"] = collect(ct["copula"])
            _ln(io, _print_df(z; types = Dict("Copula" => "character")))
            if diffs !== nothing
                for r in findall(==(cn), diffs["condition"])
                    print(io, _sprintf("  %s: Pearson %s -> %s: %+.2f [%+.2f, %+.2f], p = %.3f; Spearman %+.2f, p = %.3f",
                                       diffs["pair"][r], diffs["from"][r], diffs["to"][r], diffs["diff_pearson"][r],
                                       diffs["lo_pearson"][r], diffs["hi_pearson"][r], diffs["p_pearson"][r],
                                       diffs["diff_spearman"][r], diffs["p_spearman"][r]) * "\n")
                end
            end
        end
    end
    if diffs !== nothing
        print(io, _sprintf("  (stationärer Block-Bootstrap, B = %d, mittlere Blocklänge %.1f Perioden)", Int(x["B"]),
                           Float64(x["block"])) * "\n")
    end
    nothing
end

# ═════════════════════════════════════════════════════════════════════════════
# Quantilsregression, Tail-Regression, CoVaR
# ═════════════════════════════════════════════════════════════════════════════

"OLS-Start über `.sl_lsfit` (Householder-QR): (Fit, Rang, Pivot)."
function _qr_rank_pivot_coef(Xm, y)
    qx = SimLev.SLib.lsfit(_fmat_r(Xm), _fvec_r(y))
    rank = Int(qx["rank"])
    piv = Int.(qx["pivot"])
    qx, rank, piv
end
_qr_coef(qx) = _fvec(qx["coefficients"])

_is_numcol(c) = eltype(c) <: Union{Missing,Real} && !(eltype(c) <: Union{Missing,Bool}) && !(eltype(c) === Missing) ||
                (eltype(c) === Any && all(v -> v === missing || (v isa Real && !(v isa Bool)), c))
_is_numeric(x) = x isa Real && !(x isa Bool) || (x isa AbstractArray && _is_numcol(x isa NamedMat ? x.data : vec(x)))

"""
    quantile_regression(y, X = nothing, tau = 0.5; intercept = true, tol = 1e-10, maxit = 2000)

Lineare Quantilsregression (exakte Lösung mit Optimalitätsnachweis).

Schätzt die Koeffizienten des bedingten τ-Quantils von `y` (Koenker & Bassett 1978), d. h. minimiert Σ_i
ρ_τ(y_i - x_i'β) mit ρ_τ(r) = r(τ - 1{r < 0}). Geliefert wird die exakte Lösung dieses linearen Programms mit
Optimalitätsnachweis (Ausnahme: entartete Fälle, siehe unten), berechnet in zwei Schritten (Kern in C++).
Seit 1.6.5 werden die Regressoren vorher zentriert (mit Konstante) und auf Standardabweichung 1 skaliert, die
Koeffizienten danach zurückgerechnet; so hängt das Ergebnis nicht von Einheit oder Niveau der Regressoren ab (bis
1.6.4 bei Indexständen oder Jahreszahlen Steigungen bis 85 % daneben, mit der Warnung "Optimalität nicht
nachgewiesen"). Seit 1.6.6 beginnt die Rechnung direkt mit den Austauschschritten (siehe unten, Simplex-Verfahren nach Barrodale &
Roberts 1974 wie quantreg "br") ab der Ecke an der KQ-Lösung, deren Konstante um das τ-Quantil der Residuen
verschoben ist; gelingt dort der Optimalitätsnachweis (Regelfall), ist diese Ecke das Ergebnis (bei n = 5521, p = 3
rund 15- bis 35-mal schneller als bis 1.6.5, Ergebnis gleich). Nur sonst folgen die Schritte wie bis 1.6.5:

- MM-Algorithmus von Hunter & Lange (2000), ausgehend von der KQ-Lösung: iterativ gewichtete kleinste Quadrate
  mit β ← (X'WX)^(-1) (X'Wy + (τ - 1/2) X'1), W = diag(1 / (2(ε + |r_i|))) in vier Stufen mit ε = sd(y) mal 1e-2,
  1e-4, 1e-6, 1e-8.
- Ecken-Politur: Aus den p Beobachtungen mit den kleinsten Residuen der Näherung (linear unabhängig gewählt)
  wird die Ecke des linearen Programms berechnet, die diese Beobachtungen exakt interpoliert, und über die
  Subgradientenbedingung auf Optimalität geprüft (an entarteten Ecken wie unten per linearem Programm). Ist
  der Nachweis erbracht (nach jeder Stufe und alle 25 Iterationen geprüft), ist diese Ecke das Ergebnis.

Gelingt der Nachweis bis zur letzten Stufe nicht (z. B. bei τ nahe 0 oder 1, wenn die Näherung noch weit von
der Ecke entfernt ist), folgen von dieser Ecke aus Austauschschritten wie im Simplex-Verfahren von Barrodale &
Roberts (1974): Solange eine Kante der Ecke abwärts führt, wird entlang der steilsten bis zum Minimum
gegangen; die Zielfunktion fällt dabei streng. Ohne Abstiegskante wird die Optimalität exakt nachgewiesen; an
entarteten Ecken (weitere Residuen exakt 0, z. B. bei diskreten Regressoren, gerundeten Werten oder doppelten
Beobachtungen) über die Bedingung, dass 0 im Teildifferential liegt: Es muss λ_j ∈ [τ - 1, τ] für die
Beobachtungen mit Residuum 0 geben mit Σ_j λ_j x_j = -Σ_r_i ≠ 0 ψ_τ(r_i) x_i; geprüft als lineares
Zulässigkeitsproblem (Phase 1 des Simplex-Verfahrens mit beschränkten Variablen, gleiche Zeilen x_j
zusammengefasst). Scheitert der Nachweis, erscheint eine Warnung, und geliefert wird die gefundene Ecke,
sofern ihr Zielwert nicht größer ist als der der MM-Näherung, sonst die MM-Näherung. Ist die Lösung nicht
eindeutig (z. B. ohne Regressoren, wenn n * tau ganzzahlig ist), wird eine der optimalen Lösungen geliefert.

# Argumente
- `y`: Numerischer Vektor, Zielvariable (beliebige Einheit).
- `X`: Regressoren als numerischer Vektor, Matrix oder Tabelle (RFrame) (ohne Konstante). `nothing` (Standard)
  = nur Konstante, d. h. das empirische τ-Quantil von `y`. Zeilen mit nicht endlichen Werten in `y` oder `X`
  werden entfernt. Erwartet werden `length(y)` Zeilen, nur numerische Spalten (Faktoren vorher in
  Indikatorspalten umwandeln) und linear unabhängige Regressoren einschließlich der Konstante; sonst bricht
  die Funktion mit Fehler ab.
- `tau`: Quantil als Anteil, echt zwischen 0 und 1 (Standard 0.5 = Median-Regression).
- `intercept`: Logisch: Konstante aufnehmen (Standard `true`).
- `tol`: Konvergenzschwelle der MM-Stufen: Eine Stufe endet, wenn sich kein Koeffizient um mehr als `tol * (1
  + max|beta|)` ändert (in den ersten drei Stufen wird höchstens 1e-7 verlangt). Standard 1e-10.
  Seit 1.6.4 eine Zahl > 0. Seit 1.6.6 nur im Rückfall (siehe oben) verwendet.
- `maxit`: Höchstzahl der Iterationen je MM-Stufe (ganze Zahl, Standard 2000).
  Seit 1.6.4 höchstens 10^8. Seit 1.6.6 nur im Rückfall (siehe oben) verwendet.

# Rückgabe
Benannter numerischer Koeffizientenvektor in der Einheit von `y` je Einheit des Regressors: `"(Intercept)"`
(falls `intercept = true`) und je Spalte von `X` deren Name (sonst `x1`, `x2`, ...).

# Literatur
Koenker, R. & Bassett, G. (1978), Econometrica 46(1); Hunter, D. R. & Lange, K. (2000), Journal of
Computational and Graphical Statistics 9(1); Barrodale, I. & Roberts, F. D. K. (1974), Communications of the
ACM 17(6).

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
x = randn(rng, 500); y = 1 .+ 2 .* x .+ randn(rng, 500) .* (1 .+ abs.(x))
println(quantile_regression(y, x, 0.9))
```
"""
function quantile_regression(y, X_pos = nothing, tau_pos = 0.5; X = X_pos, tau = tau_pos, intercept = true, tol = 1e-10, maxit = 2000)
    tv = tau isa AbstractVector || tau isa Tuple ? collect(tau) : [tau]
    if length(tv) != 1 || !(tv[1] isa Real) || tv[1] isa Bool || !isfinite(Float64(tv[1])) || tv[1] <= 0 || tv[1] >= 1
        chk_stop("c.m_quantile_regression")   # seit 1.6.4 ohne Wert
    end
    tau = Float64(tv[1])
    (!_e4_isfactor(y) && !(y isa AbstractMatrix) && _is_numeric(y isa RVector ? y.values : y)) ||
        chk_stop("c.m_quantile_regression_2")   # seit 1.6.4 Vektor
    fn = "quantile_regression"
    _e4_isfactor(X) && chk_stop("faktor", fn, "X")
    intercept = chk_bool1(intercept, fn, "intercept")::Bool
    tol = chk_num1(tol, fn, "tol"; lo = 0, lo_open = true)
    maxit = _e4_count(maxit, fn, "maxit")
    y = _fvec_r(y)
    if X isa RFrame
        nn = [k for k in names(X) if !_is_numcol(X[k])]
        isempty(nn) || error(chk_msg("c.m_quantile_regression_3", join(["'$c'" for c in nn], ", ")))
    end
    if X === nothing
        Xm = zeros(length(y), 0); nm = String[]
    else
        X isa RFrame || _is_numeric(X) || chk_stop("c.m_quantile_regression_4")
        Xm, nm = _as_matrix(X)
        size(Xm, 1) != length(y) && chk_stop("m.quantile_regression", size(Xm, 1), length(y))
        nm === nothing && (nm = ["x$j" for j in 1:size(Xm, 2)])
    end
    if intercept
        Xm = hcat(ones(length(y)), Xm)
        nm = vcat(["(Intercept)"], nm)
    end
    ok = [isfinite(y[i]) && all(isfinite, view(Xm, i, :)) for i in eachindex(y)]
    y = y[ok]; Xm = Xm[ok, :]
    p = size(Xm, 2)
    p == 0 && chk_stop("c.m_quantile_regression_5")
    length(y) < p && chk_stop("m.quantile_regression_2", length(y), p)
    qx, rank, piv = _qr_rank_pivot_coef(Xm, y)
    if rank < p
        bad = [nm[k] for k in piv[(rank+1):p]]
        error(chk_msg("c.m_quantile_regression_6", join(["'$b'" for b in bad], ", ")))
    end
    # seit 1.6.5: Regressoren zentrieren/skalieren, Koeffizienten zurückrechnen (R .qr_scale)
    Z, mq, sq = _qr_scale(Xm, intercept)
    beta = _qr_coef(_qr_rank_pivot_coef(Z, y)[1])
    sc = _dep_rv(4, y, Float64[], 1)[1]                     # max(sd(y), 1e-12) im Kern (seit 1.6.7, op 58 Art 4)
    g, opt = SimLev.DependenceCore.quantile_reg_core(y, Z, tau, beta, sc, Float64(tol), Int(maxit))
    opt === true || @warn chk_msg("c.m_quantile_regression_7")
    RVector(_qr_unscale(Vector{Float64}(g), mq, sq, intercept); names = nm)
end

"`.qr_scale` (seit 1.6.5): (Z, m, s) mit Z = (X - m) / s je Spalte außer der Konstanten (seit 1.6.7 im Kern, research_vec op 23)."
function _qr_scale(X::AbstractMatrix, intercept::Bool)
    X = Matrix{Float64}(X)
    n, p = size(X)
    o = SimLev.SignalsCore.research_vec(23, vec(X), Float64[n, p, intercept ? 1 : 0], n * p + 2 * p)
    reshape(o[1:n*p], n, p), o[n*p+1:n*p+p], o[n*p+p+1:end]
end

"`.qr_unscale`: Steigung g_j / s_j, Konstante g_0 - sum(g_j m_j / s_j) (seit 1.6.7 im Kern, research_vec op 24)."
_qr_unscale(g::Vector{Float64}, m, s, intercept::Bool) =
    SimLev.SignalsCore.research_vec(24, vcat(g, Vector{Float64}(m), Vector{Float64}(s)), Float64[length(g), intercept ? 1 : 0],
                                    length(g))

"`.sl_lsfit(X1, y)\$coefficients` (OLS mit Konstante in `X1`)."
_lm_coef(y, X1) = _fvec_r(SimLev.SLib.lsfit(_fmat_r(X1), _fvec_r(y))["coefficients"])

"""
    tail_regression(data, asset, drivers; quantiles = [0.05, 0.25, 0.5, 0.75, 0.95],
                    frequency = "week", B = 199, block = nothing, seed = nothing)

Renditequantile in Abhängigkeit von Drittvariablen (Quantilsregression).

Schätzt für mehrere Quantile, wie sich die Verteilung der Periodenrendite einer Anlage mit dem (verzögerten)
Zustand von Drittvariablen verschiebt (lineare Quantilsregression mit `quantile_regression()`, zum Vergleich
OLS für den Mittelwert). Ein negativer Koeffizient der Inflation im 5-%-Quantil heißt z. B.: Bei höherer
Inflation fallen die schlechten Perioden schlechter aus, auch wenn sich der Median kaum bewegt. Standardfehler
per stationärem Block-Bootstrap der Perioden.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date), Kursspalte (Kursniveaus, keine Renditen) und
  Zustandsspalten.
- `asset`: Name der Kursspalte (Zeichenkette).
- `drivers`: Zeichenvektor der Zustandsspalten (Drittvariablen).
  Seit 1.6.4 mindestens einer, ohne doppelte Namen und nicht asset.
- `quantiles`: Numerischer Vektor der Quantile als Anteil (Standard `[0.05, 0.25, 0.5, 0.75, 0.95]`).
- `frequency`: Renditefrequenz: `"week"` (Standard, ISO-Woche), `"day"` oder `"month"`.
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `B`: Anzahl Bootstrap-Wiederholungen (ganze Zahl, Standard 199; 0 = keine Standardfehler und Intervalle).
  Seit 1.6.4 höchstens 10^8.
- `block`: Mittlere Blocklänge des stationären Bootstraps in Perioden. `nothing` (Standard) =
  Politis-White-Schätzung auf den absoluten Abweichungen der Rendite vom Mittel (begrenzt auf 2 bis n / 10).
- `seed`: Startwert für den Bootstrap. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
  reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern
  dann verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevTailRegression` mit `coefficients` (Tabelle (RFrame): `quantile`, `term`, `estimate`,
`se` (Bootstrap-Standardabweichung), `lower`, `upper` (90-%-Bootstrap-Intervall, 5- und 95-%-Quantil);
Koeffizienten in Prozentpunkten Log-Rendite je Periode bzw. je Einheit des Treibers), `ols`
(OLS-Koeffizienten, gleiche Einheit), `data` (aufbereitete Perioden: `date`, Log-Rendite als Anteil,
verzögerte Treiber) sowie `asset`, `drivers`, `quantiles`, `n` (Anzahl Perioden), `frequency`, `B`, `B_failed`
(Anzahl Bootstrap-Stichproben, die nicht schätzbar waren, z. B. weil ein Treiber in der Stichprobe konstant
ist; sie fehlen in Standardfehlern und Intervallen, mit Warnung), `block`. Methoden `print` und `plot`.

# Details
Zielgröße ist die Log-Rendite der Periode in Prozent, 100 log(P_t / P_t-1); die Kurse werden wie in
`dependence_analysis()` aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche bzw. Monat). Die
Treiber gehen mit ihrem Wert am Ende der Vorperiode in ihrer eigenen Einheit ein.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["inflation"] = 2 .+ cumsum(0.05 .* randn(rng, n))
tr = tail_regression(d, "aktien", "inflation"; quantiles = [0.05, 0.5, 0.95], B = 49, seed = 1)
println(tr["coefficients"])
```
"""
function tail_regression(data, asset, drivers; quantiles = [0.05, 0.25, 0.5, 0.75, 0.95],
                         frequency = ("week", "day", "month"), B = 199, block = nothing, seed = nothing)
    frequency = _match_arg(frequency, ("week", "day", "month"); fn = "tail_regression", arg = "frequency")
    fn = "tail_regression"                                     # seit 1.6.4 vor der Rechnung
    asset = String(chk_name1(asset, fn, "asset"))
    asset == "date" && chk_stop("e4.date", fn, "asset")
    drivers = _e4_names(drivers, fn, "drivers")
    _e4_disjoint([asset], drivers, fn, "asset", "drivers")
    _e4_data(data, vcat([asset], drivers), fn)
    data = SimLev.as_rframe(data)
    quantiles = _e4_probs(quantiles, fn, "quantiles")
    B = _e4_count(B, fn, "B"; lo = 0)
    block = chk_num1(block, fn, "block"; lo = 1, null_ok = true)
    rd = _dep_returns(data, [asset], drivers, frequency)
    ok = _complete_rows((rd[c] for c in vcat([asset], drivers))...)
    all(ok) || (rd = SimLev.rows(rd, findall(ok)))
    y = 100 .* _fvec_r(rd[asset])
    X = isempty(drivers) ? zeros(length(y), 0) : reduce(hcat, [_fvec_r(rd[c]) for c in drivers])
    n = length(y)
    n < 30 && chk_stop("c.m_tail_regression")
    p = size(X, 2) + 1
    XN = NamedMat(X; colnames = drivers)
    est = reduce(hcat, [_fvec_r(quantile_regression(y, XN, q)) for q in quantiles])
    est = reshape(est, p, length(quantiles))
    X1 = hcat(ones(n), X)
    terms = vcat(["(Intercept)"], drivers)
    nq = length(quantiles)
    se = fill(_NA, p, nq); lo = fill(_NA, p, nq); hi = fill(_NA, p, nq)
    n_failed = 0
    if B > 0
        block === nothing && (block = _dep_rv(5, y, Float64[], 1)[1])   # seit 1.6.7 im Kern (op 58 Art 5)
        S = _SL().main_stream(seed, "tail_regression")                     # Hauptstrom
        # seit 1.6.7 im Kern (tail_reg_boot in core/research_core_impl.h; bis 1.6.6 hier mit einem Kernaufruf je Quantil
        # und Wiederholung), wie R
        se, lo, hi, n_failed = SimLev.DependenceCore.tail_reg_boot(Vector{Float64}(y), Matrix{Float64}(X1),
                                                                   Vector{Float64}(quantiles), Matrix{Float64}(est),
                                                                   Float64(block), Int(B), S)
        if n_failed == B
            @warn chk_msg("m.qfit", Int(B))
        elseif n_failed > 0
            @warn chk_msg("m.qfit_2", n_failed, Int(B), Int(B) - n_failed)
        end
    end
    coefs = RFrame("quantile" => repeat(quantiles; inner = length(terms)), "term" => repeat(terms, nq),
                   "estimate" => vec(est), "se" => vec(se), "lower" => vec(lo), "upper" => vec(hi))
    ols = RVector(_lm_coef(y, X1); names = terms)
    out = RList(; class = ["SimLevTailRegression"])
    out["coefficients"] = coefs
    out["ols"] = ols
    out["asset"] = asset
    out["drivers"] = drivers
    out["quantiles"] = quantiles
    out["n"] = n
    out["frequency"] = frequency
    out["B"] = B
    out["B_failed"] = n_failed
    out["block"] = block
    out["data"] = rd
    out
end

function _print_tail_regression(io::IO, x)
    fr = Dict("week" => "Woche", "day" => "Tag", "month" => "Monat")[x["frequency"]]
    print(io, "Quantilsregression: Rendite '$(x["asset"])' (% je $fr) auf verzögerte $(join(x["drivers"], ", ")); " *
              "$(Int(x["n"])) Perioden\n\n")
    cf = x["coefficients"]
    se = _fvec_r(cf["se"]); lo = _fvec_r(cf["lower"]); up = _fvec_r(cf["upper"])
    y = RFrame("Quantil" => _sprintf_vec("%g %%", 100 .* _fvec_r(cf["quantile"])), "Term" => collect(cf["term"]),
               "Koeffizient" => _sprintf_vec("%.4f", _fvec_r(cf["estimate"])),
               "SE" => [isnan(s) ? "" : _sprintf("%.4f", s) for s in se],
               "90%-KI" => [isnan(a) ? "" : _sprintf("[%.4f, %.4f]", a, b) for (a, b) in zip(lo, up)])
    _ln(io, _print_df(y))
    ols = x["ols"]
    print(io, "\nOLS (Mittelwert): $(join(_sprintf_vec("%s %.4f", ols.names, ols.values), ", "))\n")
    nothing
end

"""
    tail_covar(data, system, assets; state = nothing, q = 0.05, frequency = "week", B = 0, block = nothing,
               seed = nothing)

CoVaR und Delta-CoVaR (Adrian & Brunnermeier 2016).

Nach Adrian & Brunnermeier (2016): Wie weit verschiebt sich das `q`-Quantil der Rendite von `system` (z. B.
das Portfolio), wenn eine Anlage selbst in ihrem `q`-Quantil steht, gegenüber ihrem Median? Mit `state`
(Drittvariablen, verzögert) werden VaR und CoVaR zeitvariabel: X^sys_t = α + β X^i_t + γ' M_t-1 + ε (Quantil
q) Δ CoVaR_t = β (VaR^i_t(q) - VaR^i_t(0.5)) Dabei ist VaR^i_t(p) das per `quantile_regression()` geschätzte
(bei `state = nothing` konstante) p-Quantil der Rendite der Anlage, also eine Rendite mit Vorzeichen (Verluste
negativ), und CoVaR_t = α + β VaR^i_t(q) + γ' M_t-1. Renditen sind Log-Renditen der Periode in Prozent, 100
log(P_t / P_t-1), aufbereitet wie in `dependence_analysis()` (Fortschreiben fehlender Kurse, letzte Zeile je
ISO-Woche bzw. Monat); Zustandsvariablen gehen mit dem Wert am Ende der Vorperiode ein. Perioden mit fehlenden
Werten entfallen.

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date), Kursspalten (Kursniveaus, keine Renditen) und
  gegebenenfalls Zustandsspalten.
- `system`: Name der Kursspalte des Systems bzw. Portfolios (Zeichenkette).
- `assets`: Zeichenvektor der Kursspalten der einzelnen Anlagen.
- `state`: Optionaler Zeichenvektor der Zustandsspalten (in ihrer eigenen Einheit). `nothing` (Standard) =
  zeitkonstante Quantile.
  Seit 1.6.4 keine Spalte aus system oder assets.
- `q`: Quantil als Anteil (Standard 0.05 = 5-%-Quantil). Seit 1.6.5 ein Fehler bei weniger Perioden als
  Koeffizienten + 1 und eine Warnung, wenn im Rand erwartet weniger als 5 Beobachtungen liegen (Perioden mal
  min(q, 1 - q) < 5; eigene Schwelle).
- `frequency`: Renditefrequenz: `"week"` (Standard, ISO-Woche), `"day"` oder `"month"`.
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `B`: Seit 1.7.0: Anzahl Bootstrap-Wiederholungen für die Unsicherheit von `beta` und `delta_covar` (ganze Zahl,
  Standard 0 = keine Intervalle, Laufzeit wie bisher). Die Werte streuen stark (bei 200 Perioden kann `beta` einer
  Anlage zwischen Stichproben um mehr als den Faktor 2 schwanken); Intervalle zeigen das.
- `block`: Mittlere Blocklänge des stationären Bootstraps in Perioden (nur mit `B > 0`). `nothing` (Standard) =
  Politis-White-Schätzung auf den absoluten Abweichungen der Systemrendite vom Mittel (begrenzt auf 2 bis n / 10),
  wie in `tail_regression()`.
- `seed`: Startwert für den Bootstrap (nur mit `B > 0`). Mit Startwert (ganze Zahl, |seed| < 2^53) ist das
  Ergebnis reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern dann
  verschiedene Ergebnisse. `Random.seed!()` wirkt nicht.

# Rückgabe
Objekt der Klasse `SimLevCoVaR` mit

- summary: Tabelle (RFrame) je Anlage: `asset`, `beta` (Steigung der Systemrendite auf die Anlagerendite im
  q-Quantil, ohne Einheit), `var`, `covar`, `delta_covar` (Mittel über die Zeit) und `delta_covar_min`
  (kleinster Wert), alle außer `beta` in Prozent je Periode (Renditen mit Vorzeichen, Verluste negativ). Mit
  `B > 0` zusätzlich `beta_se`, `beta_lower`, `beta_upper`, `delta_covar_se`, `delta_covar_lower`,
  `delta_covar_upper` (Standardfehler und 90-%-Intervall aus dem 5- und 95-%-Quantil der Wiederholungen) und
  `B_failed` (Wiederholungen, in denen eine Regression nicht schätzbar war; sie fehlen, mit Warnung).
- series: Tabelle (RFrame) mit `date`, `asset`, `var`, `covar`, `delta_covar` je Periode und Anlage (Prozent
  je Periode).

sowie `system`, `state`, `q`, `frequency` und `n` (Anzahl Perioden), mit `B > 0` auch `B` und `block`. Methoden
`print` und `plot`.

# Literatur
Adrian, T. & Brunnermeier, M. K. (2016), American Economic Review 106(7), 1705-1741.

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1095
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
e = randn(rng, n)
d["aktien"] = 100 .* cumprod(1 .+ 0.01 .* e)
d["anleihen"] = 100 .* cumprod(1 .+ 0.004 .* (0.3 .* e .+ randn(rng, n)))
d["portfolio"] = 0.6 .* d["aktien"] .+ 0.4 .* d["anleihen"]
println(tail_covar(d, "portfolio", ["aktien", "anleihen"]; q = 0.05))
```

# Reihen ohne Schwankung (seit 1.7.0)
Eine Reihe ohne Schwankung (Standardabweichung der Renditen höchstens 1e-10 je Periode, z. B. konstanter Kurs oder
Geldmarkt mit festem Zins) bricht mit dem Spaltennamen ab.
"""
function tail_covar(data, system, assets; state = nothing, q = 0.05, frequency = ("week", "day", "month"), B = 0,
                    block = nothing, seed = nothing)
    frequency = _match_arg(frequency, ("week", "day", "month"); fn = "tail_covar", arg = "frequency")
    fn = "tail_covar"                                          # seit 1.6.4 vor der Rechnung
    system = String(chk_name1(system, fn, "system"))
    system == "date" && chk_stop("e4.date", fn, "system")
    assets = _e4_names(assets, fn, "assets")
    state = _e4_names(state, fn, "state"; null_ok = true)
    _e4_disjoint(vcat([system], assets), state, fn, "system/assets", "state")
    _e4_data(data, unique(vcat([system], assets, state === nothing ? String[] : state)), fn)
    data = SimLev.as_rframe(data)
    q = chk_num1(q, fn, "q"; lo = 0, hi = 1, lo_open = true, hi_open = true)
    B = _e4_count(B, fn, "B"; lo = 0)                             # seit 1.6.7
    block = chk_num1(block, fn, "block"; lo = 1, null_ok = true)
    cols = unique(vcat([system], assets))
    rd = _dep_returns(data, cols, state, frequency)
    ok = _complete_rows((rd[c] for c in names(rd))...)
    rd = SimLev.rows(rd, findall(ok))
    nr = SimLev.nrow(rd)
    SimLev.flach_stop(fn, reduce(hcat, [_fvec_r(rd[c]) for c in cols]), cols)   # seit 1.6.7: Abbruch mit Spaltennamen
    M = state === nothing || isempty(state) ? nothing : reduce(hcat, [_fvec_r(rd[c]) for c in state])
    MN = M === nothing ? nothing : NamedMat(M; colnames = state)
    ys = 100 .* _fvec_r(rd[system])
    # seit 1.6.5: zu wenige Perioden Fehler, wenige Randbeobachtungen Warnung (R tail_covar)
    kc = 2 + (M === nothing ? 0 : size(M, 2))
    0 < nr < kc + 1 && chk_stop("c.covar_perioden", fn, nr, kc, kc + 1)
    nr > 0 && nr * min(q, 1 - q) < 5 && @warn SimLev.chk_msg("c.covar_rand", fn, nr, SimLev.chk_fmt(q))
    summ = RFrame[]; series = RFrame[]
    # seit 1.6.7 im Kern (research_vec op 50): je Anlage die drei Quantilsregressionen, CoVaR und Delta-CoVaR je
    # Periode und die Zusammenfassung; meldet der Kern eine Regression, liefert quantile_regression die Meldung
    m = M === nothing ? 0 : size(M, 2)
    L = 8 + 3 * nr
    XA = [100 .* _fvec_r(rd[a]) for a in assets]
    xin = vcat(Float64.(ys), XA..., m > 0 ? vec(Matrix{Float64}(M)) : Float64[])
    ko = SimLev.SignalsCore.research_vec(50, xin, Float64[nr, length(assets), m, q, 0], length(assets) * L)
    for (k, a) in enumerate(assets)
        o = ko[(k - 1) * L + 1:k * L]
        xi = XA[k]
        o[6] != 0 && quantile_regression(xi, MN, q)
        o[7] != 0 && quantile_regression(xi, MN, 0.5)
        if o[8] != 0
            Xs = M === nothing ? NamedMat(reshape(xi, :, 1); colnames = ["xi"]) : NamedMat(hcat(xi, M); colnames = vcat(["xi"], state))
            quantile_regression(ys, Xs, q)
        end
        any(==(2), o[6:8]) && error("interner Fehler: tail_covar")
        var_q = o[9:8 + nr]; covar = o[9 + nr:8 + 2 * nr]; dcv = o[9 + 2 * nr:8 + 3 * nr]
        push!(summ, RFrame("asset" => [a], "beta" => [o[1]], "var" => [o[2]], "covar" => [o[3]],
                           "delta_covar" => [o[4]], "delta_covar_min" => [o[5]]))
        push!(series, RFrame("date" => collect(rd["date"]), "asset" => fill(a, nr), "var" => var_q, "covar" => covar,
                             "delta_covar" => dcv))
    end
    out = RList(; class = ["SimLevCoVaR"])
    out["summary"] = _rbind(summ)
    out["series"] = _rbind(series)
    out["system"] = system
    out["state"] = state
    out["q"] = q
    out["frequency"] = frequency
    out["n"] = nr
    if B > 0
        # seit 1.6.7 Bootstrap der Unsicherheit im Kern (covar_boot in core/research_core_impl.h): je Wiederholung eine
        # stationäre Ziehung der Perioden und dieselbe Rechnung; sd und 5-/95-%-Quantile von beta und delta_covar
        block === nothing && (block = _dep_rv(5, ys, Float64[], 1)[1])  # Blocklänge wie tail_regression (op 58 Art 5)
        S = _SL().main_stream(seed, fn)                                 # Hauptstrom
        Mb = M === nothing ? zeros(nr, 0) : Matrix{Float64}(M)
        bo = SimLev.DependenceCore.tail_covar_boot(Vector{Float64}(ys), reduce(hcat, XA), Mb, Float64(q), Float64(block),
                                                   Int(B), S)
        sm = out["summary"]
        for (c, nm_) in enumerate(("beta_se", "beta_lower", "beta_upper", "delta_covar_se", "delta_covar_lower",
                                   "delta_covar_upper"))
            sm[nm_] = Float64[bo[c, j] for j in 1:size(bo, 2)]
        end
        sm["B_failed"] = Int[Int(bo[7, j]) for j in 1:size(bo, 2)]
        for (k, a) in enumerate(assets)
            nf_ = sm["B_failed"][k]
            nf_ > 0 && @warn chk_msg("c.covar_boot", fn, nf_, Int(B), a, Int(B) - nf_)
        end
        out["summary"] = sm
        out["B"] = Int(B)
        out["block"] = block
    end
    out
end

function _print_covar(io::IO, x)
    st = x["state"]
    print(io, _sprintf("CoVaR (q = %g) für System '%s'%s; %d Perioden (%s), Werte in %% je Periode", x["q"], x["system"],
                       (st !== nothing && !isempty(st)) ? ", Zustand: $(join(st, ", "))" : "", Int(x["n"]), x["frequency"]) * "\n\n")
    s = x["summary"]
    y = RFrame("Anlage" => collect(s["asset"]), "beta" => _sprintf_vec("%.3f", _fvec_r(s["beta"])),
               "VaR Anlage" => _sprintf_vec("%.2f", _fvec_r(s["var"])), "CoVaR" => _sprintf_vec("%.2f", _fvec_r(s["covar"])),
               "Delta-CoVaR" => _sprintf_vec("%.2f", _fvec_r(s["delta_covar"])),
               "Delta-CoVaR min" => _sprintf_vec("%.2f", _fvec_r(s["delta_covar_min"])))
    if "beta_se" in names(s)                                           # seit 1.6.7 mit Bootstrap
        y["beta 90%-KI"] = [_sprintf("[%.3f, %.3f]", a, b) for (a, b) in zip(_fvec_r(s["beta_lower"]), _fvec_r(s["beta_upper"]))]
        y["Delta-CoVaR 90%-KI"] = [_sprintf("[%.2f, %.2f]", a, b)
                                   for (a, b) in zip(_fvec_r(s["delta_covar_lower"]), _fvec_r(s["delta_covar_upper"]))]
    end
    _ln(io, _print_df(y))
    if haskey(x, "B")
        print(io, _sprintf("  (stationärer Block-Bootstrap, B = %d, mittlere Blocklänge %.1f Perioden)", Int(x["B"]),
                           Float64(x["block"])) * "\n")
    end
    nothing
end

# ═════════════════════════════════════════════════════════════════════════════
# Bootstrap-Validierung und Stress-Regime
# ═════════════════════════════════════════════════════════════════════════════

function _path_matrix(pth, idx_names)
    pth isa RFrame && return reduce(hcat, [_fvec_r(pth[a]) for a in idx_names])
    if pth isa NamedMat && pth.colnames !== nothing
        return reduce(hcat, [_fvec_r(pth[:, a]) for a in idx_names])
    end
    _fmat(pth)
end

"""
    dependence_validate(boot, data; agg = 5, q = 0.10, max_paths = 200)

Abhängigkeitsstruktur von Bootstrap-Pfaden prüfen.

Vergleicht Kendalls Tau, Pearson-Korrelation, empirische Tail-Abhängigkeit und die untere
Exceedance-Korrelation der Indizes in der Historie mit ihrer Verteilung über die Bootstrap-Pfade. Liegt der
historische Wert am Rand der Pfadverteilung, gibt das Verfahren die Abhängigkeit nicht wieder (z. B.
Tail-Abhängigkeit beim IID-Bootstrap zwar erhalten, Volatilitäts-Clustering aber nicht).

# Argumente
- `boot`: Objekt der Klasse `bootstrap_result` aus `bootstrap()` mit mindestens zwei Indizes in der
  Konfiguration.
- `data`: Historische Daten wie für `bootstrap()` (Tabelle (RFrame) oder Matrix mit den Spalten der
  Konfiguration).
- `agg`: Zeilen je Periode für die Aggregation (ganze Zahl, Standard 5; z. B. 5 Handelstage oder 7
  Kalendertage ergibt Wochen; 1 = keine Aggregation).
  Seit 1.6.4 eine ganze Zahl ≥ 1, höchstens 10^8.
  Hinweis: `agg` zählt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
- `q`: Tail-Wahrscheinlichkeit als Anteil für die Tail-Kennzahlen (Standard 0.10, siehe `tail_dependence()`).
- `max_paths`: Höchstens so viele Pfade auswerten (Standard 200): seit 1.7.0 gleichmäßig über alle N Pfade
  verteilt, mit m = min(max_paths, N) die Pfade floor(i N / m) + 1 für i = 0, ..., m - 1; bis 1.6.6 die ersten
  `max_paths` (bei `ess = true` nach Kombination geordnet, also nur kurze Blöcke).
  Seit 1.6.4 eine ganze Zahl ≥ 1 oder Inf (alle Pfade).

# Rückgabe
Tabelle (RFrame) mit einer Zeile je Indexpaar und Kennzahl: `pair`, `metric` (`"kendall"`, `"pearson"`,
`"lambda_lower"`, `"lambda_upper"`, `"exceed_lower"`), `historical` (Wert der Historie), `median`, `p05`,
`p95` (Median und 5-/95-%-Quantil über die Pfade) und `percentile` (Anteil der Pfade mit Wert <= Historie, 0
bis 1). Lesart: geben die Pfade die Kennzahl wieder, ist `percentile` etwa gleichverteilt; Werte unter 0,025 oder
über 0,975 sind dann zweiseitig auf dem 5-%-Niveau auffällig. Bei fünf Kennzahlen je Paar ist ein auffälliger Wert
auch zufällig häufig (bei unabhängigen Kennzahlen 1 - 0,95^5, rund 23 %); erst mehrere auffällige Werte je Paar
oder Werte nahe 0 oder 1 deuten auf eine Abweichung.

# Details
Alle Kennzahlen werden auf Log-Renditen berechnet, die über nicht überlappende Blöcke von `agg` Zeilen
summiert werden (ein unvollständiger Rest am Ende entfällt; mindestens 20 Blöcke nötig). Historie: Renditen
der Indizes aus `data` gemäß `boot["config"]` (Brutto-Renditen bzw. Kurse bei `input = "prices"`); Pfade:
Log-Differenzen der Indexspalten der Pfade. Hebelprodukte und Zusatzreihen gehen nicht ein.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(2)
us = 1 .+ 3e-4 .+ 0.01 .* randn(rng, 1500)
d = RFrame("us" => us, "eu" => us .* (1 .+ 0.004 .* randn(rng, 1500)))
b = bootstrap(d, bootstrap_config((us = "us", eu = "eu")); method = "stationary", n = 20, params = (L = 20,),
              seed = 1, progress = false)
println(dependence_validate(b, d; agg = 5, q = 0.10))
```
"""
function dependence_validate(boot, data; agg = 5, q = 0.10, max_paths = 200)
    data = SimLev.as_rframe(data)
    SimLev.inherits(boot, "bootstrap_result") || chk_stop("c.m_dependence_validate")
    fn = "dependence_validate"                                 # seit 1.6.4
    agg = _e4_count(agg, fn, "agg")
    q = chk_num1(q, fn, "q"; lo = 0, hi = 1, lo_open = true, hi_open = true)
    max_paths = chk_scalar(max_paths)
    (_e4_numscalar(max_paths) && (Float64(max_paths) == Inf || (isfinite(Float64(max_paths)) &&
        Float64(max_paths) == trunc(Float64(max_paths)) && Float64(max_paths) >= 1))) || chk_stop("e1.ganz_inf", fn, "max_paths", chk_fmt(1))
    cfg = boot["config"]
    idx_names = _as_names(_el(cfg, "index_names"))
    length(idx_names) < 2 && error(chk_msg("m.dependence_validate"))
    SimLev.Bootstrap._boot_numcols(data, cfg, fn)              # seit 1.6.5 wie bootstrap()
    ret = _fmat_r(_el(SimLev.Bootstrap._extract_returns(data, cfg, fn), "ret"))
    hist = reshape(_dep_rv(6, vec(ret), [size(ret, 1), size(ret, 2), 0], length(ret)), size(ret))   # seit 1.6.7 im Kern
    agg = Int(agg)
    # seit 1.6.7 im Kern (core/slc_dep.cpp): je Matrix Blocksummen und Kennzahlen je Paar, Auswahl der Pfade,
    # Auswertung über die Pfade; Meldungen hier
    td_slow = !(q isa Real) || q isa Bool || !(isfinite(Float64(q)) && 0 < q < 1)
    qf = td_slow ? 0.5 : Float64(q)
    function stats_of(L)
        out, code, wo, wr = SimLev.SLib.dep_pair_stats(Matrix{Float64}(L), agg, qf; regel = 1)
        code == 1 && chk_stop("c.m_aggr")
        td_slow && _tail_dep_fun(q)([0.0], [0.0])               # q nicht als Zahl: Meldung wie bisher
        for j in 1:(code == 2 ? wo - 1 : length(wr))
            wr[j] & 1 != 0 && @warn "the standard deviation is zero"
            wr[j] & 2 != 0 && @warn "the standard deviation is zero"
        end
        code == 2 && chk_stop("c.m_tail_dependence_2")
        out
    end
    h = stats_of(hist)
    paths = collect(boot["paths"])
    # seit 1.6.7 gleichmäßig über alle Pfade (Regel 1; bis 1.6.6 die ersten max_paths)
    paths = paths[SimLev.SLib.dep_path_pick(length(paths), Float64(max_paths); regel = 1)]
    cols = Vector{Float64}[]
    for pth in paths
        Pm = Matrix{Float64}(_path_matrix(pth, idx_names))   # diff(log()) im Kern (seit 1.6.7, op 58 Art 6)
        nl = max(size(Pm, 1) - 1, 0)
        push!(cols, stats_of(reshape(_dep_rv(6, vec(Pm), [size(Pm, 1), size(Pm, 2), 1], nl * size(Pm, 2)), nl, size(Pm, 2))))
    end
    P = isempty(cols) ? zeros(length(h), 0) : reduce(hcat, cols)
    sm = SimLev.SLib.dep_paths_sum(Matrix{Float64}(P), Vector{Float64}(h))
    pr = ["$(idx_names[i]) ~ $(idx_names[j])" for (i, j) in _combn2(length(idx_names))]
    metrics = ["kendall", "pearson", "lambda_lower", "lambda_upper", "exceed_lower"]
    RFrame("pair" => repeat(pr; inner = 5), "metric" => repeat(metrics, length(pr)), "historical" => h,
           "median" => sm[:, 1], "p05" => sm[:, 2], "p95" => sm[:, 3], "percentile" => sm[:, 4])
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
    # seit 1.6.7 mit fn: Fehler als Paketmeldung ausdruck_text mit Funktion, Ausdruck und Ursache (R .regel_fang)
    fn === nothing ? f() : SimLev._regel_fang(f, fn, String(expr))
end

"""
    regime_subset(data, condition; min_run = 1, env = Main)

Zeilen eines Regimes für Stress-Bootstraps.

Wählt die Zeilen aus, in denen `condition` gilt (z. B. hohe Inflation), und verwirft zu kurze Episoden. Mit
Rendite-Eingabe (`bootstrap_config(input = "returns")`) lässt sich das Ergebnis direkt an `bootstrap()` oder
`bootstrap_study()` übergeben: Die Pfade bestehen dann nur aus Blöcken dieses Regimes (inklusive der
mitgezogenen Zusatzreihen wie Zinsen). Die Episoden werden ohne Trennung aneinandergehängt; Bootstrap-Blöcke
können daher über Episodengrenzen hinwegreichen. Seit 1.7.0 werten Funktionen mit Kurs-Eingabe das Attribut `episodes`
aus: Renditen über eine Nahtstelle zwischen zwei Episoden (aus zwei weit auseinanderliegenden Kursen) entfallen, mit
Hinweis (`bootstrap()` und `bootstrap_study()` mit `bootstrap_config(input = "prices")`, `dependence_analysis()`,
`tail_regression()`, `tail_covar()`, `regime_hmm()`, die Szenario- und Optimierungsfunktionen auf Kursen,
`portfolio_returns()`, `bootstrap_pooled()`). Das Attribut gilt nur, solange es zur Tabelle passt (Summe der Längen =
Zeilen).

# Argumente
- `data`: Tabelle (RFrame), eine Zeile je Beobachtung (für `bootstrap()` typischerweise Tage mit
  Brutto-Renditen wie 1.002 und Zusatzreihen). Eine Spalte `date` ist optional.
- `condition`: Logischer Vektor der Länge `nrow(data)` (NA = false) oder Ausdruck als Zeichenkette, der in
  `data` ausgewertet wird, z. B. `"inflation >= 4"`.
  Seit 1.6.4 in allen Sprachen wie R as.logical gelesen (NA = FALSE); nicht lesbarer Text, Faktor, Datum, Liste oder Matrix sind ein Fehler; auch das Ergebnis des Ausdrucks.
  Seit 1.6.4 gelten Texte in R, Python und Julia gleich im gemeinsamen Umfang der Regeltexte von
  `tactical_rules()` (in Julia nur die eigenen Namen von `env`, bis 1.6.3 auch `Base` und Paketfunktionen);
  `condition` kann auch eine Funktion von `data` sein (Ergebnis wie oben).
- `min_run`: Mindestlänge einer Episode in Zeilen (ganze Zahl, Standard 1); kürzere zusammenhängende
  Abschnitte werden verworfen.
  Hinweis: `min_run` zählt Zeilen der Daten, bei Kalendertagsdaten also Kalendertage.
- `env`: Modul, in dem freie Variablen und Funktionen der Bedingungen gesucht werden (Standard `Main`).

# Rückgabe
Teilmenge von `data` (Zeilen der behaltenen Episoden in ursprünglicher Reihenfolge) mit Attribut `episodes`:
Tabelle (RFrame) mit `start`, `end` (Zeilennummern in `data`), `length` (Zeilen) und, falls `data` eine Spalte
`date` hat, `start_date`, `end_date`. Fehler, wenn keine Episode die Bedingung erfüllt.

# Beispiel
```julia
using SimLev, Random
d = RFrame("r" => 1 .+ 0.01 .* randn(MersenneTwister(1), 100), "infl" => [fill(1.0, 40); fill(5.0, 30); fill(1.0, 30)])
s = regime_subset(d, "infl >= 4"; min_run = 10)
println(SimLev.attrs(s)["episodes"])
```
"""
function regime_subset(data, condition; min_run = 1, env = Main)
    fn = "regime_subset"                                       # seit 1.6.4
    chk_df(data, fn, "data")
    data = SimLev.as_rframe(data)
    data = _as_frame(data)
    # seit 1.6.5: Textvektor auch mit fehlenden Werten (alle übrigen Elemente Text) wie in R
    if condition isa Union{AbstractVector,Tuple} && any(v -> v isa AbstractString, condition) &&
       all(v -> v isa AbstractString || v === missing || v === nothing, condition)
        length(condition) == 1 || chk_stop("e4.bedingung", fn)
        condition = String(first(condition))
    end
    min_run = _e4_count(min_run, fn, "min_run")
    condition isa AbstractString && isempty(strip(condition)) && chk_stop("e4.bedingung", fn)   # leer: in R NULL
    cond = condition isa AbstractString ? _eval_condition(condition, data; env = env, fn = fn) :
           condition isa Function ? _eval_condition(condition, data; env = env) : condition
    c = _e4_cond(cond, fn)
    length(c) != SimLev.nrow(data) && chk_stop("c.m_regime_subset")
    # Läufe von TRUE mit mindestens min_run Zeilen im Kern (seit 1.6.7, op 58 Art 7; bis 1.6.6 hier)
    nc = length(c)
    ro = _dep_rv(7, Float64[v ? 1.0 : 0.0 for v in c], [min_run], 1 + 3 * nc)
    m = Int(ro[1])
    m == 0 && chk_stop("c.m_regime_subset_2")
    starts = Int[Int(v) for v in ro[2:m+1]]; ends = Int[Int(v) for v in ro[nc+2:nc+m+1]]
    lens = Int[Int(v) for v in ro[2*nc+2:2*nc+m+1]]
    idx = reduce(vcat, [collect(s:e) for (s, e) in zip(starts, ends)])
    out = SimLev.rows(data, idx)
    ep = RFrame("start" => starts, "end" => ends, "length" => lens)
    if haskey(data, "date")
        d = collect(_to_date(data["date"], "regime_subset: data\$date"))
        ep["start_date"] = d[ep["start"]]
        ep["end_date"] = d[ep["end"]]
    end
    SimLev.attrs(out)["episodes"] = ep
    out
end

"""Episode je Zeile aus dem Attribut `episodes` von `regime_subset()` (R `.sl_abschnitt`; seit 1.6.7: Funktionen mit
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

"""Nach Datum sortieren mit den Nahtstellen der Episoden (R `.dep_sort_naht`; seit 1.6.7): (data, grenze)."""
function _dep_sort_naht(data, what::AbstractString = "data")
    ab = _sl_abschnitt(data)
    if ab !== nothing
        data = copy(data)
        data[".sl_episode"] = Float64.(ab)
    end
    data = _dep_sort_dates(data, what)
    g = nothing
    if ab !== nothing
        g = _sl_grenze(data[".sl_episode"])
        k = findall(!=(".sl_episode"), names(data))
        data = SimLev.RFrame(names(data)[k], AbstractVector[getfield(data, :cols)[i] for i in k], SimLev.nrow(data),
                             getfield(data, :rownames), getfield(data, :attrs), getfield(data, :class))
    end
    return data, g
end

# ═════════════════════════════════════════════════════════════════════════════
# Grafiken (SVG)
# ═════════════════════════════════════════════════════════════════════════════

# Bausteine `_grid_*` (Stil Rastergrafiken) in svg.jl; nicht bitgleich zu R's Grafik,
# zeigen aber dieselben Daten. Die Zeichenfunktionen liefern `(svg, data)`.

"""
`plot.SimLevDependence` (SVG). Liefert `(svg, data)`; `data` je Panel: `rolling` (`date`, `rolling`
und mit DCC `dcc`), `tail` (`q`, `lower`, `upper`, `independence`), `conditional` (`regime`,
`pearson`, gegebenenfalls `pearson_lo`, `pearson_hi`, und `lambda_lower`), `scatter` (`u`, `v`).
Ohne rollierende Korrelation bzw. Drittvariable sind `rolling` bzw. `conditional` leer.
"""
function _plot_dependence(x; type = ("overview", "rolling", "tail", "conditional", "scatter"), pair = 1, condition = 1,
                          width = 900, height = 650)
    type = _match_arg(type, ("overview", "rolling", "tail", "conditional", "scatter"); fn = "plot.SimLevDependence", arg = "type")
    pn = collect(x["pairs"]["pair"])
    pair = _e4_pick(pair, pn, "plot.SimLevDependence", "pair")   # seit 1.6.4
    (x["conditional"] === nothing || length(x["conditional"]) == 0) ||
        (condition = _e4_pick(condition, collect(keys(x["conditional"])), "plot.SimLevDependence", "condition"))
    i = pair isa AbstractString ? findfirst(==(pair), pn) : Int(pair)
    # seit 1.6.5: Anlagen aus der Paarliste, nicht aus dem Text
    ab = [x["assets"][k] for k in _combn2(length(x["assets"]))[i]]
    X = x["returns"]
    data = SimLev.RList()
    function p_roll(c, box)
        if x["rolling"] === nothing
            data["rolling"] = SimLev.RFrame("date" => Date[], "rolling" => Float64[])
            return
        end
        rl = x["rolling"]
        series = [(_days(rl["date"]), _fvec(rl[pn[i]]), "#2C6E9B", "rollierend")]
        d = SimLev.RFrame("date" => collect(Date, rl["date"]), "rolling" => copy(_fvec_r(rl[pn[i]])))
        if x["dcc"] !== nothing
            C = x["dcc"]["correlation"]
            push!(series, (_days(X["date"]), _fvec(C[:, pn[i]]), "#B5562B", "DCC"))
            d["dcc"] = copy(_fvec_r(C[:, pn[i]]))
        end
        data["rolling"] = d
        _grid_lines!(c, box, series; ylim = (-1.0, 1.0), hline = [(0.0, "grey")], dates = true,
                     title = "$(pn[i]): rollierend ($(Int(x["window"]))) und DCC", ylabel = "Korrelation")
    end
    function p_tail(c, box)
        qg = [0.01, 0.02, 0.03, 0.05, 0.075, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5]
        td = tail_dependence(X[ab[1]], X[ab[2]], qg)
        lq = log10.(qg)
        series = [(lq, _fvec(td["lower"]), "#B5562B", "unten (gemeinsame Verluste)"),
                  (lq, _fvec(td["upper"]), "#2C6E9B", "oben (gemeinsame Gewinne)"),
                  (lq, qg, "#666666", "Unabhängigkeit")]
        hl = Tuple{Float64,String}[]
        if x["copulas"] !== nothing
            cp = x["copulas"][pn[i]]
            push!(hl, (cp["lambda_lower"][1], "#B5562B")); push!(hl, (cp["lambda_upper"][1], "#2C6E9B"))
        end
        _grid_lines!(c, box, series; ylim = (0.0, 1.0), hline = hl, points = true, xlabel = "Quantil q (log)",
                     title = "$(pn[i]): Tail-Abhängigkeit", xticks = [(log10(v), _sprintf("%g", v)) for v in (0.01, 0.05, 0.1, 0.5)])
        data["tail"] = SimLev.RFrame("q" => copy(qg), "lower" => copy(_fvec_r(td["lower"])), "upper" => copy(_fvec_r(td["upper"])),
                                     "independence" => copy(qg))
    end
    function p_cond(c, box)
        if x["conditional"] === nothing || length(x["conditional"]) == 0
            data["conditional"] = SimLev.RFrame("regime" => String[], "pearson" => Float64[], "lambda_lower" => Float64[])
            return
        end
        cn = condition isa AbstractString ? condition : collect(keys(x["conditional"]))[Int(condition)]
        ct = x["conditional"][cn]
        sel = findall(==(pn[i]), ct["pair"])
        lo = haskey(ct, "pearson_lo") ? _fvec_r(ct["pearson_lo"])[sel] : nothing
        hi = haskey(ct, "pearson_hi") ? _fvec_r(ct["pearson_hi"])[sel] : nothing
        _grid_bars!(c, box, collect(ct["regime"])[sel], _fvec_r(ct["pearson"])[sel]; lo = lo, hi = hi,
                    pts = _fvec_r(ct["lambda_lower"])[sel], ylim = (-1.0, 1.0), title = "$(pn[i]) nach '$cn'", ylabel = "Korrelation")
        d = SimLev.RFrame("regime" => String[string(v) for v in collect(ct["regime"])[sel]], "pearson" => _fvec_r(ct["pearson"])[sel])
        lo === nothing || (d["pearson_lo"] = lo)
        hi === nothing || (d["pearson_hi"] = hi)
        d["lambda_lower"] = _fvec_r(ct["lambda_lower"])[sel]
        data["conditional"] = d
    end
    function p_scatter(c, box)
        u = _pobs(X[ab[1]]); v = _pobs(X[ab[2]]); q = Float64(x["tail_q"])
        col = [(a <= q && b <= q) ? "#B5562B" : (a > 1 - q && b > 1 - q) ? "#2C6E9B" : "#A6A6A6" for (a, b) in zip(u, v)]
        _grid_scatter!(c, box, u, v, col; rects = [(0.0, 0.0, q, q, "#B5562B"), (1 - q, 1 - q, 1.0, 1.0, "#2C6E9B")],
                       xlabel = "Rang $(ab[1])", ylabel = "Rang $(ab[2])", title = "Pseudo-Beobachtungen")
        data["scatter"] = SimLev.RFrame("u" => collect(Float64, u), "v" => collect(Float64, v))
    end
    fns = Dict("rolling" => p_roll, "tail" => p_tail, "conditional" => p_cond, "scatter" => p_scatter)
    ks = type == "overview" ? ["rolling", "tail", "conditional", "scatter"] : [type]
    svg = _grid_svg(ks, k -> ((c, box) -> fns[k](c, box)); width = width, height = height)
    return (svg, data)
end

"""
`plot.SimLevTailRegression` (SVG). Liefert `(svg, data)`; `data` je Treiber (Schlüssel = Name des
Treibers): `quantile`, `estimate`, `lower`, `upper`.
"""
function _plot_tail_regression(x; width = 900, height = 400)
    drv = x["drivers"]
    data = SimLev.RList()
    svg = _grid_svg(collect(drv), dv -> function (c, box)
        cf = x["coefficients"]
        sel = findall(==(dv), cf["term"])
        qv = _fvec_r(cf["quantile"])[sel]; est = _fvec_r(cf["estimate"])[sel]
        lo = _fvec_r(cf["lower"])[sel]; hi = _fvec_r(cf["upper"])[sel]
        _grid_lines!(c, box, [(qv, est, "#2C6E9B", "Quantilsregression")]; band = all(isnan, lo) ? nothing : (qv, lo, hi),
                     hline = [(x["ols"][dv], "#B5562B"), (0.0, "grey")], points = true, xlabel = "Quantil",
                     ylabel = "Koeffizient", title = "$(x["asset"]): Effekt von $dv")
        data[String(dv)] = SimLev.RFrame("quantile" => qv, "estimate" => est, "lower" => lo, "upper" => hi)
    end; ncol = length(drv), width = width, height = height)
    return (svg, data)
end

"""
`plot.SimLevCoVaR` (SVG). Liefert `(svg, data)`; `data`: `delta_covar` (`asset`, `date`,
`delta_covar` in % je Periode wie in `series`; Zeilen je Anlage in Zeichenreihenfolge).
"""
function _plot_covar(x; width = 800, height = 450)
    s = x["series"]
    cols = ["#2C6E9B", "#B5562B", "#3E8E5A", "#8A5BA8", "#C49A2C"]
    a = unique(s["asset"])
    series = [(_days(s["date"][s["asset"] .== aj]), _fvec_r(s["delta_covar"])[s["asset"] .== aj], cols[(j-1)%5+1], aj)
              for (j, aj) in enumerate(a)]
    svg = _grid_svg(["x"], _ -> ((c, box) -> _grid_lines!(c, box, series; dates = true, ylabel = "Delta-CoVaR (%)",
                                                          title = _sprintf("Delta-CoVaR für '%s' (q = %g)", x["system"], x["q"])));
                    width = width, height = height)
    sa = String[string(v) for v in s["asset"]]
    data = SimLev.RList("delta_covar" => SimLev.RFrame(
        "asset" => vcat([sa[sa .== aj] for aj in a]...),
        "date" => vcat([collect(Date, s["date"])[sa .== aj] for aj in a]...),
        "delta_covar" => vcat([_fvec_r(s["delta_covar"])[sa .== aj] for aj in a]...)))
    return (svg, data)
end

function __init__()
    SimLev.register_print!("SimLevDependence", _print_dependence)
    SimLev.register_print!("SimLevTailRegression", _print_tail_regression)
    SimLev.register_print!("SimLevCoVaR", _print_covar)
    SimLev.register_plot!("SimLevDependence", SimLev._plot_method(_plot_dependence, "SimLevDependence"))
    SimLev.register_plot!("SimLevTailRegression", SimLev._plot_method(_plot_tail_regression, "SimLevTailRegression"))
    SimLev.register_plot!("SimLevCoVaR", SimLev._plot_method(_plot_covar, "SimLevCoVaR"))
end

end # module

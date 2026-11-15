# Optimize – Portfolio-Optimierung und Risikozerlegung (r/R/optimize.R)
#
#   portfolio_optimize()    Minimum-Varianz, Mean-Variance, maximale Sharpe Ratio,
#                           maximale Diversifikation, Risikoparität (Risikobudgets),
#                           Hierarchical Risk Parity, minimaler CVaR/CDaR, inverse
#                           Volatilität, Gleichgewichtung; Box-Grenzen,
#                           Kovarianzschätzer (Stichprobe, Ledoit-Wolf, EWMA,
#                           Rauschfilter, Gerber), Resampling (Michaud)
#   portfolio_frontier()    Effizienzgrenze unter denselben Grenzen
#   portfolio_rolling()  Optimierung in rollierenden Fenstern → Zielgewichte für
#                           tactical_simulation()
#   portfolio_risk_contributions()    Euler-Zerlegung von Volatilität bzw. CVaR
#   portfolio_cpcv()        kombinatorische Kreuzvalidierung (CPCV)
#
# Löser ohne Zusatzpakete (Kerne in OptimizeCore): quadratische Programme auf dem beschränkten
# Simplex nach Goldfarb & Idnani (seit 1.6.6; FISTA als Rückfall), gedämpftes Newton-Verfahren für die
# Risikoparität, CVaR und CDaR als lineares Programm (seit 1.6.6),
# Clusterbaum (hclust "single") für HRP.
#
# Ergebnisobjekte: `RList` mit Klasse `SimLevOptimization`, `SimLevFrontier`,
# `SimLevCPCV`; portfolio_rolling() liefert `SimLevWeights` (RFrame, siehe
# Tactical) mit den Attributen `source`, `decision_rows`, `failed_dates` in
# `attrs(w)`. Eingaben: Renditematrix (`Matrix`, `NamedMat`, `RFrame` ohne
# `date`) oder Kursdaten (`RFrame` mit Spalte `date`); benannte Vektoren als
# `RVector`, `Dict`, `NamedTuple` oder `Pair`-Liste.
module Optimize

import ..SimLev
using ..SimLev: _match_arg, _which_max, _which_min   # util.jl (seit 1.6.1 eine Fassung)
using ..SimLev: _alloc_c, _alloc_ticks, _esc
using ..SimLev: RList, RFrame, RVector, NamedMat, NA, isna_strict
using ..SimLev: _sprintf, _fmt1, _ldsum, _colmeans, _rowsums, _mean_lgl, _unique, _setdiff, _isna, _strip_nl   # util.jl, r/rnum.jl
using Dates
using ..SimLev: chk_stop   # pruefen.jl (seit 1.6.5)

export portfolio_optimize, portfolio_frontier, portfolio_rolling, portfolio_risk_contributions, portfolio_cpcv,
       print_SimLevOptimization, print_SimLevFrontier, print_SimLevCPCV,
       plot_SimLevOptimization, plot_SimLevFrontier

const _METHODS = ["min_variance", "max_sharpe", "mean_variance", "max_diversification", "risk_parity", "hrp",
                  "min_cvar", "min_cdar", "inverse_vol", "equal"]
const _COVS = ["sample", "ledoit_wolf", "ewma", "denoise", "gerber", "gerber_a1"]
const _FREQS = ["week", "day", "month"]
const _PO_FORMALS = ["x", "assets", "method", "lower", "upper", "cov", "mu", "risk_free", "risk_aversion", "budget",
                     "alpha", "frequency", "resample", "block", "seed", "cvar_coarse"]   # cvar_coarse seit 1.6.5

# ═══════════════════════════════════════════════════════════════════════════
# kleine R-Hilfen
# ═══════════════════════════════════════════════════════════════════════════

const _sqrt = SimLev.r_sqrt            # r/rnum.jl (seit 1.6.4 statt eigener Kopie)
const _asmat = SimLev.OptimizeCore._mat   # optimize_core.jl (seit 1.6.4 statt vier gleicher Methoden)
_asvec(x::NamedMat) = Float64[v for v in vec(x.data)]
_asvec(x::RVector) = Float64[Float64(v) for v in x.values]
_asvec(x::AbstractArray) = Float64[Float64(v) for v in vec(x)]
_asvec(x::Real) = Float64[Float64(x)]

"`x %m% y` (slc-Matrixprodukt)."
# seit 1.6.4 ohne die Kopien einer Matrix{Float64} vor und nach dem Produkt: matmul liest die Eingaben nur
# (eigene Kopie) und liefert eine neue Matrix; Werte wie bisher
_mp(x, y) = (C = SimLev.SLib.matmul(_mp_in(x), _mp_in(y)); C isa Matrix{Float64} ? C : _asmat(C))
_mp_in(x) = x isa Matrix{Float64} ? x : _asmat(x)
"`drop(R %m% w)`."
_mat_vec(R, w) = vec(_mp(R, reshape(_asvec(w), :, 1)))
"`drop(t(w) %m% S %m% w)`."
function _quad(w, S)
    wv = _asvec(w)
    _mp(_mp(reshape(wv, 1, :), S), reshape(wv, :, 1))[1, 1]
end
"`stats::cov(R)` als Matrix."
_cov(R) = _asmat(SimLev.RStats.cov(_asmat(R)))
_col_means(R) = _colmeans(_asmat(R))
_cov2cor(S) = _asmat(SimLev.RStats.cov2cor(_asmat(S)))

using ..SimLev: _getel   # util.jl (seit 1.6.4 statt _getf)

"`.sl_eigen_sym(M)` (Householder + QL der C-Bibliothek slc, seit 1.6.2) → (Werte absteigend, Vektoren)."
function _eigen_sym(M)
    e = SimLev.SLib.eigen_sym(_asmat(M))
    (_asvec(_getel(e, "values")), _asmat(_getel(e, "vectors")))
end

"`stats::quantile(x, p, names = FALSE, type = 7)` (ein Wert)."
function _quantile(x, p)
    q = SimLev.RStats.quantile(_asvec(x), Float64(p); names = false, type = 7)
    q isa Real ? Float64(q) : Float64(first(q isa RVector ? q.values : q))
end

"`diag(v, N)`."
function _diagm(v, N::Int)
    vv = v isa Real ? [Float64(v)] : _asvec(v)
    D = zeros(N, N)
    for i in 1:N
        D[i, i] = vv[mod1(i, length(vv))]
    end
    D
end
_diag(S::AbstractMatrix) = Float64[S[i, i] for i in 1:min(size(S)...)]

_isnum(v) = (v isa Real && !(v isa Bool)) || v === missing

"Benannter Vektor → (Namen oder `nothing`, Werte, numerisch?)."
function _named_vec(x)
    x === nothing && return (nothing, Any[], false)
    nm, vals = if x isa RVector
        (x.names === nothing ? nothing : copy(x.names), Any[v for v in x.values])
    elseif x isa AbstractDict
        (String[string(k) for k in keys(x)], Any[v for v in values(x)])
    elseif x isa NamedTuple
        (String[string(k) for k in keys(x)], Any[v for v in values(x)])
    elseif x isa Pair
        ([string(x.first)], Any[x.second])
    elseif x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)
        (String[string(p.first) for p in x], Any[p.second for p in x])
    elseif x isa Union{AbstractString,Symbol,Real,Missing,Date}
        (nothing, Any[x])
    elseif x isa Union{AbstractArray,Tuple}
        (nothing, Any[v for v in x])
    else
        (nothing, Any[x])
    end
    (nm, vals, all(_isnum, vals))
end

_q(v) = join(("'" * string(s) * "'" for s in v), ", ")

_warn(msg) = (@warn msg; nothing)
_errmsg(e) = e isa ErrorException ? e.msg : hasproperty(e, :msg) ? string(getproperty(e, :msg)) : sprint(showerror, e)

# Warnung SimLevBoundsPercent: Aufrufer können sie abfangen (R: withCallingHandlers);
# der Handler gilt je Aufgabe (task-lokal, thread-sicher für RParallel)
const _BOUNDS_KEY = :SimLev_Optimize_bounds_handler
function _warn_bounds(msg)
    tls = current_task().storage
    h = tls === nothing ? nothing : get(tls, _BOUNDS_KEY, nothing)
    (h === nothing || h(msg)) && _warn(msg)
    nothing
end
_with_bounds_handler(f, h) = task_local_storage(f, _BOUNDS_KEY, h)

# ═══════════════════════════════════════════════════════════════════════════
# Renditen, Prüfungen
# ═══════════════════════════════════════════════════════════════════════════

_has_date(x) = x isa RFrame && haskey(x, "date")

"Seit 1.6.4 wie R: `x` als NamedTuple, Dict oder Paar-Vektor ist keine Tabelle bzw. Matrix."
function _opt_no_list(@nospecialize(x))
    (x isa NamedTuple || (x isa AbstractDict && !(x isa RList)) || (x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x))) &&
        chk_stop("c.m_opt_returns")
    return x
end

"""Eingabe `x` und `assets` der Optimierungsfunktionen (seit 1.6.4; R `.opt_check_x`): `assets` `nothing`
oder Namen ohne NA, doppelte und "date"; bei Kursdaten Datumsspalte kein Faktor und die Anlagen als Zahlenspalten; bei
einer Renditetabelle nur Zahlenspalten. Ergebnis: `assets` als `Vector{String}` oder `nothing`."""
function _opt_check_x(@nospecialize(x), assets, fn)
    D = SimLev.Dependence
    assets = D._e4_names(assets, fn, "assets"; null_ok = true)
    if _has_date(x)
        SimLev.chk_col_nofactor(x, "date", fn)
        if assets !== nothing
            SimLev.chk_cols(x, assets, fn)
            for a in assets
                D._e4_numcol(x, a, fn)
            end
        end
    elseif x isa RFrame
        for a in (assets === nothing ? names(x) : assets)
            a in names(x) && D._e4_numcol(x, a, fn)
        end
    end
    return assets
end

_isnum_col(c) = eltype(c) <: Union{Missing,Real} && !(nonmissingtype(eltype(c)) <: Bool) && nonmissingtype(eltype(c)) !== Union{}

"Interne Renditen mit ppy (R-Klasse `SimLevOptReturns`, für portfolio_cpcv)."
_opt_returns_obj(A, cn, ppy) = RList("R" => NamedMat(A; colnames = cn), "ppy" => ppy; class = "SimLevOptReturns")

"`.opt_returns`: Periodenrenditen (einfach) → (R = Matrix, cn, ppy, dates)."
function _opt_returns(x, assets = nothing, frequency = "week")
    assets isa AbstractString && (assets = [assets])
    if x isa RList && SimLev.inherits(x, "SimLevOptReturns")
        M = x["R"]
        A = _asmat(M)
        cn = M isa NamedMat ? copy(M.colnames) : ["A$j" for j in 1:size(A, 2)]
        if assets !== nothing
            ix = [findfirst(==(String(a)), cn) for a in assets]
            A = A[:, ix]
            cn = String[String(a) for a in assets]
        end
        return (R = A, cn = cn, ppy = Float64(x["ppy"]), dates = nothing)
    end
    if _has_date(x)
        if assets === nothing
            assets = String[k for k in names(x) if k != "date" && _isnum_col(x[k])]
        end
        assets = String[String(a) for a in assets]
        rd = SimLev.Dependence._dep_returns(x, assets, nothing, frequency)
        # seit 1.6.5: letzter Abstand < halber mittlerer Abstand → letzte
        # (angebrochene) Periode fällt aus ppy, Mittelwert und Kovarianz (R .opt_returns)
        if SimLev.nrow(rd) >= 3
            d0 = SimLev.DataPrep._to_date(rd["date"], "date")
            g = Float64[Dates.value(d0[i + 1] - d0[i]) for i in 1:(length(d0) - 1)]
            _DROP_PARTIAL[] && g[end] < 0.5 * (sum(g) / length(g)) && (rd = SimLev.rows(rd, 1:(SimLev.nrow(rd) - 1)))
        end
        nr = SimLev.nrow(rd)
        L = zeros(nr, length(assets))
        for (j, a) in enumerate(assets)
            _opt_num_col!(L, j, rd[a], nr)   # Spalte j aus rd[a] (missing → NA)
        end
        A = SimLev.RLibm.expm1(L)
        A = reshape(A, nr, length(assets))
        dd = SimLev.DataPrep._to_date(rd["date"], "date")
        ppy = nr == 0 ? NaN : Float64(nr - 1) / (Float64(Dates.value(dd[nr] - dd[1])) / 365.25)
        return (R = A, cn = assets, ppy = ppy, dates = dd)
    end
    cn = nothing
    isnum = true
    if x isa RFrame
        cn = names(x)
        cols = [x[k] for k in cn]
        isnum = all(_isnum_col, cols)                       # seit 1.6.4 ohne Wahrheitswerte (wie R)
        Araw = isnum ? _opt_num_cols(cols, SimLev.nrow(x)) : Any[c[i] for i in 1:SimLev.nrow(x), c in cols]
    elseif x isa NamedMat
        cn = x.colnames === nothing ? nothing : copy(x.colnames)
        Araw = x.data
    elseif x isa AbstractMatrix
        Araw = x
    elseif x isa AbstractVector
        Araw = reshape(collect(x), :, 1)
    else
        chk_stop("c.m_opt_returns")
    end
    if !(Araw isa AbstractMatrix{<:Real}) || eltype(Araw) <: Bool
        isnum = all(_isnum, Araw)                            # seit 1.6.4 ohne Wahrheitswerte (wie R)
    end
    cn === nothing && (cn = String["A$j" for j in 1:size(Araw, 2)])
    if assets !== nothing
        assets = String[String(a) for a in assets]
        miss = _setdiff(assets, cn)
        isempty(miss) || error(SimLev.chk_msg("m.dep_returns", join(miss, ", ")))
        Araw = Araw[:, [findfirst(==(a), cn) for a in assets]]
        cn = assets
    end
    isnum || chk_stop("c.m_opt_returns")
    A = Float64[v === missing ? NA : Float64(v) for v in Araw]
    A = reshape(A, size(Araw))
    _opt_check_finite(A, cn)
    ok = [!any(isnan, @view A[i, :]) for i in 1:size(A, 1)]
    ppy = frequency == "day" ? 252.0 : frequency == "week" ? 52.0 : 12.0
    (R = A[ok, :], cn = cn, ppy = ppy, dates = nothing)
end

"""Zahlenspalten eines Rahmens als Matrix (seit 1.6.3 spaltenweise mit Funktionsgrenze je Spaltentyp; bis 1.6.2 eine
Komprehension über Zeilen und Spalten mit Laufzeit-Dispatch je Zelle; gleiche Werte, Fehler in derselben Zellfolge)."""
function _opt_num_cols(cols, n::Int)
    A = Matrix{Float64}(undef, n, length(cols))
    for (j, c) in enumerate(cols)
        _opt_num_col!(A, j, c, n)
    end
    return A
end
function _opt_num_col!(A::Matrix{Float64}, j::Int, c::AbstractVector, n::Int)
    for i in 1:n
        v = c[i]
        A[i, j] = v === missing ? NA : Float64(v)
    end
    return nothing
end

"`.opt_check_finite`: unendliche Renditen mit Spalte und Zeile melden."
function _opt_check_finite(A, cn)
    pos = Tuple{Int,Int}[]
    for j in 1:size(A, 2), i in 1:size(A, 1)
        isinf(A[i, j]) && push!(pos, (j, i))
    end
    isempty(pos) && return nothing
    cols = _unique([cn[j] for (j, _) in pos])
    j0 = pos[1][1]
    first_ = minimum(i for (j, i) in pos if j == j0)
    error(SimLev.chk_msg("m.opt_check_finite", _q(cols), length(pos), first_))
end

"`.opt_check_alpha`: Tail-Wahrscheinlichkeit als Anteil in (0, 0.5]."
function _opt_check_alpha(alpha, fn)
    _, vals, isnum = _named_vec(alpha)
    one = isnum && length(vals) == 1 && !_isna(vals[1]) && isfinite(Float64(vals[1]))
    one && Float64(vals[1]) > 0 && Float64(vals[1]) <= 0.5 && return nothing
    # seit 1.6.4 ohne den Wert, Hinweise wertfrei (wie 12)
    hint = ""
    if one && !(alpha isa SimLev.RFmt.RFactor)
        a = Float64(vals[1])
        if a >= 1
            hint = " - als Anteil angeben (Prozentangaben durch 100 teilen)"
        elseif a > 0.5
            hint = " - gemeint ist der Tail-Anteil, nicht das Konfidenzniveau (alpha = 1 - Konfidenzniveau)"
        end
    end
    chk_stop("e.alpha_anteil", fn, hint)   # seit 1.6.5 aus der Tabelle
end

"`.opt_bounds`: Skalar, benannter oder positionsweiser Vektor → Wert je Anlage."
function _opt_bounds(b, nm, default, what = "upper")
    names_, vals, isnum = _named_vec(b)
    if !isnum || isempty(vals) || any(_isna, vals) || b isa SimLev.RFmt.RFactor || b isa AbstractMatrix
        chk_stop("c.m_opt_bounds", what)   # seit 1.6.4 ohne Wert
    end
    v = Float64[Float64(x) for x in vals]
    N = length(nm)
    if names_ === nothing
        length(v) == 1 && return fill(v[1], N)
        length(v) == N && return v
        error(SimLev.chk_msg("m.opt_bounds", what, length(v), N))
    end
    unk = _setdiff(names_, nm)
    isempty(unk) || error(SimLev.chk_msg("m.opt_bounds_2", what, _q(unk), join(nm, ", ")))
    out = fill(Float64(default), N)
    for (k, x) in zip(names_, v)
        out[findfirst(==(k), nm)] = x
    end
    out
end

"`.opt_check_bounds`: Unter- und Obergrenzen prüfen (Long-only, erfüllbar)."
function _opt_check_bounds(lower, upper, nm)
    lo = _opt_bounds(lower, nm, 0.0, "lower")
    hi = _opt_bounds(upper, nm, 1.0, "upper")
    hi[hi .== Inf] .= 1.0
    if any(>(1), hi)
        big = findall(>(1), hi)
        fb = _fmt1(hi[big])
        _warn_bounds(SimLev.chk_msg("m.opt_check_bounds_2", join(("$(nm[i]) = $s" for (i, s) in zip(big, fb)), ", ")))   # seit 1.6.6 aus der Tabelle
    end
    any(<(0), lo) && chk_stop("c.m_opt_check_bounds")   # seit 1.6.4 ohne Wert
    slo = _ldsum(lo)
    shi = _ldsum(hi)
    if slo > 1 + 1e-12 || shi < 1 - 1e-12 || any(lo .> hi)
        error(SimLev.chk_msg("m.opt_check_bounds", slo, shi))
    end
    (lo, hi)
end

"`.opt_flat`: Anlagen ohne Schwankung."
_opt_flat(S, nm) = String[nm[i] for i in eachindex(nm) if _sqrt(max(S[i, i], 0.0)) <= 1e-10]

"`.opt_check_cov` (seit 1.6.5): Kovarianz nicht darstellbar -> Meldung."
function _opt_check_cov(S, nm)
    all(isfinite, S) && return nothing
    bad = String[nm[j] for j in eachindex(nm) if !all(isfinite, view(S, :, j))]
    SimLev.chk_stop("c.cov_ueberlauf", "x", join(["'" * a * "'" for a in bad], ", "))
end

# Hinweis zu cov = "ledoit_wolf" (seit 1.6.5); in portfolio_rolling aus (R/Python: nur Gewichte je Fenster)
const _LW_HINT = Ref(true)
# angebrochene letzte Periode weglassen (seit 1.6.5); in portfolio_rolling aus (R/Python: Fensterrenditen
# .roll_returns ohne diese Regel)
const _DROP_PARTIAL = Ref(true)
function _opt_lw_hint(A, fn)
    (size(A, 2) < 2 || size(A, 1) < 2) && return nothing
    v = _diag(SimLev.RStats.cov(A))
    if all(isfinite, v) && maximum(v) > 100 * minimum(v)
        println(SimLev.RParallel.r_stderr(), SimLev.chk_msg("c.lw_hinweis", fn))
    end
    nothing
end

"`.front_best` (seit 1.6.5): Punkt \"Max. Sharpe\" mit Gleichstandsregel (höchste Rendite)."
function _front_best(f)
    sh = _asvec(f["sharpe"])
    ok = .!isnan.(sh)
    any(ok) || return 0
    mx = maximum(sh[ok])
    cand = [i for i in eachindex(sh) if ok[i] && sh[i] >= mx - 1e-9 * abs(mx)]
    er = _asvec(f["expected_return"])
    cand[something(_which_max(er[cand]), 0)]
end
function _front_flat(f)
    sh = filter(!isnan, _asvec(f["sharpe"]))
    length(sh) <= 1 && return false
    mx = maximum(sh)
    all(>=(mx - 1e-9 * abs(mx)), sh)
end

# ═══════════════════════════════════════════════════════════════════════════
# Kovarianzschätzer
# ═══════════════════════════════════════════════════════════════════════════

function _psd(M, N)
    vals, V = _eigen_sym(M)
    D = _diagm(Float64[isnan(v) ? v : max(v, 1e-12) for v in vals], N)
    M2 = _mp(_mp(V, D), permutedims(V))
    (M2 .+ permutedims(M2)) ./ 2
end

"`.opt_cov` auf einer Matrix (Float64)."
function _opt_cov_m(R::Matrix{Float64}, type::String)
    S = _cov(R)
    Tn, N = size(R)
    (type == "sample" || N < 2) && return S
    if type == "ledoit_wolf"
        cm = _colmeans(R)
        X = R .- reshape(cm, 1, :)
        S1 = _asmat(SimLev.SLib.crossprod(X)) ./ Tn
        m = _ldsum(_diag(S1)) / N
        dm = _diagm(m, N)
        nrm(Am) = (a = vec(Am); _ldsum(a .* a) / N)
        d2 = nrm(S1 .- dm)
        acc = Vector{Float64}(undef, Tn)
        # seit 1.6.3 ohne tcrossprod-Matrix und Kopien je Zeile: dieselben Operationen je Element (sl_tcrossprod rechnet
        # 0.0 + x_i x_j in double), dieselbe Summe in long double über vec() in Spaltenfolge
        buf = Vector{Float64}(undef, N * N)
        for t in 1:Tn
            k = 0
            for j in 1:N
                xj = X[t, j]
                for i in 1:N
                    k += 1
                    d = (0.0 + X[t, i] * xj) - S1[i, j]
                    buf[k] = d * d
                end
            end
            acc[t] = _ldsum(buf) / N
        end
        b2 = min(d2, _ldsum(acc) / (Float64(Tn) * Float64(Tn)))
        a2 = d2 - b2
        d2 > 0 || SimLev.chk_stop("e4.lw")                     # keine neue Rechnung
        Sh = (b2 / d2) .* dm .+ (a2 / d2) .* S1
        return Sh .* Tn ./ (Tn - 1)
    end
    if type == "ewma"
        hl = min(52.0, max(5.0, Tn / 4))
        lam = SimLev.r_pow(0.5, 1 / hl)
        w = Float64[SimLev.r_pow(lam, Float64(k)) for k in (Tn-1):-1:0]
        w = w ./ _ldsum(w)
        mu = Float64[_ldsum(R[:, j] .* w) for j in 1:N]
        X = R .- reshape(mu, 1, :)
        Xs = X .* sqrt.(w)
        C = _asmat(SimLev.SLib.crossprod(Xs)) ./ (1 - _ldsum(w .* w))
        return _psd(C, N)
    end
    sd = Float64[_sqrt(v) for v in _diag(S)]
    if type == "denoise"
        pos = sd .> 0
        if !all(pos)
            out = S .* 0
            if any(pos)
                ix = findall(pos)
                out[ix, ix] = _opt_cov_m(R[:, ix], "denoise")
            end
            return out
        end
        C = _cov2cor(S)
        vals, V = _eigen_sym(C)
        q = 1 + sqrt(N / Tn)
        lmax = q * q
        noise = vals .< lmax
        if count(noise) > 1
            vals[noise] .= SimLev.r_mean(vals[noise])
        end
        C2 = _mp(_mp(V, _diagm(vals, N)), permutedims(V))
        C2 = _cov2cor(C2)
        return _psd(C2 .* (sd .* permutedims(sd)), N)
    end
    # Gerber-Statistik (Schwelle sd / 2): seit 1.6.6 "gerber" nach Gerber et al.
    # (2022), Gleichung A-3: (n_c - n_d) / (T - n_NN), Eigenwertkorrektur nur als Sicherung; "gerber_a1" bisherige
    # Form (n_c - n_d) / (n_c + n_d) mit Eigenwertkorrektur (bis 1.6.5 "gerber")
    H = 0.5 .* sd
    Upb = R .>= reshape(H, 1, :)
    Dnb = R .<= reshape(-H, 1, :)
    Up = Float64.(Upb)
    Dn = Float64.(Dnb)
    cp(A, B) = _asmat(SimLev.SLib.crossprod(A, B))    # ganzzahlige Zählungen (slc-Kreuzprodukt, exakt)
    Uu = cp(Up, Up)
    Dd = cp(Dn, Dn)
    Ud = cp(Up, Dn)
    nc = Uu .+ Dd
    nd = Ud .+ permutedims(Ud)
    if type == "gerber_a1"
        G = Float64[nc[i, j] + nd[i, j] > 0 ? (nc[i, j] - nd[i, j]) / (nc[i, j] + nd[i, j]) : 0.0 for i in 1:N, j in 1:N]
        for i in 1:N
            G[i, i] = 1.0
        end
        return _psd(G .* (sd .* permutedims(sd)), N)
    end
    Mid = Float64.(.!(Upb .| Dnb))
    den = size(R, 1) .- cp(Mid, Mid)
    G = Float64[den[i, j] > 0 ? (nc[i, j] - nd[i, j]) / den[i, j] : 0.0 for i in 1:N, j in 1:N]
    for i in 1:N
        G[i, i] = 1.0
    end
    M = G .* (sd .* permutedims(sd))
    ev = _asvec(_getel(SimLev.SLib.eigen_sym(M; only_values = true), "values"))
    (any(isnan, ev) || minimum(ev) < 1e-12) ? _psd(M, N) : M
end

"""
    _opt_cov(R, type = "sample")

`.opt_cov`: Kovarianzschätzer `"sample"`, `"ledoit_wolf"`, `"ewma"`,
`"denoise"`, `"gerber"` oder `"gerber_a1"` (Matrix bzw. `NamedMat` mit den Spaltennamen).
"""
function _opt_cov(R, type = "sample")
    type = _match_arg(type, _COVS)
    S = _opt_cov_m(_asmat(R), type)
    cn = R isa NamedMat ? R.colnames : nothing
    cn === nothing ? S : NamedMat(S; rownames = cn, colnames = cn)
end

# ═══════════════════════════════════════════════════════════════════════════
# Löser
# ═══════════════════════════════════════════════════════════════════════════

_proj_capped_simplex(v, lo, hi) = SimLev.OptimizeCore.proj_box_simplex(v, lo, hi)

"`.qp_simplex`: min 0.5 w'Qw + c'w auf dem beschränkten Simplex; seit 1.6.6 mit L = NaN:
Goldfarb-Idnani im Kern, nur bei nicht positiv definitem Q FISTA wie bisher (L im Kern bestimmt)."
function _qp_simplex(Q, cvec, lo, hi, w0 = nothing; maxit = 20000, tol = 1e-12)
    Qm = _asmat(Q)
    N = size(Qm, 2)
    w0 = w0 === nothing ? fill(1 / N, N) : w0
    SimLev.OptimizeCore.qp_box_simplex(Qm, cvec, lo, hi, w0, NaN, Int(maxit), tol)
end

"`.risk_parity`: Risikobudgets (Spinu 2013, gedämpftes Newton)."
function _risk_parity(S, b)
    S = _asmat(S)
    b = _asvec(b)
    N = size(S, 2)
    y = 1 ./ sqrt.(_diag(S))
    y = y ./ _ldsum(y)
    f(z) = 0.5 * _quad(z, S) - _ldsum(b .* SimLev.RLibm.log(z))
    for _ in 1:200
        g = _mat_vec(S, y) .- b ./ y
        H = S .+ _diagm(b ./ (y .* y), N)
        dx = _asvec(SimLev.SLib.solve_spd(H, g))   # H symmetrisch positiv definit
        step = 1.0
        fy = all(>(0), y) ? f(y) : nothing          # seit 1.6.4 einmal je Schritt; y > 0: ohne Meldung
        while true
            yn = y .- step .* dx
            cond = any(<=(0), yn) ? true : f(yn) > (fy === nothing ? f(y) : fy) - 1e-4 * step * _ldsum(g .* dx)
            cond || break
            step = step / 2
            step < 1e-12 && break
        end
        y = y .- step .* dx
        maximum(abs.(dx .* step)) < 1e-14 && break
    end
    y ./ _ldsum(y)
end

function _hclust_order(Dm; dist::Bool = false)
    h = SimLev.RStats.hclust(dist ? SimLev.RStats.dist(Dm) : SimLev.RStats.as_dist(Dm), "single")
    Int[Int(v) for v in _getel(h, "order")]
end

"`.hrp`: Hierarchical Risk Parity (Lopez de Prado 2016)."
function _hrp(S)
    S = _asmat(S)
    N = size(S, 2)
    N == 1 && return [1.0]
    C = _cov2cor(S)
    Dm = (1 .- C) ./ 2
    Dm[Dm .< 0] .= 0.0
    # seit 1.6.5: Baum auf dem euklidischen Abstand der Spalten von d (Lopez de Prado 2016, Stufe 1)
    ordv = _hclust_order(sqrt.(Dm); dist = true)
    w = ones(N)
    clusters = [ordv]
    function cv(ix)
        s = S[ix, ix]
        iv = 1 ./ _diag(s)
        iv = iv ./ _ldsum(iv)
        _quad(iv, s)
    end
    while !isempty(clusters)
        nxt = Vector{Vector{Int}}()
        for cl in clusters
            length(cl) > 1 || continue
            h = div(length(cl), 2)
            c1 = cl[1:h]
            c2 = cl[(h+1):end]
            v1 = cv(c1)
            v2 = cv(c2)
            a = 1 - v1 / (v1 + v2)
            w[c1] = w[c1] .* a
            w[c2] = w[c2] .* (1 - a)
            push!(nxt, c1, c2)
        end
        clusters = nxt
    end
    w ./ _ldsum(w)
end

"`.min_cvar`: minimaler CVaR; seit 1.6.6 exaktes lineares Programm im Kern, nur im Rückfall geglättet (FISTA)."
function _min_cvar(R, alpha, lo, hi, coarse::Bool = true)
    R = _asmat(R)
    N = size(R, 2)
    sc = SimLev.r_sd(vec(R))
    w = _proj_capped_simplex(fill(1 / N, N), lo, hi)
    zeta = _quantile(.-_mat_vec(R, w), 1 - alpha)
    # seit 1.6.5: ohne grobe Vorstufe mit coarse = false; Warnung an der Schrittgrenze
    x = SimLev.OptimizeCore.min_cvar_core(R, alpha, lo, hi, w, zeta, coarse ? [sc * 0.05, sc * 0.005] : [sc * 0.005], 2000)
    x[N + 1] != 0 && _warn(SimLev.chk_msg("c.cvar_grenze", "min_cvar", 2000))
    x[1:N]
end

"`.cdar_hist`: CDaR der kumulierten, nicht aufgezinsten Rendite."
function _cdar_hist(r, alpha)
    rv = _asvec(r)
    C = vcat(0.0, SimLev.r_cumsum(rv))
    D = (SimLev.RBase.r_cummax(C) .- C)[2:end]
    v = _quantile(D, 1 - alpha)
    SimLev.r_mean(D[D .>= v])
end

_min_cdar(R, alpha, lo, hi, iters = 3000) = SimLev.OptimizeCore.min_cdar_core(_asmat(R), alpha, lo, hi, Int(iters))

"`.cvar_hist`: historischer CVaR (Verlust positiv)."
function _cvar_hist(r, alpha)
    L = .-_asvec(r)
    v = _quantile(L, 1 - alpha)
    SimLev.r_mean(L[L .>= v])
end

# ═══════════════════════════════════════════════════════════════════════════
# Kern
# ═══════════════════════════════════════════════════════════════════════════

"`.opt_core`: ein Optimierungsschritt auf einer Renditematrix."
function _opt_core(A::Matrix{Float64}, nm, method, lo, hi, cov_type, mu, risk_free, risk_aversion, budget, alpha, ppy;
                   scache = nothing, cvar_coarse::Bool = true)
    N = size(A, 2)
    S = _opt_cov_m(A, cov_type) .* ppy
    _opt_check_cov(S, nm)
    # seit 1.6.3: Kovarianz für _opt_summary auf derselben Matrix (B-jl-3; reine Funktion, eine Kopie)
    scache === nothing || (scache[] = (A, cov_type, ppy, copy(S)))
    m = mu === nothing ? _colmeans(A) .* ppy : mu ./ 100
    function mu_miss()
        any(isnan, m) && error(SimLev.chk_msg("c.m_mu_miss", method, _q(nm[isnan.(m)])))
    end
    rf = Ref(Float64(risk_free) / 100)
    sharpe_of(w, mm) = (_ldsum(w .* mm) - rf[]) / _sqrt(_quad(w, S))
    # seit 1.6.6 ein quadratisches Programm nach Cornuéjols & Tütüncü (2007) im Kern (R best_sharpe); nur wenn es
    # nicht lösbar ist oder die Kovarianz nicht positiv definit ist, die Suche wie bis 1.6.5
    function best_sharpe(mm)
        wq = SimLev.OptimizeCore.qp_max_ratio(S, mm, rf[], lo, hi)
        any(isnan, wq) || return wq
        lg = _asvec(SimLev.RStats.seq_len_out(SimLev.RLibm.log(500.0), SimLev.RLibm.log(0.05), 30))
        ws = Vector{Vector{Float64}}()
        prev = nothing
        for k in eachindex(lg)
            push!(ws, _qp_simplex(SimLev.RLibm.exp(lg[k]) .* S, .-mm, lo, hi, prev; tol = 1e-10))
            prev = ws[k]
        end
        sh = Float64[sharpe_of(w, mm) for w in ws]
        k = something(_which_max(sh), 0)
        # seit 1.6.5 (a): Raster am Rand je Faktor 10 verlängern (R best_sharpe)
        if k == 1 || k == length(lg)
            lg = Float64[v for v in lg]
            md = maximum(_diag(S))
            up = k == 1
            while true
                x = up ? lg[1] + SimLev.RLibm.log(10.0) : lg[end] - SimLev.RLibm.log(10.0)
                ex = SimLev.RLibm.exp(x)
                if !isfinite(md) || ex * md > 1e12 || ex * md < 1e-12
                    _warn(SimLev.chk_msg("c.sharpe_rand", method))
                    break
                end
                w0n = up ? ws[1] : ws[end]
                wn = _qp_simplex(ex .* S, .-mm, lo, hi, w0n; tol = 1e-10)
                sn = sharpe_of(wn, mm)
                s0 = up ? sh[1] : sh[end]
                if up
                    pushfirst!(lg, x); pushfirst!(ws, wn); pushfirst!(sh, sn)
                else
                    push!(lg, x); push!(ws, wn); push!(sh, sn)
                end
                sn > s0 || break
            end
            k = something(_which_max(sh), 0)
        end
        a = lg[min(length(lg), k + 1)]
        b = lg[max(1, k - 1)]
        w0 = ws[k]
        fx(x) = (w = _qp_simplex(SimLev.RLibm.exp(x) .* S, .-mm, lo, hi, w0; tol = 1e-11); (w, sharpe_of(w, mm)))
        gr = (sqrt(5) - 1) / 2
        x1 = b - gr * (b - a)
        x2 = a + gr * (b - a)
        f1 = fx(x1)
        f2 = fx(x2)
        for _ in 1:25
            if f1[2] > f2[2]
                b = x2; x2 = x1; f2 = f1; x1 = b - gr * (b - a); f1 = fx(x1)
            else
                a = x1; x1 = x2; f1 = f2; x2 = a + gr * (b - a); f2 = fx(x2)
            end
        end
        cand = [ws[k], f1[1], f2[1]]
        cand[something(_which_max([sh[k], f1[2], f2[2]]), 0)]
    end
    default_bounds = all(==(0), lo) && all(==(1), hi)
    if method in ("inverse_vol", "risk_parity", "hrp") && N > 1
        fl = _opt_flat(S, nm)
        isempty(fl) || error(SimLev.chk_msg("c.m_fx", method, _q(fl)))
    end
    w = if method == "equal"
        default_bounds || _warn(SimLev.chk_msg("c.m_fx_2"))
        fill(1 / N, N)
    elseif method == "inverse_vol"
        default_bounds || _warn(SimLev.chk_msg("c.m_fx_3"))
        if N == 1                                   # seit 1.6.5 eine Anlage: 1
            [1.0]
        else
            v = 1 ./ sqrt.(_diag(S))
            v ./ _ldsum(v)
        end
    elseif method == "min_variance"
        _qp_simplex(S, zeros(N), lo, hi)
    elseif method == "mean_variance"
        mu_miss()
        _qp_simplex(risk_aversion .* S, .-m, lo, hi)
    elseif method == "max_sharpe"
        mu_miss()
        best_sharpe(m)
    elseif method == "max_diversification"
        rf[] = 0.0
        best_sharpe(sqrt.(_diag(S)))
    elseif method == "risk_parity"
        default_bounds || _warn(SimLev.chk_msg("c.m_fx_4"))
        bb = if budget === nothing
            fill(1 / N, N)
        else
            v = _opt_bounds(budget, nm, 0.0, "budget")
            (any(<(0), v) || _ldsum(v) <= 0) && chk_stop("c.m_fx_5")
            v ./ _ldsum(v)
        end
        # seit 1.6.5: eine Anlage 1; Budget 0 = Gewicht 0, Risikoparität über die übrigen
        if N == 1
            [1.0]
        elseif all(>(0), bb)
            _risk_parity(S, bb)
        else
            pos = findall(>(0), bb)
            wr = zeros(N)
            if length(pos) == 1
                wr[pos] .= 1.0
            else
                bp = bb[pos]
                wr[pos] = _risk_parity(S[pos, pos], bp ./ _ldsum(bp))
            end
            wr
        end
    elseif method == "hrp"
        default_bounds || _warn(SimLev.chk_msg("c.m_fx_6"))
        _hrp(S)
    elseif method == "min_cvar"
        _min_cvar(A, alpha, lo, hi, cvar_coarse)
    elseif method == "min_cdar"
        _min_cdar(A, alpha, lo, hi)
    else
        error(SimLev.chk_msg("m.fx", method))
    end
    w = Float64[abs(v) < 1e-12 ? 0.0 : v for v in w]
    w ./ _ldsum(w)
end

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_optimize
# ═══════════════════════════════════════════════════════════════════════════

"""
    portfolio_optimize(x; assets = nothing, method = "min_variance", lower = 0, upper = 1,
                       cov = "sample", mu = nothing, risk_free = 0, risk_aversion = 4,
                       budget = nothing, alpha = 0.05, frequency = "week", resample = 0,
                       block = nothing, seed = nothing, cvar_coarse = true)

Portfolio optimieren (Long-only, Summe 1, optionale Grenzen je Anlage).

Bestimmt Gewichte für ein Long-only-Portfolio (Summe 1) mit optionalen Grenzen je Anlage aus historischen
Periodenrenditen. Eingabe ist entweder ein Tabelle (RFrame) mit Kursen oder eine fertige Renditematrix;
Ergebnis sind Gewichte, Kennzahlen und Risikobeiträge.

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus, keine Renditen) oder numerische
  Matrix bzw. Tabelle (RFrame) ohne `date` mit einfachen Periodenrenditen als Anteil (Zeilen = Perioden,
  Spalten = Anlagen; ohne Spaltennamen `A1`, `A2`, ...).
- `assets`: Zeichenvektor der zu verwendenden Spalten. `nothing` (Standard) = alle numerischen Spalten außer
  `date` bzw. alle Spalten der Matrix.
- `method`: Verfahren (siehe Tabelle oben): `"min_variance"` (Standard), `"max_sharpe"`, `"mean_variance"`,
  `"max_diversification"`, `"risk_parity"`, `"hrp"`, `"min_cvar"`, `"min_cdar"`, `"inverse_vol"` oder
  `"equal"`. `risk_parity`, `hrp`, `inverse_vol` und `equal` ignorieren `lower`/`upper` (mit Warnung, wenn
  andere als die Standardgrenzen angegeben sind). `risk_parity`, `hrp` und `inverse_vol` brechen bei Anlagen
  ohne Schwankung (Volatilität 0, z. B. Geldmarkt mit festem Zins) mit Fehler ab; seit 1.6.5 erhält eine
  einzige Anlage in allen Verfahren das Gewicht 1 (ohne Schwankung mit dem Hinweis "Portfolio ohne
  Schwankung"). Suchen `max_sharpe` und `max_diversification` entlang der Effizienzgrenze (seit 1.6.6 nur noch,
  wenn ihr quadratisches Programm nicht lösbar ist), wird der Suchbereich der Risikoaversion (0,05 bis 500) seit
  1.6.5 verlängert, wenn das Optimum am Rand liegt (sehr ruhige Anlagen, sehr kleine Prämie).
- `lower`, `upper`: Unter- und Obergrenzen der Gewichte als Anteil (0.6 = 60 %): Skalar für alle Anlagen,
  benannter Vektor (nicht genannte Anlagen erhalten 0 bzw. 1; unbekannte Namen sind ein Fehler) oder
  unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge der Spalten; andere Längen sind ein
  Fehler). Standard 0 und 1. Keine NA; `lower` >= 0 (Long-only). Erforderlich ist sum(lower) <= 1 <=
  sum(upper) und lower <= upper. `Inf` in `upper` bedeutet keine Obergrenze und wird als 1 geführt (auch in
  `bounds`); andere Obergrenzen > 1 wirken ebenfalls wie 1, erzeugen aber eine Warnung (vermutlich Prozent
  statt Anteil, z. B. 26 statt 0.26).
- `cov`: Kovarianzschätzer: `"sample"` (Standard, Stichprobe), `"ledoit_wolf"` (Schrumpfung auf skalierte
  Einheitsmatrix, Ledoit & Wolf 2004), `"ewma"` (exponentiell gewichtet, Halbwertszeit ein Viertel der
  Stichprobe, 5 bis 52 Perioden), `"denoise"` (Marchenko-Pastur-Rauschfilter, Laloux et al. 1999) oder
  `"gerber"` (Gerber-Statistik, Gerber et al. 2022) oder `"gerber_a1"` (seit 1.6.6; bis 1.6.5 `"gerber"`).
  `"ledoit_wolf"` rechnet wie Ledoit & Wolf (2004) und bezieht die geschrumpfte Matrix auf den Teiler T - 1 der
  Stichprobenkovarianz, also mit dem Faktor T/(T - 1) gegenüber der Form mit Teiler T (etwa in scikit-learn); bei
  T = 104 sind die Varianzen so rund 1 % größer. Die Gewichte von `min_variance`, `max_sharpe` und `risk_parity`
  hängen davon nicht ab, `mean_variance` und die ausgewiesene Volatilität leicht.
  `"ledoit_wolf"` eignet sich für Anlagen ähnlicher
  Schwankung: das Ziel (mittlere Varianz mal Einheitsmatrix) hebt die Varianz ruhiger Anlagen an (z. B.
  Geldmarkt neben Aktien) und verschiebt die Gewichte; unterscheiden sich die Stichprobenvarianzen um mehr als
  das 100-Fache, kommt ein Hinweis. `"gerber"` zählt gemeinsame Bewegungen über der Schwelle 0,5
  Standardabweichungen; die Schwelle hängt an der gewöhnlichen Standardabweichung, ein einzelner großer
  Ausreißer kann die Korrelation einer Anlage deshalb stark verzerren (robust nur gegen kleine Bewegungen).
  Seit 1.6.6 rechnet `"gerber"` die Form, die die Autoren verwenden (Gleichung A-3): (n_c - n_d) / (T - n_NN) mit
  n_NN = Perioden, in denen beide Renditen innerhalb der Schwelle liegen; sie ist positiv semidefinit. Die bisherige
  Form (n_c - n_d) / (n_c + n_d) (Gleichung A-1) bleibt als `"gerber_a1"` wählbar; sie ist bei vielen Anlagen oft
  nicht positiv semidefinit, und ihre Eigenwertkorrektur kann die Matrix deutlich verschieben (min_variance-Gewichte
  bis 14 Prozentpunkte anders als mit A-3).
  `"denoise"` setzt alle Eigenwerte unter der Marchenko-Pastur-Grenze (1 + √(N/T))^2 gleich; die Grenze gilt
  für viele Anlagen, bei wenigen Anlagen (z. B. 2 oder 3) löscht sie auch echte Korrelationen (bei N = 2 gilt
  jede Korrelation mit |r| < 0,275 als Rauschen, wenn T = 120). `"ewma"`, `"denoise"` und `"gerber_a1"` heben
  Eigenwerte unter 1e-12 auf 1e-12 an, `"gerber"` nur, wenn ein Eigenwert darunter liegt (Renditen in sehr kleiner
  Einheit vorher skalieren).
- `mu`: Optional erwartete Renditen in Prozent p. a. (5 = 5 %), endlich, ohne NA: benannter Vektor (unbekannte
  Namen sind ein Fehler), unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge der Spalten)
  oder Skalar (für alle Anlagen gleich); nur für `max_sharpe` und `mean_variance` verwendet (fehlt dort eine
  Anlage im benannten Vektor, bricht die Funktion mit ihrem Namen ab). `nothing` (Standard) = historisches
  arithmetisches Mittel, annualisiert.
- `risk_free`: Risikoloser Zins in Prozent p. a. (Standard 0) für `max_sharpe` und die ausgewiesene Sharpe
  Ratio.
- `risk_aversion`: Risikoaversion γ für `mean_variance` (Standard 4), bezogen auf Rendite und Varianz als
  Anteil p. a.
- `budget`: Risikobudgets für `risk_parity`: Skalar (gleiche Budgets), benannter Vektor (nicht genannte
  Anlagen 0) oder unbenannter Vektor mit einem Wert je Anlage (Spaltenreihenfolge); Werte >= 0, wird auf Summe
  1 normiert. `nothing` (Standard) = gleiche Risikobeiträge. Anlagen mit Budget 0 erhalten seit 1.6.5 das
  Gewicht 0, die Risikoparität gilt dann für die Anlagen mit Budget > 0 (bis 1.6.4 erfüllte das Ergebnis die
  Budgets nicht).
- `alpha`: Tail-Wahrscheinlichkeit als Anteil für CVaR und CDaR (Standard 0.05 = schlechteste 5 % der Perioden
  bzw. Drawdowns), im Bereich (0, 0.5]; nicht das Konfidenzniveau (0.95) und nicht in Prozent (5) - beides ist
  ein Fehler. Wirkt auf `min_cvar`, `min_cdar` und die ausgewiesenen Kennzahlen.
- `frequency`: Renditefrequenz: `"week"` (Standard), `"day"` oder `"month"`. Bei Kursdaten Aggregation
  (ISO-Woche, Kalendermonat); bei einer Renditematrix nur die Perioden je Jahr (52, 252, 12).
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `resample`: Anzahl Block-Bootstrap-Stichproben für das Michaud-Resampling (ganze Zahl, Standard 0 = aus);
  die Gewichte sind dann das Mittel der Einzeloptimierungen.
  Seit 1.6.4 höchstens 10^8.
- `block`: Mittlere Blocklänge des stationären Bootstraps für das Resampling in Perioden. `nothing` (Standard)
  = T^1/3 gerundet, mindestens 2 (T = Anzahl Perioden).
- `seed`: Startwert für das Resampling. Mit Startwert (ganze Zahl, |seed| < 2^53) ist das Ergebnis
  reproduzierbar und der Zufallszustand von SimLev bleibt unverändert; mit `nothing` wird genau einmal ein
  Startwert aus dem Zufallszustand von SimLev gezogen (siehe `simlev_seed()`), wiederholte Aufrufe liefern
  dann verschiedene Ergebnisse. `set.seed()` wirkt nicht.
- `cvar_coarse`: Nur `min_cvar`: `true` (Standard) glättet in zwei Stufen (0,05 und 0,005 Standardabweichungen
  der Renditen), `false` nur in der feinen Stufe - je nach Daten bis rund 40 % schneller, die Gewichte ändern sich etwa in der 5.
  Nachkommastelle (seit 1.6.5). Erreicht die letzte Stufe die Schrittgrenze (2000 Schritte), warnt die Funktion.
  Seit 1.6.6 ohne Wirkung, solange das lineare Programm löst (Regelfall); Glättung und Warnung gelten nur im
  Rückfall.

# Rückgabe
Objekt der Klasse `SimLevOptimization`, eine Liste mit

- weights: Benannter Gewichtsvektor (Anteile, Summe 1).
- stats: Benannter Vektor: `expected_return` (historisches Mittel, annualisiert, Anteil p. a.; auch wenn `mu`
  angegeben ist), `volatility` (Anteil p. a.), `sharpe` (bei Volatilität 0 wie auch `diversification_ratio`,
  `effective_n_risk` und `risk_share` `NA`, mit Warnung), `cvar` (historischer CVaR je Periode, Verlust
  positiv, Anteil), `cdar` (CDaR der kumulierten, nicht aufgezinsten Rendite, Anteil),
  `diversification_ratio`, `effective_n` (1 / Σ w^2), `effective_n_risk` (dasselbe für die Risikoanteile).
- risk: Tabelle (RFrame) je Anlage: `asset`, `weight`, `volatility_contribution` (Anteil p. a., Summe =
  Volatilität), `risk_share` (Anteil an der Volatilität).

sowie `alpha`, `method`, `bounds` (Matrix der Grenzen), `resampled` (Gewichte je Stichprobe oder `nothing`),
`cov_type`, `frequency`, `n_obs` (Anzahl Perioden). Methoden `print` und `plot`.

# Details
Renditen: Bei einem Tabelle (RFrame) mit Spalte `date` werden die Kurse wie in `dependence_analysis()`
aufbereitet (Fortschreiben fehlender Werte, letzte Zeile je ISO-Woche bzw. Kalendermonat, bei `"day"` jede
Zeile außer Tagen, an denen sich keine Anlage bewegt) und in einfache Renditen P_t / P_t-1 - 1 (Anteile)
umgerechnet; die Perioden je Jahr werden aus den Daten ermittelt. Seit 1.6.5 entfällt eine angebrochene letzte
Periode: ist der Abstand der letzten beiden Periodenenden kürzer als die Hälfte des mittleren Abstands (z. B. Daten
bis Montag bei Wochenrenditen), zählt diese Periode weder in den Perioden je Jahr noch in Mittelwert und Kovarianz
(Daten bis zum Periodenende unverändert; `portfolio_rolling()` rechnet seine Fenster wie bisher). Jede andere
Eingabe wird als Matrix
einfacher Periodenrenditen als Anteil (0.01 = 1 %) behandelt; Zeilen mit fehlenden Werten entfallen,
unendliche Renditen (`Inf`) sind ein Fehler (mit Spalte und Zeile), die Perioden je Jahr sind dann fest 252
(`"day"`), 52 (`"week"`) bzw. 12 (`"month"`). Erwartete Renditen und Kovarianz werden mit diesen Perioden je
Jahr annualisiert.

- `min_variance` | minimale Varianz
- `mean_variance` | max μ'w - (γ)/(2) w'Σ w mit Risikoaversion `risk_aversion`
- `max_sharpe` | maximale Sharpe Ratio (seit 1.6.6 exaktes Optimum als ein quadratisches Programm nach Cornuéjols &
  Tütüncü 2007; bis 1.6.5 Suche entlang der Effizienzgrenze)
- `max_diversification` | maximales Diversifikationsverhältnis w'σ / √(w'Σ w) (Choueifaty & Coignard 2008; seit
  1.6.6 exaktes Optimum wie `max_sharpe`)
- `risk_parity` | gleiche (oder vorgegebene, `budget`) Risikobeiträge (Spinu 2013)
- `hrp` | Hierarchical Risk Parity (Lopez de Prado 2016; Clusterbaum seit 1.6.5 wie dort auf dem euklidischen
  Abstand der Spalten von d = √((1 - ρ)/2))
- `min_cvar` | minimaler historischer CVaR (Rockafellar & Uryasev 2000; seit 1.6.6 exakt als lineares Programm, bis
  1.6.5 geglättet)
- `min_cdar` | minimaler Conditional Drawdown at Risk (Chekhlov, Uryasev & Zabarankin 2005; seit 1.6.6 exakt als
  lineares Programm)
- `inverse_vol`, `equal` | einfache Heuristiken (`inverse_vol`: Gewichte proportional zu 1/σ_i, σ_i² aus der Diagonale
  der Kovarianz nach
  `cov`, also mit Mittelwertabzug; die Rotation `tactical_rotation(weighting = "inverse_vol")` rechnet ohne
  Mittelwertabzug, siehe dort)

Die quadratischen Programme (`min_variance`, `mean_variance`, `max_sharpe`, `max_diversification`,
`portfolio_frontier`) löst SimLev seit 1.6.6 mit dem dualen Verfahren der aktiven Menge nach
Goldfarb & Idnani (1983) wie R quadprog, nur bei nicht positiv definiter Kovarianz (z. B. mehr Anlagen als Perioden)
wie bis 1.6.5 mit FISTA; die Gewichte ändern sich dadurch nur in den letzten Stellen. `min_cvar` und `min_cdar`
lösen seit 1.6.6 das lineare Programm von Rockafellar & Uryasev (2000) bzw. Chekhlov, Uryasev & Zabarankin (2005)
exakt (Simplex-Verfahren); bis 1.6.5 lagen die Ergebnisse der Glättung bzw. des Subgradientenverfahrens bis rund 0,3
% über dem Optimum (Gewichte bis rund 4 Prozentpunkte daneben).
Das lineare Programm minimiert den CVaR nach Rockafellar & Uryasev: das Mittel über genau die Masse `alpha`
der schlechtesten Perioden, die Grenzperiode anteilig (wie `scenario_risk()`). Die ausgewiesene Kennzahl
`cvar` ist dagegen der historische CVaR wie in `result_analysis()` (Mittel aller Verluste ab dem Quantil nach
Typ 7, wie PerformanceAnalytics). Bei ganzzahligem `alpha` mal Periodenzahl und ohne gleiche Werte stimmen beide
überein, sonst unterscheiden sie sich leicht.

`max_sharpe` und `max_diversification` lösen seit 1.6.6 ein einziges quadratisches Programm und liefern das exakte
Optimum (Cornuéjols & Tütüncü 2007, Abschnitt 8.2): mit y = κ w (κ > 0) wird y'Σ y minimiert unter (μ - r_f)'y = 1
und lower_i Σ_j y_j ≤ y_i ≤ upper_i Σ_j y_j; die Gewichte sind w = y / Σ_j y_j (`max_diversification`:
Volatilitäten σ statt μ - r_f). Bis 1.6.5 suchte SimLev die beste Sharpe Ratio entlang der Effizienzgrenze (rund 55
Teilprobleme); die Gewichte lagen meist um 1e-8 neben dem Optimum, mit Grenzen in Einzelfällen bis rund 1e-3. Hat
kein zulässiges Portfolio eine erwartete Rendite über `risk_free` (dann ist das Programm nicht lösbar) oder ist die
Kovarianz nicht positiv definit, sucht SimLev wie bisher entlang der Effizienzgrenze, mit einem Hinweis, wenn das
beste Portfolio am Rand des Suchbereichs liegt.

Erwartete Renditen aus der Historie sind sehr unsicher; Verfahren, die sie nutzen (`max_sharpe`,
`mean_variance`), reagieren stark auf Schätzfehler. `resample` mittelt die Gewichte über Block-Bootstrap-
Stichproben der Historie (Michaud-Resampling) und glättet diese Abhängigkeit.

# Literatur
Ledoit, O. & Wolf, M. (2004), Journal of Multivariate Analysis 88(2); Spinu, F. (2013), SSRN 2297383; Lopez de
Prado, M. (2016), Journal of Portfolio Management 42(4); Rockafellar, R. T. & Uryasev, S. (2000), Journal of
Risk 2(3); Michaud, R. (1998), Efficient Asset Management; Choueifaty, Y. & Coignard, Y. (2008), Journal of
Portfolio Management 35(1); Goldfarb, D. & Idnani, A. (1983), Mathematical Programming 27(1); Cornuéjols, G. &
Tütüncü, R. (2007), Optimization Methods in Finance, Cambridge University Press.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
R = RFrame("aktien" => 0.002 .+ 0.03 .* randn(rng, 520), "reits" => 0.001 .+ 0.02 .* randn(rng, 520),
           "anleihen" => 0.0005 .+ 0.01 .* randn(rng, 520))
println(portfolio_optimize(R; method = "risk_parity"))
```
"""
function portfolio_optimize(x; assets = nothing, method = nothing, lower = 0, upper = 1, cov = nothing, mu = nothing,
                            risk_free = 0, risk_aversion = 4, budget = nothing, alpha = 0.05, frequency = nothing,
                            resample = 0, block = nothing, seed = nothing, cvar_coarse = true)
    _opt_no_list(x)
    x = SimLev.as_rframe(x)
    method = _match_arg(method, _METHODS)
    cov = _match_arg(cov, _COVS)
    frequency = _match_arg(frequency, _FREQS)
    fn = "portfolio_optimize"                                  # seit 1.6.4 vor der Rechnung
    cvar_coarse = SimLev.chk_bool1(cvar_coarse, fn, "cvar_coarse")   # seit 1.6.5
    assets = _opt_check_x(x, assets, fn)
    risk_free = SimLev.chk_num1(risk_free, fn, "risk_free")
    risk_aversion = SimLev.chk_num1(risk_aversion, fn, "risk_aversion"; lo = 0)
    resample = SimLev.Dependence._e4_count(resample, fn, "resample"; lo = 0)
    block = SimLev.chk_num1(block, fn, "block"; lo = 1, null_ok = true)
    rr = _opt_returns(x, assets, frequency)
    A = rr.R
    nm = rr.cn
    N = length(nm)
    T = size(A, 1)
    T < N + 5 && chk_stop("m.portfolio_optimize", T, N, N + 5)
    lo, hi = _opt_check_bounds(lower, upper, nm)
    _opt_check_alpha(alpha, "portfolio_optimize")
    muv = nothing
    if mu !== nothing
        muv = _opt_bounds(mu, nm, NA, "mu")
        any(isinf, muv) && chk_stop("c.m_portfolio_optimize")   # seit 1.6.4 ohne Wert
    end
    ppy = rr.ppy
    alpha = Float64(alpha isa AbstractVector ? alpha[1] : alpha)
    scache = Ref{Any}(nothing)
    core(Rx; sc = nothing) = _opt_core(Rx, nm, method, lo, hi, cov, muv, Float64(risk_free), Float64(risk_aversion), budget,
                                       alpha, ppy; scache = sc, cvar_coarse = cvar_coarse)
    cov == "ledoit_wolf" && _LW_HINT[] && _opt_lw_hint(A, fn)
    w = core(A; sc = scache)
    wb = nothing
    if resample > 0
        blk = block === nothing ? max(2.0, Float64(SimLev.RFmt.r_round(SimLev.r_pow(Float64(T), 1 / 3)))) : block
        nres = Int(resample)
        S = SimLev.SLib.main_stream(seed, "portfolio_optimize")               # Hauptstrom
        wbm = Matrix{Float64}(undef, nres, N)
        for bb in 1:nres
            idx = Vector{Int}(SimLev.SLib.boot_idx_stationary(T, T, blk; stream = S))
            wbm[bb, :] = core(A[idx, :])                      # seit 1.6.4 ohne Kopie von S je Wiederholung
        end
        scache[] = nothing                                    # wie bisher: nach Resampling rechnet _opt_summary neu
        wb = NamedMat(wbm; colnames = nm)
        wv = _colmeans(wbm)
        w = wv ./ _ldsum(wv)
    end
    out = _opt_summary(w, A, nm, ppy, cov, risk_free, alpha; scache = scache)
    out["method"] = method
    out["bounds"] = NamedMat(vcat(reshape(lo, 1, :), reshape(hi, 1, :)); rownames = ["lower", "upper"])
    out["resampled"] = wb
    out["cov_type"] = cov
    out["frequency"] = frequency
    out["n_obs"] = T
    out.class = ["SimLevOptimization"]
    out
end

"`.opt_summary`: Kennzahlen eines Gewichtsvektors."
function _opt_summary(w::Vector{Float64}, A::Matrix{Float64}, nm, ppy, cov_type, risk_free, alpha; scache = nothing)
    c = scache === nothing ? nothing : scache[]
    S = c !== nothing && c[1] === A && c[2] == cov_type && c[3] === ppy ? c[4] : _opt_cov_m(A, cov_type) .* ppy
    m = _colmeans(A) .* ppy
    q = _quad(w, S)
    vol = isnan(q) ? q : _sqrt(max(q, 0.0))
    ret = _ldsum(w .* m)
    rp = _mat_vec(A, w)
    if vol <= 1e-10
        _warn(SimLev.chk_msg("c.m_opt_summary"))
        vol = 0.0
        vq = NA
    else
        vq = vol
    end
    rc = w .* _mat_vec(S, w) ./ vq
    rs = rc ./ vq
    stats = RVector([ret, vol, (ret - Float64(risk_free) / 100) / vq, _cvar_hist(rp, alpha), _cdar_hist(rp, alpha),
                     _ldsum(w .* sqrt.(_diag(S))) / vq, 1 / _ldsum(w .* w), 1 / _ldsum(rs .* rs)];
                    names = ["expected_return", "volatility", "sharpe", "cvar", "cdar", "diversification_ratio",
                             "effective_n", "effective_n_risk"])
    risk = RFrame("asset" => copy(nm), "weight" => copy(w),
                  "volatility_contribution" => (isnan(vq) ? zeros(length(w)) : rc), "risk_share" => rc ./ vq)
    RList("weights" => RVector(copy(w); names = copy(nm)), "stats" => stats, "risk" => risk, "alpha" => alpha)
end

_print_df(df; kw...) = _strip_nl(String(SimLev.RFmt.print_data_frame(df; kw...)))

"`print.SimLevOptimization`."
function print_SimLevOptimization(io::IO, x)
    rs = get(x, "resampled", nothing)
    print(io, _sprintf("SimLev-Optimierung: %s%s (%d Perioden, %s, Kovarianz %s)\n\n", x["method"],
                       rs === nothing ? "" : _sprintf(", Resampling %d", size(rs, 1)), x["n_obs"], x["frequency"],
                       x["cov_type"]))
    r = x["risk"]
    df = RFrame("Anlage" => collect(r["asset"]),
                "Gewicht" => String[_sprintf("%.1f %%", 100 * v) for v in r["weight"]],
                "Risikoanteil" => String[_sprintf("%.1f %%", 100 * v) for v in r["risk_share"]])
    print(io, _print_df(df; row_names = false), "\n")
    s = x["stats"]
    a = Float64(x["alpha"])
    print(io, _sprintf("\nErwartete Rendite %.2f %% p. a. (historisch), Volatilität %.2f %%, Sharpe %.3f\nCVaR(%g) %.2f %% je Periode, CDaR(%g) %.2f %% (kumuliert)\n",
                       100 * s["expected_return"], 100 * s["volatility"], s["sharpe"], a, 100 * s["cvar"], a, 100 * s["cdar"]))
    print(io, _sprintf("Diversifikationsverhältnis %.2f, effektive Anzahl: Gewichte %.1f, Risiko %.1f\n",
                       s["diversification_ratio"], s["effective_n"], s["effective_n_risk"]))
    nothing
end
print_SimLevOptimization(x) = print_SimLevOptimization(stdout, x)

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_frontier
# ═══════════════════════════════════════════════════════════════════════════

_dup_key(z::Float64) = isnan(z) ? (isna_strict(z) ? "NA" : "NaN") : (z == 0 ? 0.0 : z)

"""
    portfolio_frontier(x; assets = nothing, n = 40, lower = 0, upper = 1, cov = "sample",
                       risk_free = 0, frequency = "week")

Effizienzgrenze: für `n` Risikoaversionen von 1e4 bis 0.02 (logarithmisch) `max mu'w - gamma/2 w'Sigma w` unter denselben Grenzen wie `portfolio_optimize`.

Berechnet Mean-Variance-effiziente Long-only-Portfolios unter denselben Grenzen wie `portfolio_optimize()`:
Für `n` Risikoaversionen γ von 1e4 bis 0.02 (logarithmisch gestuft) wird max μ'w - (γ)/(2) w'Σ w gelöst, mit
historischen Mitteln und Kovarianz (annualisiert). Eingabe und Renditeberechnung wie bei
`portfolio_optimize()` (Kurs-Tabelle (RFrame) mit `date` oder Matrix einfacher Periodenrenditen als Anteil);
die Grenzen werden ebenso geprüft (unerfüllbare Grenzen sind ein Fehler). `print` zeigt den Punkt mit der
kleinsten Volatilität ("Minimum-Varianz") und den mit der höchsten Sharpe Ratio, `plot` zeichnet die Grenze
mit den Einzelanlagen und markiert den Punkt mit der höchsten Sharpe Ratio.

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus, keine Renditen) oder numerische
  Matrix bzw. Tabelle (RFrame) ohne `date` mit einfachen Periodenrenditen als Anteil (Zeilen = Perioden,
  Spalten = Anlagen; ohne Spaltennamen `A1`, `A2`, ...).
- `assets`: Zeichenvektor der zu verwendenden Spalten. `nothing` (Standard) = alle numerischen Spalten außer
  `date` bzw. alle Spalten der Matrix.
- `n`: Anzahl der Risikoaversionen (ganze Zahl, Standard 40). Punkte mit (auf 6 Stellen) gleicher Rendite und
  Volatilität werden nur einmal behalten; das Ergebnis kann daher weniger Zeilen haben.
  Seit 1.6.4 höchstens 10^6.
- `lower`, `upper`: Unter- und Obergrenzen der Gewichte als Anteil (0.6 = 60 %): Skalar für alle Anlagen,
  benannter Vektor (nicht genannte Anlagen erhalten 0 bzw. 1; unbekannte Namen sind ein Fehler) oder
  unbenannter Vektor mit genau einem Wert je Anlage (in der Reihenfolge der Spalten; andere Längen sind ein
  Fehler). Standard 0 und 1. Keine NA; `lower` >= 0 (Long-only). Erforderlich ist sum(lower) <= 1 <=
  sum(upper) und lower <= upper. `Inf` in `upper` bedeutet keine Obergrenze und wird als 1 geführt (auch in
  `bounds`); andere Obergrenzen > 1 wirken ebenfalls wie 1, erzeugen aber eine Warnung (vermutlich Prozent
  statt Anteil, z. B. 26 statt 0.26).
- `cov`: Kovarianzschätzer: `"sample"` (Standard, Stichprobe), `"ledoit_wolf"` (Schrumpfung auf skalierte
  Einheitsmatrix, Ledoit & Wolf 2004), `"ewma"` (exponentiell gewichtet, Halbwertszeit ein Viertel der
  Stichprobe, 5 bis 52 Perioden), `"denoise"` (Marchenko-Pastur-Rauschfilter, Laloux et al. 1999) oder
  `"gerber"` (Gerber-Statistik, Gerber et al. 2022) oder `"gerber_a1"` (seit 1.6.6; bis 1.6.5 `"gerber"`; siehe
  `portfolio_optimize`).
- `risk_free`: Risikoloser Zins in Prozent p. a. (Standard 0) für `max_sharpe` und die ausgewiesene Sharpe
  Ratio.
- `frequency`: Renditefrequenz: `"week"` (Standard), `"day"` oder `"month"`. Bei Kursdaten Aggregation
  (ISO-Woche, Kalendermonat); bei einer Renditematrix nur die Perioden je Jahr (52, 252, 12).
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.

# Rückgabe
Objekt der Klasse `SimLevFrontier` mit `frontier` (Tabelle (RFrame) je Punkt: `expected_return`, `volatility`
als Anteil p. a., `sharpe` mit `risk_free` (`NA` bei Volatilität 0), dann je Anlage eine Gewichtsspalte),
`assets` (Tabelle (RFrame) der Einzelanlagen: `asset`, `expected_return`, `volatility`, Anteil p. a.),
`risk_free` und `frequency`. Methoden `print` und `plot`.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
R = RFrame("aktien" => 0.002 .+ 0.03 .* randn(rng, 520), "reits" => 0.001 .+ 0.02 .* randn(rng, 520),
           "anleihen" => 0.0005 .+ 0.01 .* randn(rng, 520))
ef = portfolio_frontier(R; n = 20, upper = 0.7)
println(ef)
```
"""
function portfolio_frontier(x; assets = nothing, n = 40, lower = 0, upper = 1, cov = nothing, risk_free = 0,
                            frequency = nothing)
    _opt_no_list(x)
    x = SimLev.as_rframe(x)
    cov = _match_arg(cov, _COVS)
    frequency = _match_arg(frequency, _FREQS)
    fn = "portfolio_frontier"                                  # seit 1.6.4 vor der Rechnung
    assets = _opt_check_x(x, assets, fn)
    n = SimLev.Dependence._e4_count(n, fn, "n"; hi = SimLev.SL_MAX_GITTER)
    risk_free = SimLev.chk_num1(risk_free, fn, "risk_free")
    rr = _opt_returns(x, assets, frequency)
    A = rr.R
    nm = rr.cn
    lo, hi = _opt_check_bounds(lower, upper, nm)
    cov == "ledoit_wolf" && _opt_lw_hint(A, fn)
    S = _opt_cov_m(A, cov) .* rr.ppy
    m = _colmeans(A) .* rr.ppy
    _opt_check_cov(S, nm)
    gs = SimLev.RLibm.exp(_asvec(SimLev.RStats.seq_len_out(SimLev.RLibm.log(1e4), SimLev.RLibm.log(0.02), Int(n))))
    gs = gs isa Real ? [gs] : gs
    K = length(nm)
    W = zeros(length(gs), K)
    for (i, g) in enumerate(gs)
        W[i, :] = _qp_simplex(g .* S, .-m, lo, hi)
    end
    ret = _mat_vec(W, m)
    vol = Float64[_sqrt(isnan(v) ? v : max(v, 0.0)) for v in _rowsums(_mp(W, S) .* W)]
    rret = _asvec(SimLev.RFmt.r_round(ret, 6))
    rvol = _asvec(SimLev.RFmt.r_round(vol, 6))
    seen = Set{Any}()
    keep = Bool[]
    for (a, b) in zip(rret, rvol)
        k = (_dup_key(a), _dup_key(b))
        push!(keep, !(k in seen))
        push!(seen, k)
    end
    rf = Float64(risk_free)
    sh = Float64[vol[i] > 1e-10 ? (ret[i] - rf / 100) / vol[i] : NA for i in eachindex(vol)]
    ix = findall(keep)
    cols = Pair{String,Any}["expected_return" => ret[ix], "volatility" => vol[ix], "sharpe" => sh[ix]]
    for (j, a) in enumerate(nm)
        push!(cols, a => W[ix, j])
    end
    fr = RFrame(cols...; rownames = string.(ix))
    res = RList(; class = "SimLevFrontier")
    res["frontier"] = fr
    res["assets"] = RFrame("asset" => copy(nm), "expected_return" => m, "volatility" => sqrt.(_diag(S)); rownames = nm)
    res["risk_free"] = risk_free
    res["frequency"] = frequency
    res
end

"`print.SimLevFrontier`: Minimum-Varianz und Max.-Sharpe-Punkt."
function print_SimLevFrontier(io::IO, x)
    f = x["frontier"]
    sh = _asvec(f["sharpe"])
    k = _front_best(f)
    j = something(_which_min(_asvec(f["volatility"])), 0)
    idx = _unique(k == 0 ? [j] : [j, k])
    labs = ["Minimum-Varianz", "Max. Sharpe"][1:length(idx)]
    cols = Pair{String,Any}[c => _asvec(SimLev.RFmt.r_round(_asvec(f[c])[idx], 4)) for c in names(f)]
    show = RFrame(cols...; rownames = labs)
    print(io, "Effizienzgrenze: $(SimLev.nrow(f)) Punkte\n", _print_df(show), "\n")
    _front_flat(f) && print(io, SimLev.chk_msg("c.front_flach"), "\n")
    nothing
end
print_SimLevFrontier(x) = print_SimLevFrontier(stdout, x)

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_rolling
# ═══════════════════════════════════════════════════════════════════════════

# Fensteranfang je Termin bei portfolio_rolling(periods = ) (seit 1.6.6; R .roll_lo_periods):
# die letzten periods + 1 Periodenenden bis zum Termin (Ende = letzte Zeile einer ISO-Woche bzw. eines Monats, der
# Termin selbst ist das letzte Ende; bei "day" jede Zeile); 0, wenn es vor dem Termin weniger Enden gibt
function _roll_lo_periods(rows::AbstractVector{<:Integer}, d::AbstractVector, periods::Int, frequency,
                          kidx::AbstractVector{<:Integer} = Int[])
    lo = Int[r - periods for r in rows]
    if frequency == "day"
        # seit 1.6.6: periods gemeinsame Handelstage (kidx) bis zum Termin
        for (q, r) in enumerate(rows)
            k = searchsortedlast(kidx, r) - periods
            lo[q] = k >= 1 ? kidx[k] : 0
        end
    else
        pe = SimLev.Dependence._period_ends(d, frequency)
        ends = Int[e for e in pe if e < length(d)]          # echte Periodenwechsel (die letzte Zeile ist kein Wechsel)
        for (q, r) in enumerate(rows)
            k = searchsortedfirst(ends, r) - periods          # Enden vor dem Termin - periods + 1 (1-basiert)
            lo[q] = k >= 1 ? ends[k] : 0
        end
    end
    lo[lo .< 1] .= 0
    lo
end

"""
    portfolio_rolling(data, assets; method = "min_variance", window = 3, every = "month",
                         frequency = "week", kwargs...)

Rollierende Optimierung (Zielgewichte außerhalb der Stichprobe).

Optimiert an jedem Entscheidungstermin auf den Renditen des zurückliegenden Fensters und hält die Gewichte bis
zum nächsten Termin. Das Ergebnis ist eine Zielgewichtsreihe für `tactical_simulation()`; jede Entscheidung
nutzt nur Daten bis einschließlich des Entscheidungstags (gehandelt wird in `tactical_simulation()` mit dessen
`lag`).

# Argumente
- `data`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus, keine Renditen), z. B. aus
  `series_align()`. Eine Renditematrix ist hier nicht möglich.
- `assets`: Zeichenvektor der Kursspalten (Pflicht).
- `method`: Verfahren wie in `portfolio_optimize()` (Zeichenkette, Standard `"min_variance"`).
- `window`: Fensterlänge in Jahren (Standard 3).
  Seit 1.6.4 eine ganze Zahl von 1 bis 100 (Jahre).
- `every`: Entscheidungsrhythmus: `"month"` (Standard), `"quarter"` oder `"year"`.
- `frequency`: Renditefrequenz innerhalb des Fensters: `"week"` (Standard, ISO-Woche), `"day"` oder `"month"`.
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.
- `periods`: Seit 1.6.6: Fensterlänge als Zahl der Perioden von `frequency` (ganze Zahl >= 2, z. B. 26 Wochen
  oder 18 Monate) statt in Jahren; schließt `window` aus (`window` dann nur mit dem Standardwert 3). `nothing`
  (Standard) = Fenster aus `window`.
  Seit 1.6.6: bei `frequency = "day"` zählt `periods` gemeinsame Handelstage (die letzten `periods`
  Tagesrenditen bis zum Termin), bis 1.6.5 Zeilen.
- `kwargs...`: Weitere Argumente für `portfolio_optimize()` (`lower`, `upper`, `cov`, `mu`, `risk_free`,
  `budget`, `alpha`, `resample`, ...).

# Rückgabe
Objekt der Klasse `SimLevWeights` (Tabelle (RFrame) mit `date` und einer Gewichtsspalte je Anlage, Anteile mit
Zeilensumme 1, eine Zeile je Zeile von `data`); vor dem ersten Entscheidungstermin gleich gewichtet. Attribute
`source` (`"rolling <method>"`), `decision_rows` (Zeilennummern der Entscheidungstermine), `failed_dates`
(Date-Vektor der Termine mit fehlgeschlagener Optimierung, dort Gleichgewichtung; leer, wenn keine) und seit
1.6.5 `turnover` (Umschlag je Entscheidungstermin, Summe der Beträge der Änderungen der Zielgewichte gegenüber
dem vorigen Termin, am ersten Termin gegenüber der Gleichgewichtung; der einseitige Umschlag ist die Hälfte).

# Details
Entscheidungstermine sind die letzten Zeilen jedes Monats, Quartals bzw. Jahres, deren Datum mindestens
`window` Jahre (`window * 365.25` Tage, gerundet) nach dem ersten Datum liegt. Das Fenster umfasst die Zeilen
mit Datum im Zeitraum (Termin - `window * 365.25` Tage, Termin]. Seit 1.6.6 mit `periods`: Das Fenster umfasst
die letzten `periods` Renditen der Häufigkeit `frequency`, also die Zeilen vom `periods`-ten Periodenende vor dem
Termin bis zum Termin (Periodenende = letzte Zeile einer ISO-Woche bzw. eines Monats, bei `"day"` jede Zeile; der
Termin zählt als letztes Ende); Entscheidungstermine sind die Termine, vor denen es mindestens `periods`
Periodenenden gibt. Argumentfehler (unbekanntes `method`,
unbekannte Argumente in `...`, unerfüllbare Grenzen) brechen sofort ab. Schlägt eine Optimierung an einem
Termin fehl (z. B. zu wenige Perioden im Fenster), gilt dort Gleichgewichtung; die Funktion warnt mit der
Anzahl und der ersten Fehlermeldung. Die Zeilen von `data` werden nach `date` sortiert (mit Hinweis, falls
nötig).

# Beispiel
```julia
using SimLev, Dates, Random
rng = MersenneTwister(1)
n = 1825
d = RFrame("date" => Date(2015, 1, 1) .+ Day.(0:n-1))
d["aktien"] = 100 .* cumprod(1 .+ 3e-4 .+ 0.01 .* randn(rng, n))
d["anleihen"] = 100 .* cumprod(1 .+ 1e-4 .+ 0.003 .* randn(rng, n))
w = portfolio_rolling(d, ["aktien", "anleihen"]; window = 2, every = "quarter")
println(w)
```
"""
function portfolio_rolling(data, assets; method = "min_variance", window = 3, every = nothing, frequency = nothing,
                              periods = nothing, kwargs...)
    every = _match_arg(every, ["month", "quarter", "year"])
    frequency = _match_arg(frequency, _FREQS)
    fn = "portfolio_rolling"
    method = SimLev.chk_scalar(method)
    if !(method isa AbstractString) || !(method in _METHODS)   # seit 1.6.4 ohne Wert
        error(SimLev.chk_msg("m.portfolio_rolling", join(_METHODS, ", ")))
    end
    dots = Dict{String,Any}(String(k) => v for (k, v) in kwargs)
    allowed = [a for a in _PO_FORMALS if !(a in ("x", "assets", "method", "frequency"))]
    # seit 1.6.4 einheitlich; x und assets setzt portfolio_rolling selbst
    SimLev.chk_dots([String(k) for (k, _) in kwargs], allowed, fn; taken = ["x", "assets", "method", "frequency"])
    window = SimLev.chk_jahre(window, fn, "window")             # (ganze Jahre 1 bis 100)
    # seit 1.6.6: Fenster wahlweise als Zahl der Perioden von frequency (periods, ganze Zahl
    # >= 2 wie vol_window in tactical_rotation); schließt window aus (window dann nur mit dem Standardwert 3)
    if periods !== nothing
        periods = Int(SimLev.chk_int1(periods, fn, "periods"; lo = 2, hi = 2147483647))
        Float64(window) == 3 || chk_stop("m.window_periods", fn)
    end
    assets = SimLev.Dependence._e4_names(assets, fn, "assets")
    _has_date(data) || chk_stop("c.m_portfolio_rolling_2")
    miss = _setdiff(assets, names(data))
    isempty(miss) || error(SimLev.chk_msg("m.dep_returns", join(miss, ", ")))
    SimLev.chk_col_nofactor(data, "date", fn)
    for a in assets
        SimLev.Dependence._e4_numcol(data, a, fn)
    end
    _opt_check_bounds(something(get(dots, "lower", nothing), 0), something(get(dots, "upper", nothing), 1), assets)
    _opt_check_alpha(something(get(dots, "alpha", nothing), 0.05), "portfolio_rolling")
    get(dots, "mu", nothing) === nothing || _opt_bounds(dots["mu"], assets, NA, "mu")
    data = SimLev.Dependence._dep_sort_dates(data, "data")
    d = SimLev.DataPrep._to_date(data["date"], "date")
    # seit 1.6.6: bei "day" gemeinsame Handelstage
    kidx = frequency == "day" ? findall(SimLev.Dependence._dep_trading(data, assets, SimLev.Indicators._tage(d))) : Int[]
    n = length(d)
    N = length(assets)
    rows = SimLev.Tactical._period_last(d, every)
    wd = Float64(SimLev.RFmt.r_round(Float64(window) * 365.25))
    dv = Float64[Dates.value(v) for v in d]
    lo_p = Int[]
    if periods === nothing
        first_ok = dv[1] + wd
        rows = rows[dv[rows] .>= first_ok]
    else
        lo_p = _roll_lo_periods(rows, d, periods, frequency, kidx)
        rows = rows[lo_p .>= 1]
        lo_p = lo_p[lo_p .>= 1]
    end
    isempty(rows) && chk_stop("c.m_portfolio_rolling_3")
    msg = fill("", length(rows))
    M = Matrix{Float64}(undef, length(rows), N)
    sub_cols = vcat("date", assets)
    _LW_HINT[] = false; _DROP_PARTIAL[] = false
    try
    for (k, i) in enumerate(rows)
        di = dv[i]
        if periods === nothing
            sel = (dv .> di - wd) .& (dv .<= di)
        else
            sel = falses(n)
            sel[lo_p[k]:i] .= true
        end
        if frequency == "day"
            # gemeinsame Handelstage im Fenster, Basis der letzte solche Tag bis zum Fensteranfang (R .roll_returns);
            # filled des Ausschnitts: keine aufgefüllten Tage (alle Zeilen sind Handelstage)
            lo = findfirst(sel)
            j1 = lo === nothing ? 0 : searchsortedlast(kidx, lo)
            j2 = searchsortedlast(kidx, i)
            sel = falses(n)
            j2 >= 1 && (sel[kidx[max(j1, 1):j2]] .= true)
        end
        sub0 = SimLev.rows(data, sel)
        sub = RFrame(sub_cols, AbstractVector[sub0[c] for c in sub_cols])
        if frequency == "day"
            SimLev.attrs(sub)["filled"] = RFrame(assets, AbstractVector[falses(SimLev.nrow(sub)) for _ in assets])
        end
        w = try
            _with_bounds_handler(_ -> false) do
                _asvec(portfolio_optimize(sub; assets = assets, method = method, frequency = frequency, kwargs...)["weights"])
            end
        catch e
            e isa InterruptException && rethrow()
            msg[k] = _errmsg(e)
            fill(NA, N)
        end
        if any(isnan, w)
            msg[k] == "" && (msg[k] = "Gewichte NA")
            w = fill(1 / N, N)
        end
        M[k, :] = w
    end
    finally
        _LW_HINT[] = true; _DROP_PARTIAL[] = true
    end
    failed = findall(!=(""), msg)
    if !isempty(failed)
        f0 = failed[1]
        _warn(SimLev.chk_msg("m.portfolio_rolling_2", length(failed), length(rows), Dates.format(d[rows[f0]], "yyyy-mm-dd"), msg[f0]))
    end
    H = SimLev.Tactical._hold_rows_m(n, rows, M)
    H[1:(rows[1]-1), :] .= 1 / N
    out = SimLev.Tactical._as_weights_m(d, H, assets, "rolling " * method)
    SimLev.attrs(out)["decision_rows"] = rows
    SimLev.attrs(out)["failed_dates"] = d[rows[failed]]
    # seit 1.6.5: Umschlag je Termin (Summe |w_neu - w_vorher|, vor dem ersten Termin gleich gewichtet)
    P = vcat(fill(1 / N, 1, N), M[1:end-1, :])
    SimLev.attrs(out)["turnover"] = Vector{Float64}(_rowsums(abs.(M .- P)))
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_risk_contributions
# ═══════════════════════════════════════════════════════════════════════════

"""
    portfolio_risk_contributions(x, weights; measure = "volatility", alpha = 0.05, frequency = "week",
                       cov = "sample")

Risikobeiträge (Euler-Zerlegung) von Volatilität oder historischem CVaR.

Zerlegt Volatilität oder historischen CVaR eines Portfolios additiv auf die Anlagen: RC_i = w_i ∂ ρ / ∂ w_i,
Σ_i RC_i = ρ. Für die Volatilität RC_i = w_i (Σ w)_i / σ_p, für den CVaR der mittlere Verlustbeitrag der
Anlage in den Perioden jenseits des VaR (historische Perioden, in denen der Portfolioverlust mindestens das (1
- `alpha`)-Quantil der Verluste erreicht). Eingabe und Renditeberechnung wie bei `portfolio_optimize()`.

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus) oder Matrix einfacher
  Periodenrenditen als Anteil (siehe `portfolio_optimize()`).
- `weights`: Benannter Gewichtsvektor (Anteile; Namen = Spalten von `x`, nur diese Anlagen gehen ein; wird
  nicht normiert; unbenannte Vektoren oder unbekannte Namen sind ein Fehler) oder Objekt der Klasse
  `SimLevOptimization` (dessen `weights`).
- `measure`: Risikomaß: `"volatility"` (Standard, annualisiert) oder `"cvar"` (historischer CVaR je Periode).
- `alpha`: Tail-Wahrscheinlichkeit als Anteil für den CVaR (Standard 0.05 = schlechteste 5 % der Perioden), im
  Bereich (0, 0.5].
- `frequency`, `cov`: Siehe `portfolio_optimize()` (`cov` nur für `measure = "volatility"`).
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.

# Rückgabe
Tabelle (RFrame) je Anlage: `asset`, `weight`, `contribution` (Beitrag RC_i; bei `"volatility"` als Anteil p.
a., bei `"cvar"` als Anteil je Periode, Verlust positiv), `share` (Anteil am Gesamtrisiko), `marginal`
(marginaler Beitrag ∂ ρ / ∂ w_i, bei `"cvar"` der mittlere Verlust der Anlage in den Tail-Perioden, also
`contribution / weight`, auch für Gewicht 0 definiert). Attribute `total` (Gesamtrisiko in derselben Einheit),
`measure`, `effective_n` (1 / Σ share^2) und nur bei `"volatility"` `diversification_ratio`.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
R = RFrame("aktien" => 0.002 .+ 0.03 .* randn(rng, 520), "reits" => 0.001 .+ 0.02 .* randn(rng, 520),
           "anleihen" => 0.0005 .+ 0.01 .* randn(rng, 520))
println(portfolio_risk_contributions(R, (aktien = 0.5, reits = 0.2, anleihen = 0.3)))
```
"""
function portfolio_risk_contributions(x, weights; measure = nothing, alpha = 0.05, frequency = nothing, cov = nothing)
    _opt_no_list(x)
    x = SimLev.as_rframe(x)
    measure = _match_arg(measure, ["volatility", "cvar"])
    frequency = _match_arg(frequency, _FREQS)
    cov = _match_arg(cov, _COVS)
    fn = "portfolio_risk_contributions"
    _opt_check_alpha(alpha, "portfolio_risk_contributions")
    (weights isa RList && SimLev.inherits(weights, "SimLevOptimization")) && (weights = weights["weights"])
    wn, vals, isnum = _named_vec(weights)
    # seit 1.6.4 auch ohne Inf, Faktor und Matrix
    if !isnum || wn === nothing || any(==(""), wn) || any(_isna, vals) || !all(v -> isfinite(Float64(v)), vals) ||
       weights isa SimLev.RFmt.RFactor
        chk_stop("c.m_portfolio_risk_contribut")
    end
    length(unique(wn)) < length(wn) && SimLev.chk_stop("e2.doppelt", fn, "weights")
    "date" in wn && SimLev.chk_stop("e4.date", fn, "weights")
    avail = if _has_date(x)
        String[k for k in names(x) if k != "date"]
    elseif x isa RFrame
        names(x)
    elseif x isa NamedMat && x.colnames !== nothing
        copy(x.colnames)
    else
        nc = x isa AbstractMatrix ? size(x, 2) : 1
        String["A$j" for j in 1:nc]
    end
    unk = _setdiff(wn, avail)
    isempty(unk) || error(SimLev.chk_msg("m.portfolio_risk_contributions", _q(unk), join([a for a in avail if a != "date"], ", ")))
    _opt_check_x(x, wn, fn)
    rr = _opt_returns(x, wn, frequency)
    A = rr.R
    cn = rr.cn
    w = Float64[Float64(vals[findfirst(==(c), wn)]) for c in cn]
    alpha = Float64(alpha)
    if measure == "volatility"
        S = _opt_cov_m(A, cov) .* rr.ppy
        tot = _sqrt(_quad(w, S))
        abs(tot) > 0 || SimLev.chk_stop("e4.risiko0", fn)
        mc = _mat_vec(S, w) ./ tot
        rc = w .* mc
    else
        rp = _mat_vec(A, w)
        L = .-rp
        v = _quantile(L, 1 - alpha)
        tail = L .>= v
        mc = _colmeans(.-A[tail, :])
        rc = mc .* w
        tot = _ldsum(rc)
        abs(tot) > 0 || SimLev.chk_stop("e4.risiko0", fn)
    end
    sh = rc ./ tot
    out = RFrame("asset" => copy(cn), "weight" => w, "contribution" => rc, "share" => sh, "marginal" => mc)
    at = SimLev.attrs(out)
    at["total"] = tot
    at["measure"] = measure
    at["effective_n"] = 1 / _ldsum(sh .* sh)
    if measure == "volatility"
        at["diversification_ratio"] = _ldsum(w .* sqrt.(_diag(S))) / tot   # S von oben (seit 1.6.3 einmal gerechnet)
    end
    out
end

# ═══════════════════════════════════════════════════════════════════════════
# portfolio_cpcv
# ═══════════════════════════════════════════════════════════════════════════

"Alle Kombinationen von `k` aus 1:n in lexikographischer Reihenfolge (`utils::combn`)."
function _combn(n::Int, k::Int)
    out = Vector{Vector{Int}}()
    c = collect(1:k)
    k > n && return out
    while true
        push!(out, copy(c))
        i = k
        while i >= 1 && c[i] == n - k + i
            i -= 1
        end
        i == 0 && break
        c[i] += 1
        for j in (i+1):k
            c[j] = c[j-1] + 1
        end
    end
    out
end

"Benannte Liste (RList, NamedTuple, Pair-Vektor, Dict) → Vektor von Paaren; sonst `nothing`."
function _as_pairs(x)
    x isa RList && return Pair{String,Any}[k => v for (k, v) in x]
    x isa NamedTuple && return Pair{String,Any}[String(k) => v for (k, v) in pairs(x)]
    x isa AbstractDict && return Pair{String,Any}[string(k) => v for (k, v) in x]
    x isa Pair && return Pair{String,Any}[string(x.first) => x.second]
    (x isa AbstractVector && !isempty(x) && all(p -> p isa Pair, x)) && return Pair{String,Any}[string(p.first) => p.second for p in x]
    nothing
end

"""
    portfolio_cpcv(x; assets = nothing, methods = ["equal", "inverse_vol", "min_variance",
                   "risk_parity", "max_sharpe"], n_groups = 6, test_groups = 2, purge = 2,
                   embargo = 2, frequency = "week")

Kombinatorische Kreuzvalidierung von Optimierungsverfahren (CPCV, Lopez de Prado 2018).

Teilt die Historie in `n_groups` zeitlich zusammenhängende Gruppen und bildet alle Kombinationen von
`test_groups` Testgruppen. Je Aufteilung wird auf den übrigen Gruppen optimiert - mit einer Sperrzone
(`purge`) von Perioden an den Grenzen zu den Testgruppen und einem `embargo` danach, damit sich Trainings- und
Testdaten nicht über Autokorrelation beeinflussen - und das Ergebnis auf den Testgruppen bewertet. Statt eines
einzelnen Backtests entsteht so eine Verteilung der Out-of-Sample-Kennzahlen je Verfahren (Lopez de Prado
2018, Kap. 12).

# Argumente
- `x`: Tabelle (RFrame) mit Spalte `date` (Date) und Kursspalten (Kursniveaus) oder Matrix einfacher
  Periodenrenditen als Anteil (siehe `portfolio_optimize()`).
- `assets`: Zeichenvektor der Spalten. `nothing` (Standard) = alle numerischen Spalten außer `date` bzw. alle
  Spalten der Matrix.
- `methods`: Zeichenvektor von Verfahren aus `portfolio_optimize()` (Standard `["equal", "inverse_vol",
  "min_variance", "risk_parity", "max_sharpe"]`) oder benannte Liste von Argumentlisten für
  `portfolio_optimize()` (z. B. `(mv = (method = "min_variance", cov = "ledoit_wolf"),)`).
- `n_groups`: Anzahl Gruppen insgesamt (ganze Zahl >= 2, Standard 6).
  Seit 1.6.4 höchstens 10^8.
- `test_groups`: Anzahl Testgruppen je Aufteilung (ganze Zahl, Standard 2, kleiner als `n_groups`); es gibt
  choose(n_groups, test_groups) Aufteilungen.
- `purge`, `embargo`: Sperrzone und Embargo in Perioden der gewählten Frequenz (Zeilen der Renditen, ganze
  Zahlen >= 0, je Standard 2).
  Seit 1.6.4 höchstens 10^8.
- `frequency`: Siehe `portfolio_optimize()`.
  Seit 1.6.6: bei `"day"` nur gemeinsame Handelstage aller Anlagen (Attribut `filled` aus
  `series_align()`, ohne `filled` die Regel der Indikatoren; fehlende Kurse zählen nicht); die Rendite reicht bis zum
  vorigen gemeinsamen Handelstag (wie `calendar = "intersect"`). Bis 1.6.5 jede Zeile mit Nullrenditen an den
  Feiertagen einzelner Anlagen.

# Rückgabe
Objekt der Klasse `SimLevCPCV` mit

- splits: Tabelle (RFrame) je Verfahren und Aufteilung: `method`, `split`, `return` (arithmetisches Mittel,
  annualisiert, Anteil p. a.), `volatility` (Anteil p. a.), `sharpe` (annualisiert, ohne risikolosen Zins),
  `cdar` (CDaR bei 5 % der kumulierten, nicht aufgezinsten Testrenditen, Anteil).
- summary: Tabelle (RFrame) je Verfahren, absteigend nach mittlerer Sharpe Ratio: `method`, `mean`, `sd`,
  `q10`, `q50`, `q90` (der Sharpe Ratio über die Aufteilungen), `volatility`, `cdar` (Mittel), `best_share`
  (Anteil der Aufteilungen, in denen das Verfahren die höchste Sharpe Ratio hat, 0 bis 1).

sowie `n_splits`, `n_groups`, `test_groups`, `frequency` und `failed` (Tabelle (RFrame) der fehlgeschlagenen
Optimierungen mit `method`, `split`, `message` oder `nothing`). Methode `print`.

# Details
Eingabe und Renditeberechnung wie bei `portfolio_optimize()`; die Gruppen sind etwa gleich lange,
zusammenhängende Abschnitte der Periodenrenditen. Konkret werden vor jeder Testgruppe `purge`
Trainingsperioden entfernt und nach jeder Testgruppe `max(purge, embargo)` Perioden (Sperrzone und Embargo
beginnen beide direkt nach dem Testende; bei 0 entfällt die jeweilige Sperrzone). Trainiert wird mit denselben
Perioden je Jahr wie die Bewertung (bei Kursdaten aus den Daten geschätzt). Die Testgruppen einer Aufteilung
werden für die Kennzahlen aneinandergehängt. Unbekannte Verfahren oder Argumente sind sofort ein Fehler;
Verfahren, deren Optimierung in einer Aufteilung fehlschlägt, fehlen dort (mit Warnung, Einzelheiten in
`failed`); schlagen alle fehl, bricht die Funktion mit der ersten Fehlermeldung ab.

# Literatur
Lopez de Prado, M. (2018), Advances in Financial Machine Learning, Wiley, Kap. 7 und 12.

# Beispiel
```julia
using SimLev, Random
rng = MersenneTwister(1)
R = RFrame("aktien" => 0.002 .+ 0.03 .* randn(rng, 520), "reits" => 0.001 .+ 0.02 .* randn(rng, 520),
           "anleihen" => 0.0005 .+ 0.01 .* randn(rng, 520))
println(portfolio_cpcv(R; methods = ["equal", "inverse_vol", "min_variance"], n_groups = 5, test_groups = 2))
```
"""
function portfolio_cpcv(x; assets = nothing, methods = ["equal", "inverse_vol", "min_variance", "risk_parity", "max_sharpe"],
                        n_groups = 6, test_groups = 2, purge = 2, embargo = 2, frequency = nothing)
    _opt_no_list(x)
    x = SimLev.as_rframe(x)
    frequency = _match_arg(frequency, _FREQS)
    fn = "portfolio_cpcv"                                      # seit 1.6.4 vor der Rechnung
    assets = _opt_check_x(x, assets, fn)
    D = SimLev.Dependence
    # seit 1.6.4 Bausteine der Tabelle eingabe (ohne Wert); Obergrenze
    n_groups = D._e4_count(n_groups, fn, "n_groups"; lo = 2); test_groups = D._e4_count(test_groups, fn, "test_groups")
    purge = D._e4_count(purge, fn, "purge"; lo = 0); embargo = D._e4_count(embargo, fn, "embargo"; lo = 0)
    ng = Int(n_groups); tg = Int(test_groups); purge = Int(purge); embargo = Int(embargo)
    tg >= ng && chk_stop("c.m_portfolio_cpcv")
    if methods isa AbstractString || (methods isa Union{AbstractVector,Tuple} && all(m -> m isa AbstractString, methods))
        methods = D._e4_names(methods, fn, "methods"; no_date = false)
    end
    rr = _opt_returns(x, assets, frequency)
    A = rr.R
    cn = rr.cn
    Tn = size(A, 1)
    specs = if methods isa AbstractString
        Pair{String,Any}[String(methods) => RList("method" => String(methods))]
    elseif methods isa AbstractVector && !isempty(methods) && all(m -> m isa AbstractString, methods)
        Pair{String,Any}[String(m) => RList("method" => String(m)) for m in methods]
    else
        p = _as_pairs(methods)
        (p === nothing || isempty(p) || any(q -> q.first == "", p)) &&
            chk_stop("c.m_portfolio_cpcv_2")
        p
    end
    allowed_args = [a for a in _PO_FORMALS if !(a in ("x", "assets", "frequency"))]
    spec_pairs = Vector{Vector{Pair{String,Any}}}()
    for (nm, sp) in specs
        sp_p = (sp isa AbstractVector && isempty(sp)) || (sp isa NamedTuple && isempty(sp)) ? Pair{String,Any}[] : _as_pairs(sp)
        (sp_p === nothing || any(q -> q.first == "", sp_p)) &&
            chk_stop("c.m_portfolio_cpcv_3", nm)
        mi = findfirst(q -> q.first == "method", sp_p)
        mi !== nothing && sp_p[mi].second !== nothing && !(SimLev.chk_scalar(sp_p[mi].second) isa AbstractString) &&
            SimLev.chk_stop("text", fn, "methods\$$nm\$method")   # seit 1.6.4
        if mi !== nothing && sp_p[mi].second !== nothing && !(sp_p[mi].second in _METHODS)
            error(SimLev.chk_msg("m.portfolio_cpcv", sp_p[mi].second, join(_METHODS, ", ")))
        end
        bad = _unique([q.first for q in sp_p if !(q.first in allowed_args)])
        isempty(bad) || chk_stop("c.m_portfolio_cpcv_4", nm, _q(bad))
        push!(spec_pairs, sp_p)
    end
    grp = SimLev.RStats.cut(collect(1.0:Float64(Tn)), Float64(ng); labels = false)
    grp = Int[Int(g) for g in (grp isa RVector ? grp.values : grp)]
    combos = _combn(ng, tg)
    r_method = String[]; r_split = Int[]; r_ret = Float64[]; r_vol = Float64[]; r_sh = Float64[]; r_cdar = Float64[]
    f_method = String[]; f_split = Int[]; f_msg = String[]
    warned = String[]
    ppy = rr.ppy
    for (cidx, comb) in enumerate(combos)
        test = Bool[g in comb for g in grp]
        train = .!test
        function drop_rows(a, b)
            a = max(1, a); b = min(Tn, b)
            b >= a && (train[a:b] .= false)
        end
        tv = Int.(test)
        starts = findall(==(1), diff(vcat(0, tv)))
        ends = findall(==(-1), diff(vcat(tv, 0)))
        for s0 in starts
            drop_rows(s0 - purge, s0 - 1)
        end
        for e in ends
            drop_rows(e + 1, e + max(purge, embargo))
        end
        Rtr = _opt_returns_obj(A[train, :], cn, ppy)
        Rte = A[test, :]
        for (si, (nm, _)) in enumerate(specs)
            kw = Dict{Symbol,Any}(Symbol(q.first) => q.second for q in spec_pairs[si])
            handler = function (_)
                nm in warned && return false
                push!(warned, nm)
                true
            end
            w = try
                _with_bounds_handler(handler) do
                    portfolio_optimize(Rtr; frequency = frequency, kw...)["weights"]
                end
            catch e
                e isa InterruptException && rethrow()
                push!(f_method, nm); push!(f_split, cidx); push!(f_msg, _errmsg(e))
                nothing
            end
            w === nothing && continue
            wv = Float64[w[c] for c in cn]
            r = _mat_vec(Rte, wv)
            mr = SimLev.r_mean(r)
            sr = SimLev.r_sd(r)
            push!(r_method, nm); push!(r_split, cidx); push!(r_ret, mr * ppy); push!(r_vol, sr * sqrt(ppy))
            push!(r_sh, mr / sr * sqrt(ppy)); push!(r_cdar, _cdar_hist(r, 0.05))
        end
    end
    fl = isempty(f_method) ? nothing : RFrame("method" => f_method, "split" => f_split, "message" => f_msg)
    if isempty(r_method)
        chk_stop("m.drop_rows", f_method[1], f_split[1], f_msg[1])
    end
    if fl !== nothing
        _warn(SimLev.chk_msg("m.drop_rows_2", length(f_method), length(combos) * length(specs), f_method[1], f_split[1], f_msg[1]))
    end
    sp = RFrame("method" => r_method, "split" => r_split, "return" => r_ret, "volatility" => r_vol, "sharpe" => r_sh,
                "cdar" => r_cdar)
    ms = sort(unique(r_method); alg = MergeSort, lt = SimLev.RStats.r_isless)   # split(): Stufen nach R's Kollation
    s_mean = Float64[]; s_sd = Float64[]; s_q10 = Float64[]; s_q50 = Float64[]; s_q90 = Float64[]
    s_vol = Float64[]; s_cdar = Float64[]
    for m in ms
        ix = findall(==(m), r_method)
        v = r_sh[ix]
        push!(s_mean, SimLev.r_mean(v)); push!(s_sd, SimLev.r_sd(v)); push!(s_q10, _quantile(v, 0.1))
        q50 = SimLev.RStats.median(v)
        push!(s_q50, Float64(q50 isa AbstractArray ? first(q50) : q50)); push!(s_q90, _quantile(v, 0.9))
        push!(s_vol, SimLev.r_mean(r_vol[ix])); push!(s_cdar, SimLev.r_mean(r_cdar[ix]))
    end
    best = String[]
    for s in sort(unique(r_split))
        ix = findall(==(s), r_split)
        push!(best, r_method[ix][something(_which_max(r_sh[ix]), 0)])
    end
    s_best = Float64[_mean_lgl(best .== m) for m in ms]
    o = _order_desc(s_mean)
    summ = RFrame("method" => ms[o], "mean" => s_mean[o], "sd" => s_sd[o], "q10" => s_q10[o], "q50" => s_q50[o],
                  "q90" => s_q90[o], "volatility" => s_vol[o], "cdar" => s_cdar[o], "best_share" => s_best[o])
    res = RList(; class = "SimLevCPCV")
    res["splits"] = sp
    res["summary"] = summ
    res["n_splits"] = length(combos)
    res["n_groups"] = n_groups
    res["test_groups"] = test_groups
    res["frequency"] = frequency
    res["failed"] = fl
    res
end

"`order(-x)` (stabil, -0 = 0, NA/NaN zuletzt)."
function _order_desc(x::Vector{Float64})
    idx = collect(eachindex(x))
    lt = function (i, j)
        a = -x[i]; b = -x[j]
        isnan(a) && return false
        isnan(b) && return true
        a < b
    end
    sort!(idx; alg = Base.Sort.MergeSort, lt = lt)
end

"`print.SimLevCPCV`."
function print_SimLevCPCV(io::IO, x)
    s = x["summary"]
    col(f, v) = String[_sprintf(f, Float64(z)) for z in v]
    df = RFrame("Verfahren" => collect(s["method"]), "Sharpe Mittel" => col("%.3f", s["mean"]),
                "Sharpe Sd" => col("%.3f", s["sd"]), "10 %" => col("%.3f", s["q10"]), "90 %" => col("%.3f", s["q90"]),
                "Vola" => col("%.2f %%", 100 .* s["volatility"]), "CDaR" => col("%.2f %%", 100 .* s["cdar"]),
                "bestes Verfahren" => col("%.0f %%", 100 .* s["best_share"]))
    print(io, _sprintf("CPCV: %d Gruppen, je %d Testgruppen, %d Aufteilungen (%s)\n\n", x["n_groups"], x["test_groups"],
                       x["n_splits"], x["frequency"]), _print_df(df; row_names = false), "\n")
    nothing
end
print_SimLevCPCV(x) = print_SimLevCPCV(stdout, x)

# ═══════════════════════════════════════════════════════════════════════════
# Grafiken (SVG)
# ═══════════════════════════════════════════════════════════════════════════

# Bausteine `_alloc_*` (Stil Allokationsgrafiken) in svg.jl.

"""
    plot_SimLevOptimization(x; file = nothing, width = 700, height = 420)

`plot.SimLevOptimization`: Gewichte und Risikoanteile je Anlage als gruppierte
Balken (SVG). Liefert `(svg, data)`; `data["weights"]`: `asset`, `weight`,
`risk_share` (Anteile). Über `r_plot` entsteht daraus ein `SimLevPlot`.
"""
function plot_SimLevOptimization(x; file = nothing, width = 700, height = 420)
    r = x["risk"]
    a = collect(r["asset"]); w = 100 .* _asvec(r["weight"]); s = 100 .* _asvec(r["risk_share"])
    vals = filter(isfinite, vcat(w, s, 0.0))
    ymax = maximum(vals) * 1.08
    ymin = min(0.0, minimum(vals))
    L, R, T, B = 60.0, 20.0, 40.0, 50.0
    pw = width - L - R; ph = height - T - B
    py(v) = T + ph * (1 - (v - ymin) / (ymax - ymin))
    io = IOBuffer()
    println(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\">")
    println(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>")
    println(io, "<text x=\"$(width/2)\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">$(_esc("Gewichte und Risikoanteile ($(x["method"]))"))</text>")
    for t in _alloc_ticks(ymin, ymax)
        println(io, "<line x1=\"$L\" x2=\"$(L+pw)\" y1=\"$(_alloc_c(py(t)))\" y2=\"$(_alloc_c(py(t)))\" stroke=\"#e5e5e5\"/>")
        println(io, "<text x=\"$(L-6)\" y=\"$(_alloc_c(py(t)+4))\" text-anchor=\"end\" font-size=\"11\">$(_alloc_c(t))</text>")
    end
    println(io, "<text x=\"16\" y=\"$(T+ph/2)\" font-size=\"12\" transform=\"rotate(-90 16 $(T+ph/2))\" text-anchor=\"middle\">%</text>")
    K = length(a)
    gw = pw / max(K, 1)
    for k in 1:K
        x0 = L + (k - 1) * gw + gw * 0.15
        bw = gw * 0.35
        for (j, (v, col)) in enumerate(((w[k], "#2C6E9B"), (s[k], "#B5562B")))
            isfinite(v) || continue
            y1 = py(max(v, 0.0)); y0 = py(min(v, 0.0))
            println(io, "<rect x=\"$(_alloc_c(x0 + (j-1)*bw))\" y=\"$(_alloc_c(y1))\" width=\"$(_alloc_c(bw))\" height=\"$(_alloc_c(y0-y1))\" fill=\"$col\"/>")
        end
        println(io, "<text x=\"$(_alloc_c(L + (k-0.5)*gw))\" y=\"$(T+ph+18)\" text-anchor=\"middle\" font-size=\"11\">$(_esc(a[k]))</text>")
    end
    for (j, (lab, col)) in enumerate((("Gewicht", "#2C6E9B"), ("Risikoanteil", "#B5562B")))
        yy = T + 6 + (j - 1) * 16
        println(io, "<rect x=\"$(L+pw-110)\" y=\"$(yy)\" width=\"10\" height=\"10\" fill=\"$col\"/>")
        println(io, "<text x=\"$(L+pw-95)\" y=\"$(yy+9)\" font-size=\"11\">$lab</text>")
    end
    println(io, "</svg>")
    svg = String(take!(io))
    file === nothing || write(String(file), svg)
    # dargestellte Werte (Anteile wie im Ergebnis, nicht ×100)
    data = SimLev.RList("weights" => SimLev.RFrame("asset" => String[string(v) for v in a],
                                                   "weight" => _asvec(r["weight"]), "risk_share" => _asvec(r["risk_share"])))
    return (svg, data)
end

"""
    plot_SimLevFrontier(x; file = nothing, width = 700, height = 480)

`plot.SimLevFrontier`: Effizienzgrenze (Linie) mit Einzelanlagen und dem
Punkt mit der höchsten Sharpe Ratio (SVG). Liefert `(svg, data)` mit
`frontier`, `assets` (`asset`, `volatility`, `expected_return`, Anteile p. a.)
und `max_sharpe`; über `r_plot` entsteht daraus ein `SimLevPlot`.
"""
function plot_SimLevFrontier(x; file = nothing, width = 700, height = 480)
    f = x["frontier"]; a = x["assets"]
    fv = 100 .* _asvec(f["volatility"]); fr = 100 .* _asvec(f["expected_return"])
    av = 100 .* _asvec(a["volatility"]); ar = 100 .* _asvec(a["expected_return"])
    xmax = 1.18 * maximum(filter(isfinite, vcat(fv, av, 1e-9)))
    ys = filter(isfinite, vcat(fr, ar))
    ymin = minimum(ys) - 0.3; ymax = maximum(ys) + 0.3
    L, R, T, B = 60.0, 20.0, 40.0, 50.0
    pw = width - L - R; ph = height - T - B
    px(v) = L + pw * v / xmax
    py(v) = T + ph * (1 - (v - ymin) / (ymax - ymin))
    io = IOBuffer()
    println(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"$width\" height=\"$height\" viewBox=\"0 0 $width $height\" font-family=\"sans-serif\">")
    println(io, "<rect width=\"100%\" height=\"100%\" fill=\"white\"/>")
    println(io, "<text x=\"$(width/2)\" y=\"22\" text-anchor=\"middle\" font-size=\"15\" font-weight=\"bold\">Effizienzgrenze</text>")
    for t in _alloc_ticks(0.0, xmax)
        println(io, "<line x1=\"$(_alloc_c(px(t)))\" x2=\"$(_alloc_c(px(t)))\" y1=\"$T\" y2=\"$(T+ph)\" stroke=\"#e5e5e5\"/>")
        println(io, "<text x=\"$(_alloc_c(px(t)))\" y=\"$(T+ph+16)\" text-anchor=\"middle\" font-size=\"11\">$(_alloc_c(t))</text>")
    end
    for t in _alloc_ticks(ymin, ymax)
        println(io, "<line x1=\"$L\" x2=\"$(L+pw)\" y1=\"$(_alloc_c(py(t)))\" y2=\"$(_alloc_c(py(t)))\" stroke=\"#e5e5e5\"/>")
        println(io, "<text x=\"$(L-6)\" y=\"$(_alloc_c(py(t)+4))\" text-anchor=\"end\" font-size=\"11\">$(_alloc_c(t))</text>")
    end
    println(io, "<text x=\"$(L+pw/2)\" y=\"$(height-10)\" text-anchor=\"middle\" font-size=\"12\">Volatilität (% p. a.)</text>")
    println(io, "<text x=\"16\" y=\"$(T+ph/2)\" font-size=\"12\" transform=\"rotate(-90 16 $(T+ph/2))\" text-anchor=\"middle\">Rendite (% p. a., historisch)</text>")
    pts = join(("$(_alloc_c(px(v))),$(_alloc_c(py(r)))" for (v, r) in zip(fv, fr) if isfinite(v) && isfinite(r)), " ")
    println(io, "<polyline points=\"$pts\" fill=\"none\" stroke=\"#2C6E9B\" stroke-width=\"2\"/>")
    for (k, nm) in enumerate(a["asset"])
        println(io, "<circle cx=\"$(_alloc_c(px(av[k])))\" cy=\"$(_alloc_c(py(ar[k])))\" r=\"4\" fill=\"#B5562B\"/>")
        println(io, "<text x=\"$(_alloc_c(px(av[k])))\" y=\"$(_alloc_c(py(ar[k]) - 8))\" text-anchor=\"middle\" font-size=\"10\">$(_esc(nm))</text>")
    end
    k = _front_best(f)
    if k > 0
        cx = px(fv[k]); cy = py(fr[k])
        println(io, "<polygon points=\"$(_alloc_c(cx)),$(_alloc_c(cy-6)) $(_alloc_c(cx-5)),$(_alloc_c(cy+4)) $(_alloc_c(cx+5)),$(_alloc_c(cy+4))\" fill=\"#3E8E5A\"/>")
    end
    println(io, "</svg>")
    svg = String(take!(io))
    file === nothing || write(String(file), svg)
    # dargestellte Werte (Anteile wie im Ergebnis, nicht ×100); max_sharpe: Punkt mit der höchsten Sharpe Ratio
    fvol = _asvec(f["volatility"]); fret = _asvec(f["expected_return"])
    data = SimLev.RList("frontier" => SimLev.RFrame("volatility" => fvol, "expected_return" => fret),
                        "assets" => SimLev.RFrame("asset" => String[string(v) for v in a["asset"]],
                                                  "volatility" => _asvec(a["volatility"]),
                                                  "expected_return" => _asvec(a["expected_return"])),
                        "max_sharpe" => SimLev.RFrame("volatility" => k > 0 ? [fvol[k]] : Float64[],
                                                      "expected_return" => k > 0 ? [fret[k]] : Float64[]))
    return (svg, data)
end

function __init__()
    SimLev.register_print!("SimLevOptimization", print_SimLevOptimization)
    SimLev.register_print!("SimLevFrontier", print_SimLevFrontier)
    SimLev.register_print!("SimLevCPCV", print_SimLevCPCV)
    SimLev.register_plot!("SimLevOptimization", SimLev._plot_method(plot_SimLevOptimization, "SimLevOptimization"))
    SimLev.register_plot!("SimLevFrontier", SimLev._plot_method(plot_SimLevFrontier, "SimLevFrontier"))
end

end # module

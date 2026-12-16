# julia/src/abh_slib_dep.jl – Kennzahlen der Abhängigkeit und Copula-Szenarien (seit 1.7.0; core/slc_abh_dep.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Tail-Abhängigkeit (dep_tail), Regimegrenzen (dep_regime_breaks),
# Kennzahlen je Regime (dep_cond_stats), Bootstrap der Regimevergleiche (dep_boot), unbedingter Teil von
# dependence_analysis (dep_basis), Kennzahlen und Auswertung von dependence_validate (dep_pair_stats, dep_path_pick,
# dep_paths_sum), DCC (dep_dcc) und Copula-Szenarien (scen_cop_fit, scen_cop_draw, scen_cop_margins); Aufrufer
# abh_dependence.jl und die Szenarien. Gegenstücke: r/src/b_abh.cpp, python/src/_ext_abh.cpp. Die Aufrufer prüfen die
# Eingaben und setzen Namen und Texte; gezogen wird auf einer Kopie des Zustands.

"""Tail-Abhängigkeit (`sl_dep_tail`): u, v nothing = endliche Paare und Ränge im Kern -> (tab np x 6, m, code)."""
function dep_tail(x::Vector{Float64}, y::Vector{Float64}, u, v, nf::Float64, p::Vector{Float64}; regel::Integer = 0)
    tab = Matrix{Float64}(undef, length(p), 6); m = Ref{Int64}(0); code = Ref{Cint}(0)
    pu = u === nothing ? Ptr{Float64}(C_NULL) : u; pv = v === nothing ? Ptr{Float64}(C_NULL) : v
    nu = u === nothing ? Int64(0) : Int64(length(u)); nv = v === nothing ? Int64(0) : Int64(length(v))
    cx = _ctx()
    s = ccall((:sl_dep_tail, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64,
               Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Ref{Int64}, Ref{Cint}),
              cx, length(x), x, Int64(length(y)), y, nu, pu, nv, pv, nf, length(p), p, regel, Int64(length(tab)), tab,
              m, code)
    _finish(cx, s)
    return tab, Int(m[]), Int(code[])
end

"Innere Regimegrenzen aus k Quantilsgruppen (`sl_dep_regime_breaks`)."
function dep_regime_breaks(cv::Vector{Float64}, k::Integer)
    br = Vector{Float64}(undef, k); nb = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_dep_regime_breaks, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64},
              Ref{Cint}), cx, length(cv), cv, k, Int64(length(br)), br, nb)
    _finish(cx, s)
    return br[1:nb[]]
end

"Kennzahlen je Paar und Regime (`sl_dep_cond_stats`) -> (tab (npair nlev) x 10, mean_state, warn)."
function dep_cond_stats(X::Matrix{Float64}, cv::Vector{Float64}, reg::Vector{Int32}, nlev::Integer, pi::Vector{Int32},
                        pj::Vector{Int32}, ppy::Float64, tail_q::Float64; regel::Integer = 0)
    R = length(pi) * nlev
    tab = Matrix{Float64}(undef, R, 10); ms = Vector{Float64}(undef, nlev); w = Vector{Cint}(undef, R)
    cx = _ctx()
    s = ccall((:sl_dep_cond_stats, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Cint, Int64,
               Ptr{Int32}, Int64, Ptr{Int32}, Float64, Float64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
               Ptr{Cint}),
              cx, size(X, 1), size(X, 2), Int64(length(X)), X, Int64(length(cv)), cv, Int64(length(reg)), reg, nlev,
              length(pi), pi, Int64(length(pj)), pj, ppy, tail_q, regel, Int64(length(tab)), tab, Int64(length(ms)), ms,
              Int64(length(w)), w)
    _finish(cx, s)
    return tab, ms, w
end

"""Bootstrap der Regimevergleiche (`sl_dep_boot`) aus dem Strom; cs Tabelle von `dep_cond_stats` -> (ci npair x nlev x 2,
dif npair x 8 (mit den Schätzwerten der Differenz in Spalte 7, 8), nfin npair x 2)."""
function dep_boot(X::Matrix{Float64}, reg::Vector{Int32}, nlev::Integer, pi::Vector{Int32}, pj::Vector{Int32},
                  B::Integer, block::Float64, cs::Matrix{Float64}, stream; regel::Integer = 0)
    np = length(pi)
    size(cs) == (np * nlev, 10) || error("interner Fehler: dep_boot cs")
    _draw(stream) do st
        ci = Array{Float64}(undef, np, nlev, 2); dif = Matrix{Float64}(undef, np, 8); nf = Matrix{Int64}(undef, np, 2)
        cx = _ctx()
        s = ccall((:sl_dep_boot, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Cint, Int64,
                   Ptr{Int32}, Int64, Ptr{Int32}, Int64, Float64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Int64,
                   Ptr{Float64}, Int64, Ptr{Int64}),
                  cx, st, size(X, 1), size(X, 2), Int64(length(X)), X, Int64(length(reg)), reg, nlev, np, pi,
                  Int64(length(pj)), pj, B, block, Int64(length(cs)), cs, regel, Int64(length(ci)), ci,
                  Int64(length(dif)), dif, Int64(length(nf)), nf)
        _finish(cx, s)
        (ci, dif, nf)
    end
end

"""Unbedingter Teil von dependence_analysis (`sl_dep_basis`): window NaN = aus ppy -> (ppy, window, C d x d x 3,
sd0 (3), tail npair x nq x 6, ptab npair x (3 + 2 nq))."""
function dep_basis(X::Matrix{Float64}, day::Vector{Float64}, window::Float64, q::Vector{Float64}; regel::Integer = 0)
    n, d = size(X); nq = length(q); np = div(d * (d - 1), 2)
    C = Array{Float64}(undef, d, d, 3); sd0 = zeros(Cint, 3); tl = Array{Float64}(undef, np, nq, 6)
    pt = Matrix{Float64}(undef, np, 3 + 2 * nq); ppy = Ref{Float64}(0.0); w = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_dep_basis, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}, Cint,
               Ref{Float64}, Ref{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cint}, Int64, Ptr{Float64}, Int64,
               Ptr{Float64}),
              cx, n, d, Int64(length(X)), X, Int64(length(day)), day, window, nq, q, regel, ppy, w, Int64(length(C)), C,
              Int64(length(sd0)), sd0, Int64(length(tl)), tl, Int64(length(pt)), pt)
    _finish(cx, s)
    return ppy[], w[], C, sd0, tl, pt
end

"Kennzahlen einer Matrix für dependence_validate (`sl_dep_pair_stats`) -> (out 5 npair, code, wo, warn)."
function dep_pair_stats(L::Matrix{Float64}, agg::Integer, q::Float64; regel::Integer = 0)
    d = size(L, 2); np = div(d * (d - 1), 2)
    out = Vector{Float64}(undef, 5 * np); w = Vector{Cint}(undef, np); code = Ref{Cint}(0); wo = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_dep_pair_stats, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Float64, Cint, Int64, Ptr{Float64}, Ref{Cint},
               Ref{Int64}, Int64, Ptr{Cint}),
              cx, size(L, 1), d, Int64(length(L)), L, agg, q, regel, Int64(length(out)), out, code, wo,
              Int64(length(w)), w)
    _finish(cx, s)
    return out, Int(code[]), Int(wo[]), w
end

"Auswahl der Pfade (`sl_dep_path_pick`) -> Pfadnummern (1-basiert)."
function dep_path_pick(npath::Integer, max_paths::Float64; regel::Integer = 0)
    m = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_dep_path_pick, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Float64, Cint, Int64, Ptr{Int32}, Ref{Int64}),
              cx, npath, max_paths, regel, Int64(0), C_NULL, m)
    _finish(cx, s)
    idx = Vector{Int32}(undef, m[])
    cx = _ctx()
    s = ccall((:sl_dep_path_pick, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Float64, Cint, Int64, Ptr{Int32}, Ref{Int64}),
              cx, npath, max_paths, regel, Int64(length(idx)), idx, m)
    _finish(cx, s)
    return idx
end

"Auswertung über die Pfade (`sl_dep_paths_sum`) -> Matrix nm x 4 (median, p05, p95, percentile)."
function dep_paths_sum(P::Matrix{Float64}, h::Vector{Float64})
    out = Matrix{Float64}(undef, length(h), 4)
    cx = _ctx()
    s = ccall((:sl_dep_paths_sum, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Float64},
              Int64, Ptr{Float64}), cx, length(h), size(P, 2), Int64(length(P)), P, Int64(length(h)), h,
              Int64(length(out)), out)
    _finish(cx, s)
    return out
end

"DCC ab den Residuen (`sl_dep_dcc`) -> (Qbar, a, b, nll, Rt, code, flat, ij, test = (loglik_const, lr, p))."
function dep_dcc(Z::Matrix{Float64}; regel::Integer = 0)
    n, k = size(Z)
    Qb = Matrix{Float64}(undef, k, k); Rt = Matrix{Float64}(undef, n, div(k * (k - 1), 2))
    fl = zeros(UInt8, k); ij = zeros(Int32, 2); a = Ref(0.0); b = Ref(0.0); nll = Ref(0.0); code = Ref{Cint}(0)
    te = Vector{Float64}(undef, 3)
    cx = _ctx()
    s = ccall((:sl_dep_dcc, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Ref{Float64}, Ref{Float64},
               Ref{Float64}, Int64, Ptr{Float64}, Ref{Cint}, Ptr{UInt8}, Int64, Ptr{Int32}, Int64, Ptr{Float64}),
              cx, n, k, Int64(length(Z)), Z, regel, Int64(length(Qb)), Qb, a, b, nll, Int64(length(Rt)), Rt, code, fl,
              Int64(length(ij)), ij, Int64(length(te)), te)
    _finish(cx, s)
    return Qb, a[], b[], nll[], Rt, Int(code[]), fl .!= 0, Int.(ij), te
end

"""Anpassung des elliptischen Wegs von scenario_copula (`sl_scen_cop_fit`): fam 0 = t, 1 = gaussian ->
(R k x k, nu, korr, rand, sdk, flat)."""
function scen_cop_fit(X::Matrix{Float64}, fam::Integer, nth::Integer)
    T, k = size(X)
    R = Matrix{Float64}(undef, k, k); flat = zeros(UInt8, k)
    nu = Ref{Float64}(0.0); korr = Ref{Cint}(0); rnd = Ref{Cint}(0); sdk = Ref{Cint}(0)
    cx = _ctx_intr()
    s = ccall((:sl_scen_cop_fit, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Cint, Cint, Int64, Ptr{Float64}, Ref{Float64}, Ref{Cint},
               Ref{Cint}, Ref{Cint}, Ptr{UInt8}),
              cx, T, Cint(k), Int64(length(X)), X, Cint(fam), Cint(nth), Int64(length(R)), R, nu, korr, rnd, sdk, flat)
    if s == _SL_EINTR
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
        throw(InterruptException())
    end
    _finish(cx, s)
    return R, nu[], korr[] != 0, Int(rnd[]), sdk[] != 0, flat .!= 0
end

"""Ziehung des elliptischen Wegs (`sl_scen_cop_draw`) -> (Z n x k, hits, drawn); Zustand von `stream` fortgeschrieben."""
function scen_cop_draw(R::Matrix{Float64}, nu::Float64, n::Integer, st::Vector{Int32}, lo::Vector{Float64},
                       hi::Vector{Float64}, nth::Integer; stream = nothing)
    k = size(R, 1)
    (size(R, 2) == k && length(lo) == length(st) && length(hi) == length(st)) || error("interner Fehler: scen_cop_draw")
    Z = Matrix{Float64}(undef, Int(n), k); hits = Ref{Int64}(0); drawn = Ref{Float64}(0.0)
    _draw(stream) do sr
        cx = _ctx_intr()
        s = ccall((:sl_scen_cop_draw, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Int64, Cint, Int64, Ptr{Float64}, Float64, Cint, Ptr{Int32}, Int64,
                   Ptr{Float64}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Ref{Int64}, Ref{Float64}),
                  cx, sr, Int64(n), Cint(k), Int64(length(R)), R, nu, Cint(length(st)), st, Int64(length(lo)), lo,
                  Int64(length(hi)), hi, Cint(nth), Int64(length(Z)), Z, hits, drawn)
        if s == _SL_EINTR
            ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
            throw(InterruptException())
        end
        _finish(cx, s)
        nothing
    end
    return Z, Int(hits[]), drawn[]
end

"""Ränder und Zusammenfassung (`sl_scen_cop_margins`): art 0 = t, 1 = Gauß, 2 = Z gleichverteilt (Vine) ->
(Y n x k, summ k x 4, C k x k, sd0)."""
function scen_cop_margins(X::Matrix{Float64}, Z::Matrix{Float64}, art::Integer, nu::Float64, nth::Integer)
    T, k = size(X); n = size(Z, 1)
    size(Z, 2) == k || error("interner Fehler: scen_cop_margins")
    Y = Matrix{Float64}(undef, n, k); summ = Matrix{Float64}(undef, k, 4); C = Matrix{Float64}(undef, k, k)
    sd0 = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_scen_cop_margins, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Int64, Ptr{Float64}, Cint, Float64, Cint, Int64,
               Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Cint}),
              cx, T, Cint(k), Int64(length(X)), X, Int64(n), Int64(length(Z)), Z, Cint(art), nu, Cint(nth),
              Int64(length(Y)), Y, Int64(length(summ)), summ, Int64(length(C)), C, sd0)
    _finish(cx, s)
    return Y, summ, C, sd0[] != 0
end

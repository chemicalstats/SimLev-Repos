# julia/src/abh_slib_cop.jl – bivariate Copula-Familien und Vine (seit 1.6.6; core/slc_abh_cop.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Auswertung (cop_eval), Kendalls tau und zurück (cop_tau, cop_tau_par),
# Tail-Koeffizienten (cop_tail), Anpassung (cop_fit), Auswahl (cop_select), Unabhängigkeitstest (cop_indep_test) und
# Vine (vine_fit, vine_order, vine_sim); Aufrufer abh_dependence.jl und abh_vine.jl. Gegenstücke: r/src/b_abh.cpp,
# python/src/_ext_abh.cpp. Die Aufrufer prüfen die Eingaben und bauen die Ergebnisobjekte.

const COP_R_LEN = 8   # SL_COP_R_LEN: par1, par2, nll, k, aic, bic, edge, flag

_cpar(par) = (p = zeros(Float64, 2); for (i, x) in enumerate(par); i <= 2 && (p[i] = Float64(x)); end; p)

"Auswertung `what` (0 Log-Dichte, 1 h1(u | v), 2 h2(v | u), 3 h1⁻¹, 4 h2⁻¹, 5 Verteilung): `(out, flag)`."
function cop_eval(fam::Integer, rot::Integer, par, u::Vector{Float64}, v::Vector{Float64}, what::Integer)
    length(u) == length(v) || error("interner Fehler: cop_eval Längen")
    out = Vector{Float64}(undef, length(u)); flag = Ref{Cint}(0); p = _cpar(par)
    cx = _ctx()
    s = ccall((:sl_cop_eval, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Cint,
               Ptr{Float64}, Ptr{Cint}),
              cx, Cint(fam), Cint(rot), Int64(length(p)), p, Int64(length(u)), u, Int64(length(v)), v, Cint(what),
              Cint(nthreads()), out, flag)
    _finish(cx, s)
    return out, flag[] != 0
end

"Kendalls tau des Modells (`sl_cop_tau`)."
function cop_tau(fam::Integer, rot::Integer, par)
    t = Ref{Float64}(0.0); p = _cpar(par)
    cx = _ctx()
    s = ccall((:sl_cop_tau, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Ptr{Float64}),
              cx, Cint(fam), Cint(rot), Int64(length(p)), p, t)
    _finish(cx, s)
    return t[]
end

"Erster Parameter zu tau (`sl_cop_tau_par`; `par[2]` fest bei t und Tawn)."
function cop_tau_par(fam::Integer, rot::Integer, tau::Real, par)
    r = Ref{Float64}(0.0); p = _cpar(par)
    cx = _ctx()
    s = ccall((:sl_cop_tau_par, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Float64, Int64, Ptr{Float64}, Ptr{Float64}),
              cx, Cint(fam), Cint(rot), Float64(tau), Int64(length(p)), p, r)
    _finish(cx, s)
    return r[]
end

"Tail-Koeffizienten `[unten, oben]` (`sl_cop_tail`)."
function cop_tail(fam::Integer, rot::Integer, par)
    lam = zeros(Float64, 2); p = _cpar(par)
    cx = _ctx()
    s = ccall((:sl_cop_tail, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
              cx, Cint(fam), Cint(rot), Int64(length(p)), p, Int64(length(lam)), lam)
    _finish(cx, s)
    return lam
end

"Anpassung einer Familie (`sl_cop_fit`): `COP_R_LEN` Ergebnisfelder und die Tail-Koeffizienten unten, oben; `opt` =
Schalter `SL_COP_FIT_*` (seit 1.7.0; 1 = Güte an den gezeigten Parametern)."
function cop_fit(fam::Integer, rot::Integer, u::Vector{Float64}, v::Vector{Float64}; opt::Integer = 0)
    length(u) == length(v) || error("interner Fehler: cop_fit Längen")
    r = zeros(Float64, COP_R_LEN + 2)
    cx = _ctx_intr()
    s = ccall((:sl_cop_fit, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Cint, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}),
              cx, Cint(fam), Cint(rot), Cint(opt), Int64(length(u)), u, Int64(length(v)), v, Cint(nthreads()),
              Int64(length(r)), r)
    if s == 0
        lam = zeros(Float64, 2)
        if ccall((:sl_cop_npar, LIBSLC), Cint, (Cint,), Cint(fam)) > 0
            p = r[1:2]
            s = ccall((:sl_cop_tail, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}),
                      cx, Cint(fam), Cint(rot), Int64(length(p)), p, Int64(length(lam)), lam)
        end
        r[COP_R_LEN + 1] = lam[1]; r[COP_R_LEN + 2] = lam[2]
    end
    if s == _SL_EINTR   # Strg-C während der Schätzung
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
        throw(InterruptException())
    end
    _finish(cx, s)
    return r
end

"Auswahl unter Kandidaten (`sl_cop_select`, crit 0 AIC, 1 BIC): `(Matrix nc × COP_R_LEN, best)` mit best 1-basiert."
function cop_select(fam::Vector{<:Integer}, rot::Vector{<:Integer}, crit::Integer, u::Vector{Float64}, v::Vector{Float64})
    nc = length(fam)
    nc == length(rot) && nc >= 1 && length(u) == length(v) || error("interner Fehler: cop_select Längen")
    r = zeros(Float64, COP_R_LEN * nc); best = Ref{Cint}(-1)
    cr = Cint.(rot)
    cx = _ctx_intr()
    s = ccall((:sl_cop_select, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Ptr{Cint}, Int64, Ptr{Cint}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint,
               Int64, Ptr{Float64}, Ptr{Cint}),
              cx, Cint(nc), Cint.(fam), Int64(length(cr)), cr, Cint(crit), Int64(length(u)), u, Int64(length(v)), v,
              Cint(nthreads()), Int64(length(r)), r, best)
    if s == _SL_EINTR   # Strg-C während der Schätzung
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
        throw(InterruptException())
    end
    _finish(cx, s)
    return permutedims(reshape(r, COP_R_LEN, nc)), Int(best[]) + 1
end

"Unabhängigkeitstest nach Genest & Favre (2007): `(stat, p)`."
function cop_indep_test(n::Integer, tau::Real)
    st = Ref{Float64}(0.0); p = Ref{Float64}(0.0)
    ccall((:sl_cop_indep_test, LIBSLC), Cvoid, (Int64, Float64, Ptr{Float64}, Ptr{Float64}), Int64(n), Float64(tau), st, p)
    return st[], p[]
end

# ── Vine-Copulas (seit 1.6.6; core/slc_abh_vine.h) ──

const VINE_I_LEN = 9   # SL_VINE_I_LEN: tree, var1, var2, fam, rot, npar, edge, row, col
const VINE_D_LEN = 8   # SL_VINE_D_LEN: par1, par2, tau, loglik, aic, bic, lambda_lower, lambda_upper

"Vine-Anpassung (`sl_vine_fit`) auf U (n × d): `(M, EI, EG, ED, TM, info)` (Matrizen spaltenweise wie R)."
function vine_fit(U::Matrix{Float64}, cfam::Vector{<:Integer}, crot::Vector{<:Integer}, structure::Integer,
                  trunc::Integer, crit::Integer, level::Real, order)
    n, d = size(U)
    d >= 2 && length(cfam) == length(crot) || error("interner Fehler: vine_fit Längen")
    ne = d * (d - 1) ÷ 2; gmax = max(d - 2, 1)
    M = zeros(Cint, d * d); EI = zeros(Cint, ne * VINE_I_LEN); EG = zeros(Cint, ne * gmax)
    ED = zeros(Float64, ne * VINE_D_LEN); TM = zeros(Float64, d * d); INF = zeros(Cint, 2)
    ord = order === nothing ? C_NULL : Cint.(order)
    nord = order === nothing ? Int64(0) : Int64(length(ord))
    cr = Cint.(crot)
    cx = _ctx_intr()
    s = ccall((:sl_vine_fit, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Cint, Ptr{Cint}, Int64, Ptr{Cint}, Cint, Cint, Cint,
               Float64, Int64, Ptr{Cint}, Cint, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Int64,
               Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cint}),
              cx, Int64(n), Cint(d), Int64(length(U)), U, Cint(length(cfam)), Cint.(cfam), Int64(length(cr)), cr,
              Cint(structure), Cint(trunc), Cint(crit), Float64(level), nord, ord, Cint(nthreads()), Int64(length(M)),
              M, Int64(length(EI)), EI, Int64(length(EG)), EG, Int64(length(ED)), ED, Int64(length(TM)), TM,
              Int64(length(INF)), INF)
    if s == _SL_EINTR   # Strg-C während der Schätzung
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
        throw(InterruptException())
    end
    _finish(cx, s)
    return (reshape(Int.(M), d, d), permutedims(reshape(Int.(EI), VINE_I_LEN, ne)), permutedims(reshape(Int.(EG), gmax, ne)),
            permutedims(reshape(ED, VINE_D_LEN, ne)), reshape(TM, d, d), Int.(INF))
end

"Zahl der Paare d (d - 1) / 2 einer Vine auf d Reihen (`sl_vine_paare`)."
function vine_paare(d::Integer)
    ne = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_vine_paare, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Int64}), cx, Cint(d), ne)
    _finish(cx, s)
    return Int(ne[])
end

"Ziehreihenfolge (`sl_vine_order`) zur Matrix M und den Stress-Bändern (Reihen 1-basiert)."
function vine_order(M::Matrix{<:Integer}, s_idx::Vector{<:Integer}, s_lo::Vector{Float64}, s_hi::Vector{Float64})
    d = size(M, 1)
    out = zeros(Cint, d)
    Mv = Cint.(vec(M))
    cx = _ctx()
    s = ccall((:sl_vine_order, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Int64, Ptr{Cint}, Cint, Ptr{Cint}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
               Ptr{Cint}),
              cx, Cint(d), Int64(length(Mv)), Mv, Cint(length(s_idx)), Cint.(s_idx), Int64(length(s_lo)), s_lo,
              Int64(length(s_hi)), s_hi, out)
    _finish(cx, s)
    return Int.(out)
end

"Simulation (`sl_vine_sim`) von N Zeilen: `(U (N × d), hits, drawn, flag)`; Zustand von `stream` fortgeschrieben."
function vine_sim(M::Matrix{<:Integer}, var1::Vector{<:Integer}, var2::Vector{<:Integer}, fam::Vector{<:Integer},
                  rot::Vector{<:Integer}, par::Matrix{Float64}, N::Integer, s_idx::Vector{<:Integer}, s_lo::Vector{Float64},
                  s_hi::Vector{Float64}; stream = nothing)
    d = size(M, 1); ne = d * (d - 1) ÷ 2
    (size(M, 2) == d && length(var1) == ne && length(var2) == ne && length(fam) == ne && length(rot) == ne &&
     size(par) == (ne, 2) && length(s_lo) == length(s_idx) && length(s_hi) == length(s_idx)) ||
        error("interner Fehler: vine_sim Längen")
    U = zeros(Float64, Int(N) * d)
    hits = Ref{Int64}(0); drawn = Ref{Float64}(0.0); flag = Ref{Cint}(0)
    pz = vec(permutedims(par))
    Mv = Cint.(vec(M)); v1 = Cint.(var1); v2 = Cint.(var2); fv = Cint.(fam); rv = Cint.(rot)
    _draw(stream) do st
        cx = _ctx_intr()
        s = ccall((:sl_vine_sim, LIBSLC), Cint,
                  (Ptr{Cvoid}, Cint, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Int64, Ptr{Cint}, Int64,
                   Ptr{Cint}, Int64, Ptr{Float64}, Ref{Stream}, Int64, Cint, Ptr{Cint}, Int64, Ptr{Float64}, Int64,
                   Ptr{Float64}, Cint, Int64, Ptr{Float64}, Ptr{Int64}, Ptr{Float64}, Ptr{Cint}),
                  cx, Cint(d), Int64(length(Mv)), Mv, Int64(length(v1)), v1, Int64(length(v2)), v2, Int64(length(fv)),
                  fv, Int64(length(rv)), rv, Int64(length(pz)), pz, st, Int64(N), Cint(length(s_idx)), Cint.(s_idx),
                  Int64(length(s_lo)), s_lo, Int64(length(s_hi)), s_hi, Cint(nthreads()), Int64(length(U)), U, hits,
                  drawn, flag)
        if s == _SL_EINTR
            ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
            throw(InterruptException())
        end
        _finish(cx, s)
        nothing
    end
    return reshape(U, Int(N), d), Int(hits[]), drawn[], flag[] != 0
end

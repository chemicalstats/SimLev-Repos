# julia/src/pz_abh_slib.jl – Prüfzugang ABH im Modul SLib: Einheiten, die nur die Tests erreichen (aus abh_slib.jl, abh_slib_models.jl, abh_slib_cop.jl, abh_slib_dep.jl).

_vec(x) = x isa AbstractArray ? Array{Float64}(x) : Float64[x]
_shape(x, out) = x isa AbstractArray ? reshape(out, size(x)) : out[1]

"wie `dcc_filter`: RList(nll, R, ok)."
function dcc_filter(Z, a, b, Qbar, keep)
    z = _fm(Z); q = _fm(Qbar); n, k = size(z)
    size(q) == (k, k) || error("interner Fehler: Qbar muss k x k sein")
    np = k * (k - 1) ÷ 2
    R = keep ? Matrix{Float64}(undef, n, np) : Matrix{Float64}(undef, 0, 0)
    nll = Ref{Float64}(0.0); ok = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_dcc_filter, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Float64, Float64, Int64, Ptr{Float64}, Cint, Ref{Float64},
                Int64, Ptr{Float64}, Ref{Cint}),
               cx, Int64(n), Cint(k), Int64(length(z)), z, Float64(a), Float64(b), Int64(length(q)), q, Cint(keep), nll,
               Int64(keep ? length(R) : 0), keep ? pointer(R) : Ptr{Float64}(C_NULL), ok)
    _finish(cx, st)
    _P.RList("nll" => nll[], "R" => R, "ok" => ok[] != 0)
end

"Schätzung von (a, b) ganz in C; RList(a, b, nll, convergence, par)."
function dcc_fit(Z, Qbar)
    z = _fm(Z); q = _fm(Qbar); n, k = size(z)
    size(q) == (k, k) || error("interner Fehler: Qbar muss k x k sein")
    a = Ref{Float64}(0.0); b = Ref{Float64}(0.0); nll = Ref{Float64}(0.0); code = Ref{Cint}(0); th = zeros(2)
    cx = _ctx()
    st = ccall((:sl_dcc_fit, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cvoid}, Ref{Float64},
                Ref{Float64}, Ref{Float64}, Ref{Cint}, Int64, Ptr{Float64}),
               cx, Int64(n), Cint(k), Int64(length(z)), z, Int64(length(q)), q, Int64(0), C_NULL, a, b, nll, code,
               Int64(length(th)), th)
    _finish(cx, st)
    _P.RList("a" => a[], "b" => b[], "nll" => nll[], "convergence" => Int(code[]), "par" => th)
end

"Summe der Log-Dichte (`sl_cop_loglik`; nicht endlich -1e10)."
function cop_loglik(fam::Integer, rot::Integer, par, u::Vector{Float64}, v::Vector{Float64})
    length(u) == length(v) || error("interner Fehler: cop_loglik Längen")
    ll = Ref{Float64}(0.0); p = _cpar(par)
    cx = _ctx()
    s = ccall((:sl_cop_loglik, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint,
               Ptr{Float64}),
              cx, Cint(fam), Cint(rot), Int64(length(p)), p, Int64(length(u)), u, Int64(length(v)), v, Cint(nthreads()),
              ll)
    _finish(cx, s)
    return ll[]
end

"Korrelationen je Regime (`sl_dep_regime_cor`) -> Matrix npair x nlev."
function dep_regime_cor(X::Matrix{Float64}, reg::Vector{Int32}, nlev::Integer, pi::Vector{Int32}, pj::Vector{Int32},
                        rank::Bool)
    out = Matrix{Float64}(undef, length(pi), nlev)
    cx = _ctx()
    s = ccall((:sl_dep_regime_cor, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Cint, Int64, Ptr{Int32}, Int64,
               Ptr{Int32}, Cint, Int64, Ptr{Float64}),
              cx, size(X, 1), size(X, 2), Int64(length(X)), X, Int64(length(reg)), reg, nlev, length(pi), pi,
              Int64(length(pj)), pj, rank ? 1 : 0, Int64(length(out)), out)
    _finish(cx, s)
    return out
end

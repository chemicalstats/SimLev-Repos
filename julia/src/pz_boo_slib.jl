# julia/src/pz_boo_slib.jl – Prüfzugang BOO im Modul SLib: Einheiten, die nur die Tests erreichen (aus boo_slib_models.jl, boo_slib_bst.jl).

function assign_regimes(vol, thresh)
    v = _fv(vol); t = _fv(thresh); out = Vector{Int32}(undef, length(v))
    cx = _ctx()
    st = ccall((:sl_assign_regimes, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ptr{Float64}, Ptr{Int32}),
               cx, Int64(length(v)), v, Cint(length(t)), t, out)
    _finish(cx, st)
    out
end

function estimate_trans_mat(regimes, K, alpha = 0.1)
    K >= 1 || error("K muss >= 1 sein")
    rg = _iv(regimes); out = Matrix{Float64}(undef, K, K)
    cx = _ctx()
    st = ccall((:sl_estimate_trans_mat, LIBSLC), Cint,
    (Ptr{Cvoid}, Int64, Ptr{Int32}, Cint, Float64, Int64, Ptr{Float64}),
    cx, Int64(length(rg)), rg, Cint(K), Float64(alpha), Int64(length(out)), out)
    _finish(cx, st)
    out
end

"Randschätzung: (out = [thresh, scale, shape], Stufe 1–4, Zahl der Überschreitungen, Maske, Code) (`sl_bst_fit_tail`)."
function bst_fit_tail(x::Vector{Float64}, prob::Float64, left::Bool)
    n = length(x)
    out = Vector{Float64}(undef, 3); mask = zeros(UInt8, n)
    meth = Ref{Cint}(0); ne = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_bst_fit_tail, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Cint, Cint, Int64, Ptr{Float64}, Ref{Cint}, Ref{Int64},
               Ptr{UInt8}, Ref{Cint}),
              cx, n, x, prob, left ? 1 : 0, 0, Int64(length(out)), out, meth, ne, mask, code)
    _finish(cx, s)
    return out, Int(meth[]), Int(ne[]), mask .!= 0, Int(code[])
end

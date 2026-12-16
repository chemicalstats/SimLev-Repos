# julia/src/pz_prn.jl – Prüfzugang PRN im Modul SLib: Einheiten, die nur die Tests erreichen (aus prn_slib_opt.jl).

# seit 1.6.5: leere Schranke wie R rep_len als NA (der Kern meldet sie; bis 1.6.4 DivideError)
_bounds(b, n) = (v = Float64.(vec(collect(b))); isempty(v) ? fill(NaN, n) :
                 length(v) == n ? v : [v[mod1(i, length(v))] for i in 1:n])

"Wert (`grad = false`) bzw. `[Wert, Gradient]` der Prüffunktion `id` an `x`."
function opt_testfn(id, x; grad = false)
    v = Float64.(vec(collect(x)))
    if !grad
        return ccall((:sl_opt_testfn, LIBSLC), Float64, (Cint, Cint, Ptr{Float64}, Ptr{Float64}), Cint(id), Cint(length(v)), v, C_NULL)
    end
    g = Vector{Float64}(undef, length(v))
    f = ccall((:sl_opt_testfn, LIBSLC), Float64, (Cint, Cint, Ptr{Float64}, Ptr{Float64}), Cint(id), Cint(length(v)), v, g)
    Any[f, g]
end

"Direkter C-Weg (`sl_minimize`) mit der Prüffunktion `id`; Steuerwerte wie `optim`."
function minimize_test(id, par; method = "Nelder-Mead", lower = -Inf, upper = Inf, control = nothing, grad = false)
    m = _opt_method(method)
    x = Float64.(vec(collect(par)))
    n = length(x)
    c, ps, _ = _opt_control(control, m, n)
    lo = hi = nothing
    m == 2 && (lo = _bounds(lower, n); hi = _bounds(upper, n))
    f = Ref{Float64}(0.0); code = Ref{Cint}(0); it = Ref{Cint}(0); nf = Ref{Cint}(0); ntot = Ref{Cint}(0)
    cx = _ctx()
    st = GC.@preserve lo hi ps begin
        plo = lo === nothing ? Ptr{Float64}(C_NULL) : pointer(lo)   # Zeiger erst innerhalb von GC.@preserve
        phi = hi === nothing ? Ptr{Float64}(C_NULL) : pointer(hi)
        ctrl = Ref(_opt_ctrl(c, ps))
        ccall((:sl_opt_test_minimize, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Cint, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
               Ref{OptCtrl}, Cint, Ref{Float64}, Ref{Cint}, Ref{Cint}, Ref{Cint}, Ref{Cint}),
              cx, Cint(id), Cint(m), Cint(n), x, _opt_len(lo), plo, _opt_len(hi), phi, _opt_len(ps), ctrl, Cint(grad),
              f, code, it, nf, ntot)
    end
    _finish(cx, st)
    _P.RList("par" => x, "value" => f[], "convergence" => Int(code[]), "iterations" => Int(it[]),
             "nfev" => Int(nf[]), "evaluations" => Int(ntot[]))
end

"Numerischer Gradient der Prüffunktion `id` an `x` (Schranken wahlweise)."
function numgrad_test(id, x; lower = nothing, upper = nothing)
    v = Float64.(vec(collect(x)))
    n = length(v)
    lo = lower === nothing ? nothing : _bounds(lower, n)
    hi = upper === nothing ? nothing : _bounds(upper, n)
    g = Vector{Float64}(undef, n)
    cnt = Ref{Cint}(0)
    cx = _ctx()
    st = GC.@preserve lo hi ccall((:sl_opt_test_numgrad, LIBSLC), Cint,
        (Ptr{Cvoid}, Cint, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ref{Cint}),
        cx, Cint(id), Cint(n), v, _opt_len(lo), lo === nothing ? Ptr{Float64}(C_NULL) : pointer(lo),
        _opt_len(hi), hi === nothing ? Ptr{Float64}(C_NULL) : pointer(hi), g, cnt)
    _finish(cx, st)
    g
end

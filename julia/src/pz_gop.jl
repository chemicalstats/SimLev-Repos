# julia/src/pz_gop.jl – Prüfzugang GOP im Modul SLib: Einheiten, die nur die Tests erreichen (aus gop_slib_opt.jl, gop_slib_prep.jl).

"Steuerwerte wie `sl_opt_ctrl` (Layout wie in C)."
struct OptCtrl
    maxit::Cint
    maxfev::Cint
    reltol::Float64
    gtol::Float64
    xtol::Float64
    fnscale::Float64
    parscale::Ptr{Float64}
    trace::Cint
end

const _OPT_METHODS = Dict("Nelder-Mead" => 3, "BFGS" => 1, "L-BFGS-B" => 2, "PBFGS" => 2, "NM" => 3)
const _OPT_KNOWN = ("maxit", "maxfev", "reltol", "factr", "pgtol", "gtol", "xtol", "fnscale", "parscale", "trace")
const _EPS = 2.220446049250313e-16

function _opt_method(method)
    haskey(_OPT_METHODS, method) || error("optim: unbekanntes Verfahren \"$method\"")
    _OPT_METHODS[method]
end

# Steuerwerte wie in R (.sl_opt_control): Nelder-Mead maxit = Funktionsauswertungen,
# L-BFGS-B factr (reltol = factr * eps, Standard 1e7) und pgtol (= gtol). Abweichung von optim: maxit = 0 bzw.
# maxfev = 0 heißt hier „ohne Grenze“ (kein Aufruf im Paket nutzt 0).
function _opt_control(control, m::Int, n::Int)
    ctl = Dict{String,Any}(String(k) => v for (k, v) in pairs(control === nothing ? Dict{String,Any}() : control))
    # seit 1.6.4 in der Reihenfolge der Angabe wie R und Python (bis 1.6.3 sortiert)
    bad = String[String(k) for (k, _) in pairs(control === nothing ? Dict{String,Any}() : control) if !(String(k) in _OPT_KNOWN)]
    isempty(bad) || error("optim: unbekannte Steuerwerte " * join(["'$k'" for k in bad], ", "))
    function num1(k, def)
        v = get(ctl, k, nothing)
        v === nothing && return Float64(def)
        (v isa Real && !(v isa Bool) && !isnan(v)) || error("optim: Steuerwert $k muss eine Zahl sein")
        Float64(v)
    end
    get(ctl, "factr", nothing) !== nothing && get(ctl, "reltol", nothing) !== nothing &&
        error("optim: factr und reltol nicht zugleich angeben")
    if m == 3
        maxfev = num1("maxfev", num1("maxit", 500.0)); maxit = 0.0
        reltol = num1("reltol", sqrt(_EPS))
    else
        maxit = num1("maxit", 100.0); maxfev = num1("maxfev", 0.0)
        reltol = get(ctl, "factr", nothing) !== nothing ? num1("factr", 1e7) * _EPS :
                 num1("reltol", m == 2 ? 1e7 * _EPS : sqrt(_EPS))
    end
    gtol = num1("gtol", num1("pgtol", 1e-8))
    # seit 1.6.4: maxit/maxfev im Bereich von int (bis 1.6.3 InexactError)
    for (k, v) in (("maxit", maxit), ("maxfev", maxfev))
        -2147483648.0 <= v <= 2147483647.0 || parentmodule(@__MODULE__).chk_stop("sp.optim_ganz", "optim", k)
    end
    ps = get(ctl, "parscale", nothing)
    if ps !== nothing
        p = Float64.(vec(collect(ps)))
        length(p) in (1, n) || error("optim: Steuerwert parscale passt nicht zu par")
        ps = length(p) == n ? p : fill(p[1], n)
    end
    # seit 1.6.5: gebrochene maxit/maxfev zur Null hin wie R und Python (der Kern schneidet ab; bis 1.6.4
    # InexactError)
    (Cint(trunc(maxit)), Cint(trunc(maxfev)), reltol, gtol, num1("xtol", _EPS), num1("fnscale", 1.0)), ps,
        get(ctl, "trace", false) == true
end

_opt_ctrl(c, ps) = OptCtrl(c[1], c[2], c[3], c[4], c[5], c[6], ps === nothing ? Ptr{Float64}(C_NULL) : pointer(ps), Cint(0))

function _fscalar(v)
    v === nothing &&   # seit 1.6.4 wie R NULL (Länge 0) ein Fehler (bis 1.6.3 NaN)
        error("optim: die Zielfunktion muss eine Zahl liefern (erhalten: Länge 0)")
    v === missing && return NaN
    v isa AbstractArray && (length(v) == 1 || error("optim: die Zielfunktion muss eine Zahl liefern (erhalten: Länge $(length(v)))"); v = first(v))
    v isa Real || error("optim: die Zielfunktion muss eine Zahl liefern (erhalten: Länge 1)")
    Float64(v)
end

_optmsg(reason) = unsafe_string(ccall((:sl_opt_message, LIBSLC), Cstring, (Cint,), Cint(reason)))

"""
    optim(par, fn, gr = nothing; method = "Nelder-Mead", lower = -Inf, upper = Inf, control = Dict())

Minimieren mit den Optimierern der C-Bibliothek slc (wie R's `optim` für "Nelder-Mead", "BFGS"
und "L-BFGS-B"; letzteres ist hier der projizierte BFGS, auch "PBFGS").
"""
function optim(par, fn, gr = nothing; method = "Nelder-Mead", lower = -Inf, upper = Inf, control = nothing)
    m = _opt_method(method)
    x0 = Float64.(vec(collect(par)))
    n = length(x0)
    n == 0 && error("optim: par muss ein nichtleerer Zahlenvektor sein")
    c, ps, trace = _opt_control(control, m, n)
    lo = hi = nothing
    if m == 2
        lo = _bounds(lower, n); hi = _bounds(upper, n)
    elseif any(isfinite, Float64.(vcat(lower))) || any(isfinite, Float64.(vcat(upper)))
        error("optim: Schranken nur mit L-BFGS-B bzw. PBFGS (nicht $method)")
    end
    len = ccall((:sl_opt_wsize, LIBSLC), Int64, (Cint, Cint), Cint(m), Cint(n))
    ws = zeros(Float64, len)
    cx = _ctx()
    st = GC.@preserve lo hi ps begin
        plo = lo === nothing ? Ptr{Float64}(C_NULL) : pointer(lo)   # Zeiger erst innerhalb von GC.@preserve
        phi = hi === nothing ? Ptr{Float64}(C_NULL) : pointer(hi)
        ctrl = Ref(_opt_ctrl(c, ps))
        ccall((:sl_opt_init, LIBSLC), Cint,
              (Ptr{Cvoid}, Cint, Cint, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ref{OptCtrl},
               Cint, Int64, Ptr{Float64}),
              cx, Cint(m), Cint(n), x0, _opt_len(lo), plo, _opt_len(hi), phi, _opt_len(ps), ctrl, Cint(gr !== nothing),
              Int64(length(ws)), ws)
    end
    _finish(cx, st)
    x = Vector{Float64}(undef, n)
    need = Ref{Cint}(0)
    tx = Vector{Vector{Float64}}(); tf = Float64[]; tk = Int32[]
    cx = _ctx()                       # ein Kontext für die ganze Schleife (der Kern warnt hier nie)
    try
        while true
            st = ccall((:sl_opt_ask, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Cint}),
                       cx, Int64(length(ws)), ws, Int64(length(x)), x, need)
            st == 0 || error(unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)))
            need[] == 0 && break
            xe = copy(x)
            if need[] == 1
                v = _fscalar(fn(xe))
                trace && (push!(tx, xe); push!(tf, v); push!(tk, Int32(1)))
                st = ccall((:sl_opt_tell, LIBSLC), Cint,
                           (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}),
                           cx, Int64(length(ws)), ws, v, Int64(0), C_NULL)
            else
                g = Float64.(vec(collect(gr(xe))))
                length(g) == n || error("optim: der Gradient muss $n Zahlen liefern (erhalten: Länge $(length(g)))")
                trace && (push!(tx, xe); push!(tf, NaN); push!(tk, Int32(2)))
                st = ccall((:sl_opt_tell, LIBSLC), Cint,
                           (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}),
                           cx, Int64(length(ws)), ws, 0.0, Int64(length(g)), g)
            end
            st == 0 || error(unsafe_string(ccall((:sl_ctx_msg, LIBSLC), Cstring, (Ptr{Cvoid},), cx)))
        end
    finally
        ccall((:sl_ctx_free, LIBSLC), Cvoid, (Ptr{Cvoid},), cx)
    end
    xr = Vector{Float64}(undef, n)
    f = Ref{Float64}(0.0); code = Ref{Cint}(0); it = Ref{Cint}(0); nf = Ref{Cint}(0); ng = Ref{Cint}(0)
    reason = Ref{Cint}(0); ntot = Ref{Cint}(0)
    # nach der Schleife ohne Fehler ist der Status des Laufs SL_OK; ein anderer Status ist ein Längenfehler
    cx = _ctx()
    st = ccall((:sl_opt_result, LIBSLC), Cint,
               (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Ref{Cint}, Ref{Cint},
                Ref{Cint}),
               cx, Int64(length(ws)), ws, Int64(length(xr)), xr, f, code, it, nf, ng)
    _finish(cx, st)
    cx = _ctx()
    st = ccall((:sl_opt_info, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ref{Cint}, Ref{Cint}),
               cx, Int64(length(ws)), ws, reason, ntot)
    _finish(cx, st)
    counts = _P.RVector(Union{Int,Missing}[Int(nf[]), m == 3 ? missing : Int(ng[])]; names = ["function", "gradient"])
    out = _P.RList("par" => xr, "value" => f[], "counts" => counts, "convergence" => Int(code[]),
                   "message" => _optmsg(reason[]), "iterations" => Int(it[]), "evaluations" => Int(ntot[]))
    if trace
        X = Matrix{Float64}(undef, length(tx), n)
        for i in eachindex(tx)
            X[i, :] = tx[i]
        end
        out["trace"] = _P.RList("x" => X, "f" => tf, "need" => tk)
    end
    out
end

function fmin_init!(ws::Vector{Float64}, ax::Float64, bx::Float64, tol::Float64)
    _fmin_ws(ws)
    cx = _ctx()
    st = ccall((:sl_fmin_init, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Float64, Float64),
               cx, Int64(length(ws)), ws, ax, bx, tol)
    _finish(cx, st)
end
function fmin_ask!(ws::Vector{Float64})
    _fmin_ws(ws)
    x = Ref{Float64}(0.0)
    need = Ref{Cint}(0)
    cx = _ctx()
    st = ccall((:sl_fmin_ask, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ref{Cint}),
               cx, Int64(length(ws)), ws, x, need)
    _finish(cx, st)
    return need[] != 0, x[]
end
function fmin_tell!(ws::Vector{Float64}, f::Float64)
    _fmin_ws(ws)
    cx = _ctx()
    st = ccall((:sl_fmin_tell, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64), cx, Int64(length(ws)), ws, f)
    _finish(cx, st)
end

# seit 1.6.5: leere Schranke wie R rep_len als NA (der Kern meldet sie; bis 1.6.4 DivideError)
_bounds(b, n) = (v = Float64.(vec(collect(b))); isempty(v) ? fill(NaN, n) :
                 length(v) == n ? v : [v[mod1(i, length(v))] for i in 1:n])

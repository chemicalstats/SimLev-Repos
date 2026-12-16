# julia/src/pz_gzu.jl – Prüfzugang GZU im Modul SLib: Einheiten, die nur die Tests erreichen (aus gzu_slib.jl).

"Zustand als 4 Hex-Wörter (Gleichlauf, Prüfung)."
function state_hex(stream = nothing)
    s = if stream === nothing
        _global_check()
        lock(() -> _G.s, _LOCK)
    else
        stream.s
    end
    [string(v; base = 16, pad = 16) for v in s]
end

"rohe 64-Bit-Ausgaben als Hex (Testvektoren)."
function u64(n; stream = nothing)
    v = _draw(stream) do st
        [ccall((:sl_rng_next, LIBSLC), UInt64, (Ref{Stream},), st) for _ in 1:_count(n)]
    end
    [string(x; base = 16, pad = 16) for x in v]
end

runif(n, min = 0.0, max = 1.0; stream = nothing) = _draw(_runif, stream, _count(n), Float64(min), Float64(max))

rgamma(n, shape, scale = 1.0; stream = nothing) = _draw(_rgamma, stream, _count(n), Float64(shape), Float64(scale))
rexp(n, rate = 1.0; stream = nothing) = _draw(_rexp, stream, _count(n), Float64(rate))
rgeom(n, prob; stream = nothing) = _draw(_rgeom, stream, _count(n), Float64(prob))
rchisq(n, df; stream = nothing) = _draw(_rchisq, stream, _count(n), Float64(df))

pnorm(q, mean = 0.0, sd = 1.0; lower_tail = true) = _pnorm(q, Float64(mean), Float64(sd), Bool(lower_tail))
qnorm(p, mean = 0.0, sd = 1.0; lower_tail = true) = _qnorm(p, Float64(mean), Float64(sd), Bool(lower_tail))
dnorm(x, mean = 0.0, sd = 1.0; log = false) = _dnorm(x, Float64(mean), Float64(sd), Bool(log))
pbeta(q, shape1, shape2; lower_tail = true) = _pbeta(q, Float64(shape1), Float64(shape2), Bool(lower_tail))
pt(q, df; lower_tail = true) = _pt(q, Float64(df), Bool(lower_tail))
qt(p, df; lower_tail = true) = _qt(p, Float64(df), Bool(lower_tail))

for (jl, c) in ((:rexp, :sl_rexp), (:rgeom, :sl_rgeom), (:rchisq, :sl_rchisq))
    @eval function $(Symbol("_", jl))(st::Stream, n::Int64, a::Float64)
        out = Vector{Float64}(undef, n)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Ref{Stream}, Int64, Float64, Ptr{Float64}),
                  cx, st, n, a, out)
        _finish(cx, s)
        out
    end
end

for (jl, c) in ((:erfc, :sl_erfc_v), (:lgamma, :sl_lgamma), (:plogis, :sl_plogis), (:qlogis, :sl_qlogis))
    @eval function $jl(x)
        v = _vec(x); out = similar(v)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}), cx, length(v), v, out)
        _finish(cx, s)
        _shape(x, out)
    end
end
for (jl, c) in ((:_pnorm, :sl_pnorm), (:_qnorm, :sl_qnorm), (:_dnorm, :sl_dnorm), (:_pbeta, :sl_pbeta))
    @eval function $jl(x, a::Float64, b::Float64, flag::Bool)
        v = _vec(x); out = similar(v)
        cx = _ctx()
        s = ccall(($(QuoteNode(c)), LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Float64, Cint, Ptr{Float64}),
                  cx, length(v), v, a, b, Cint(flag), out)
        _finish(cx, s)
        _shape(x, out)
    end
end

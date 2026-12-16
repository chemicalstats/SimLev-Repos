# julia/src/ent_slib_wd.jl – Rechnungen der Entnahmephase (seit 1.7.0; core/slc_ent_wd.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Laufzeiten ziehen (wd_draw_horizon); Aufrufer withdrawal.jl
# (`_draw_horizon`). Seit 1.7.0 auch Monatsraster und Kohorten (wd_monthly, wd_cohorts; `withdrawal_cohorts`) und die
# Periodenwerte der Pfade (wd_path_periods, wd_infl_const; `withdrawal_paths`). Gegenstücke: r/src/b_ent.cpp,
# python/src/_ext_ent.cpp. Der Aufrufer prüft die Angaben und legt den Hauptstrom an; gezogen wird auf einer Kopie des
# Zustands (wie `sample`).

"""Laufzeiten ziehen (`sl_wd_draw_horizon`): type 0 fixed, 1 uniform, 2 discrete, 3 normal, 4 triangular, 5 sample;
par (min, max, mean bzw. mode, sd), vals, prob oder nothing, n; stream nur bei type 0 nothing -> Vector{Int32}."""
function wd_draw_horizon(type::Integer, par::Vector{Float64}, vals::Vector{Float64}, prob, n::Integer, stream)
    nn = _count(n)
    pr = prob === nothing ? nothing : Vector{Float64}(prob)
    pr === nothing || length(pr) == length(vals) || error("interner Fehler: prob passt nicht zu vals")
    pp = pr === nothing ? Ptr{Float64}(C_NULL) : pr
    if stream === nothing
        out = Vector{Int32}(undef, nn)
        cx = _ctx()
        s = ccall((:sl_wd_draw_horizon, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ptr{Cvoid}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Int32}),
                  cx, C_NULL, Cint(type), Int64(length(par)), par, length(vals), vals,
                  Int64(pr === nothing ? 0 : length(pr)), pp, nn, out)
        _finish(cx, s)
        return out
    end
    _draw(stream) do st
        out = Vector{Int32}(undef, nn)
        cx = _ctx()
        s = ccall((:sl_wd_draw_horizon, LIBSLC), Cint,
                  (Ptr{Cvoid}, Ref{Stream}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Int32}),
                  cx, st, Cint(type), Int64(length(par)), par, length(vals), vals,
                  Int64(pr === nothing ? 0 : length(pr)), pp, nn, out)
        _finish(cx, s)
        out
    end
end

"""Monatsraster der Kohorten (`sl_wd_monthly`, seit 1.7.0): day, price (n), infl_mode 0 keine, 1 Niveau, 2 Rate, 3 Zahl;
infl, cape, brate je `Vector{Float64}` oder nothing -> (ends, mret, minf, mcape, mbrate, code, bad, jahresdaten)."""
function wd_monthly(day::Vector{Float64}, price::Vector{Float64}, infl_mode::Integer, infl, infl_zahl::Real, cape, brate)
    n = length(day)
    length(price) == n || error("interner Fehler: wd_monthly: price")
    pp(v) = v === nothing ? Ptr{Float64}(C_NULL) : (length(v) == n ? pointer(v) : error("interner Fehler: wd_monthly"))
    ln(v) = Int64(v === nothing ? 0 : length(v))
    n1 = max(n, 1)
    ends = Vector{Int64}(undef, n1); mret = Vector{Float64}(undef, n1); minf = Vector{Float64}(undef, n1)
    mc = cape === nothing ? nothing : Vector{Float64}(undef, n1)
    mb = brate === nothing ? nothing : Vector{Float64}(undef, n1)
    ne = Ref{Int64}(0); code = Ref{Cint}(0); bad = Ref{Int64}(0); jd = Ref{Cint}(0)
    cx = _ctx()
    s = GC.@preserve infl cape brate mc mb ccall((:sl_wd_monthly, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64},
              Int64, Ptr{Float64}, Cint, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint,
              Ref{Int64}, Ptr{Int64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ref{Cint},
              Ref{Int64}, Ref{Cint}, Int64, Ptr{Int64}), cx, n, day, Int64(length(price)), price, Cint(infl_mode),
              ln(infl), pp(infl), Float64(infl_zahl), ln(cape), pp(cape), ln(brate), pp(brate), Cint(0), ne, ends,
              Int64(length(mret)), mret, Int64(length(minf)), minf, mc === nothing ? Ptr{Float64}(C_NULL) : pointer(mc),
              mb === nothing ? Ptr{Float64}(C_NULL) : pointer(mb), code, bad, jd, Int64(0), C_NULL)
    _finish(cx, s)
    m = Int(ne[]); nm = max(m - 1, 0)
    return (Int[Int(ends[i]) for i in 1:m], mret[1:nm], minf[1:nm], mc === nothing ? nothing : mc[1:m],
            mb === nothing ? nothing : mb[1:m], Int(code[]), Int(bad[]), jd[] != 0)
end

"""Kohorten (`sl_wd_cohorts`, seit 1.7.0): mret, minf (nm), mcape, mbrate (nm + 1 oder nothing), len_m, mpp, step12,
wrap -> (starts, R, I, C, B) mit Matrizen (len_m ÷ mpp) × Kohorten bzw. nothing."""
function wd_cohorts(mret::Vector{Float64}, minf::Vector{Float64}, mcape, mbrate, len_m::Integer, mpp::Integer,
                    step12::Bool, wrap::Bool)
    nm = length(mret)
    length(minf) == nm || error("interner Fehler: wd_cohorts")
    pp(v) = v === nothing ? Ptr{Float64}(C_NULL) : (length(v) == nm + 1 ? pointer(v) : error("interner Fehler: wd_cohorts"))
    ln(v) = Int64(v === nothing ? 0 : length(v))
    starts = Vector{Int64}(undef, max(nm, 1)); ns = Ref{Int64}(0)
    cx = _ctx()
    s = GC.@preserve mcape mbrate ccall((:sl_wd_cohorts, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64,
              Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Cint, Cint, Cint, Ref{Int64}, Ptr{Int64},
              Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}), cx, nm, mret,
              Int64(length(minf)), minf, ln(mcape), pp(mcape), ln(mbrate), pp(mbrate), Int64(len_m), Cint(mpp),
              Cint(step12), Cint(wrap), ns, starts, Int64(0), C_NULL, Int64(0), C_NULL, Int64(0), C_NULL, Int64(0),
              C_NULL)
    _finish(cx, s)
    k = Int(ns[]); np_ = Int(len_m) ÷ Int(mpp)
    R = Matrix{Float64}(undef, np_, k); I = Matrix{Float64}(undef, np_, k)
    C = mcape === nothing ? nothing : Matrix{Float64}(undef, np_, k)
    B = mbrate === nothing ? nothing : Matrix{Float64}(undef, np_, k)
    if k > 0
        cx = _ctx()
        s = GC.@preserve mcape mbrate C B ccall((:sl_wd_cohorts, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64,
                  Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Cint, Cint, Cint, Ref{Int64},
                  Ptr{Int64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}), cx,
                  nm, mret, Int64(length(minf)), minf, ln(mcape), pp(mcape), ln(mbrate), pp(mbrate), Int64(len_m),
                  Cint(mpp), Cint(step12), Cint(wrap), ns, starts, Int64(length(R)), R, Int64(length(I)), I, ln(C),
                  C === nothing ? Ptr{Float64}(C_NULL) : pointer(C), ln(B),
                  B === nothing ? Ptr{Float64}(C_NULL) : pointer(B))
        _finish(cx, s)
    end
    return (Int[Int(starts[i]) for i in 1:k], R, I, C, B)
end

"""Periodenwerte eines Pfads (`sl_wd_path_periods`, seit 1.7.0): day (oder nothing), ends (1-basiert), mode 0
Quotient, 1 Rate p. a. als Niveau über die Tage, 2 Wert zu Periodenbeginn, v -> (Werte, bad)."""
function wd_path_periods(day, ends::Vector{Int64}, mode::Integer, v::Vector{Float64})
    n = length(v); ne = length(ends)
    day === nothing || length(day) == n || error("interner Fehler: wd_path_periods: day")
    out = Vector{Float64}(undef, max(ne - 1, 0)); bad = Ref{Cint}(0)
    cx = _ctx()
    s = GC.@preserve day ccall((:sl_wd_path_periods, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Int64}, Cint, Int64, Ptr{Float64}, Int64, Ptr{Float64},
               Ref{Cint}),
              cx, n, day === nothing ? Ptr{Float64}(C_NULL) : pointer(day), ne, ends, Cint(mode), Int64(length(v)), v,
              Int64(length(out)), out, bad)
    _finish(cx, s)
    return out, bad[] != 0
end

"Inflation als Zahl je Periode (`sl_wd_infl_const`, seit 1.7.0): Tage der Periodenenden, infl in Prozent p. a."
function wd_infl_const(day_ends::Vector{Float64}, infl::Real)
    f = Vector{Float64}(undef, max(length(day_ends) - 1, 0))
    cx = _ctx()
    s = ccall((:sl_wd_infl_const, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Float64}),
              cx, length(day_ends), day_ends, Float64(infl), Int64(length(f)), f)
    _finish(cx, s)
    return f
end

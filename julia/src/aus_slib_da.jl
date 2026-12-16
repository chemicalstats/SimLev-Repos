# julia/src/aus_slib_da.jl – Auswertung result_analysis() (seit 1.7.0; core/slc_aus_da.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Zins je Rendite (da_rf), Periodenenden und -renditen (da_periods),
# Drawdown-Episoden (da_drawdowns), Kennzahlen einer Reihe (da_metrics), rollierende Kennzahlen (da_rolling),
# Benchmark-Kennzahlen (da_benchmark), Korrelationen auf gemeinsamen Tagen (da_cor) und die Zeilenauswahl der
# Eingabereihen (da_reihe); Aufrufer aus_deep_analysis.jl. Gegenstücke: r/src/b_aus.cpp, python/src/_ext_aus.cpp. Der Aufrufer prüft die Eingaben
# und setzt Namen, Tabellen und Datumswerte.

"Zins je Rendite (`sl_da_rf`; kk 1-basiert) -> (r, ann, cum, n_nan 2)."
function da_rf(day::Vector{Float64}, rate::Vector{Float64}, kk::Vector{Int32}, defl::Union{Nothing,Vector{Float64}})
    n = length(day); nk = length(kk)
    r = Vector{Float64}(undef, max(nk - 1, 0)); cum = Vector{Float64}(undef, n); ann = Ref{Float64}(0.0)
    nn = zeros(Int64, 2)
    cx = _ctx()
    s = ccall((:sl_da_rf, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
              Int64, Ptr{Int32}, Int64, Ptr{Float64}, Ref{Float64}, Ptr{Float64}, Int64, Ptr{Int64}), cx, n, day,
              length(rate), rate, defl === nothing ? 0 : length(defl), defl === nothing ? C_NULL : defl, nk, kk,
              length(r), r, ann, cum, length(nn), nn)
    _finish(cx, s)
    return r, ann[], cum, nn
end

"Periodenenden (1-basiert) und Periodenrenditen (`sl_da_periods`; unit \"month\" oder \"year\")."
function da_periods(day::Vector{Float64}, value::Vector{Float64}, unit::AbstractString)
    n = length(day)
    idx = Vector{Int64}(undef, n); ret = Vector{Float64}(undef, n); m = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_da_periods, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Ref{Int64},
              Ptr{Int64}, Ptr{Float64}), cx, n, day, length(value), value, Cint(_KAL_EINHEIT[unit]), m, idx, ret)
    _finish(cx, s)
    return Int[Int(idx[i]) for i in 1:m[]], ret[1:m[]]
end

"Drawdown-Episoden nach Tiefe (`sl_da_drawdowns`) -> (rows nd x 3, depth, days nd x 3)."
function da_drawdowns(day::Vector{Float64}, value::Vector{Float64})
    n = length(day); cap = div(n + 1, 2) + 1
    rows = Vector{Int32}(undef, 3 * cap); depth = Vector{Float64}(undef, cap); days = Vector{Float64}(undef, 3 * cap)
    nd = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_da_drawdowns, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Int64},
              Int64, Ptr{Int32}, Int64, Ptr{Float64}, Int64, Ptr{Float64}), cx, n, day, length(value), value, nd,
              length(rows), rows, length(depth), depth, length(days), days)
    _finish(cx, s)
    k = Int(nd[])
    return reshape(rows[1:3k], k, 3), depth[1:k], reshape(days[1:3k], k, 3)
end

"Kennzahlen einer Reihe (`sl_da_metrics`; handel 1 = echter Wert) -> (out 28 + 4 nlev, lgl 2, rw 5)."
function da_metrics(day::Vector{Float64}, value::Vector{Float64}, handel::Vector{Cint}, rate::Vector{Float64},
                    defl::Union{Nothing,Vector{Float64}}, b0::Float64, ppy::Float64, levels::Vector{Float64})
    nl = length(levels)
    out = Vector{Float64}(undef, 28 + 4 * nl); lgl = zeros(Cint, 2); rw = zeros(Int64, 5)
    cx = _ctx()
    s = ccall((:sl_da_metrics, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Cint},
              Int64, Ptr{Float64}, Int64, Ptr{Float64}, Float64, Float64, Cint, Ptr{Float64}, Cint, Int64, Ptr{Float64},
              Int64, Ptr{Cint}, Int64, Ptr{Int64}),
              cx, length(day), day, length(value), value, length(handel), handel, length(rate), rate,
              defl === nothing ? 0 : length(defl), defl === nothing ? C_NULL : defl, b0, ppy, nl, levels, 0,
              length(out), out, length(lgl), lgl, length(rw), rw)
    _finish(cx, s)
    return out, lgl, rw
end

"Rollierende Kennzahlen (`sl_da_rolling`; ohne Benchmark day_b = nothing) -> (row, out m x 6, n_nach_ende) oder nothing."
function da_rolling(day::Vector{Float64}, value::Vector{Float64}, cum::Vector{Float64},
                    day_b::Union{Nothing,Vector{Float64}}, val_b::Union{Nothing,Vector{Float64}}, w::Integer)
    n = length(day); nb = day_b === nothing ? 0 : length(day_b)
    row = Vector{Int32}(undef, n + 1); out = Vector{Float64}(undef, 6 * (n + 1)); m = Ref{Int64}(0); ne = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_da_rolling, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
              Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Cint, Ref{Int64}, Ptr{Int32}, Int64,
              Ptr{Float64}, Ref{Int64}),
              cx, n, day, length(value), value, length(cum), cum, nb, nb == 0 ? C_NULL : day_b,
              nb == 0 ? 0 : length(val_b), nb == 0 ? C_NULL : val_b, w, 1, m, row, length(out), out,
              ne)   # seit 1.7.0 Regel 1
    _finish(cx, s)
    k = Int(m[])
    k == 0 && return nothing
    return Int[Int(row[i]) for i in 1:k], reshape(out[1:6k], k, 6), Int(ne[])
end

"Benchmark-Kennzahlen auf gemeinsamen Tagen (`sl_da_benchmark`; handel 1 = echter Wert) -> (out 14, nkeep, code, sd0 3, n_nan 2)."
function da_benchmark(day_s::Vector{Float64}, val_s::Vector{Float64}, handel_s::Vector{Cint}, rate::Vector{Float64},
                      defl::Union{Nothing,Vector{Float64}}, day_b::Vector{Float64}, val_b::Vector{Float64},
                      handel_b::Vector{Cint}, ppy::Float64, cagr_s::Float64, cagr_b::Float64)
    out = fill(NaN, 14); sd0 = zeros(Cint, 3); nn = zeros(Int64, 2); nk = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_da_benchmark, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
              Ptr{Cint}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
              Ptr{Cint}, Float64, Float64, Float64, Cint, Int64, Ptr{Float64}, Ref{Int64}, Int64, Ptr{Cint}, Int64,
              Ptr{Int64}, Ref{Cint}),
              cx, length(day_s), day_s, length(val_s), val_s, length(handel_s), handel_s, length(rate), rate,
              defl === nothing ? 0 : length(defl), defl === nothing ? C_NULL : defl, length(day_b), day_b,
              length(val_b), val_b, length(handel_b), handel_b, ppy, cagr_s, cagr_b, 1, length(out), out, nk,
              length(sd0), sd0, length(nn), nn, code)   # seit 1.7.0 Regel 1: ppy aus den gemeinsamen Renditen
    _finish(cx, s)
    return out, Int(nk[]), Int(code[]), sd0, nn
end

"Korrelationen auf gemeinsamen Tagen (`sl_da_cor`; day, val hintereinander, n Längen) -> (code, Cd k x k, Cm k x k, sd0 2)."
function da_cor(n::Vector{Int64}, day::Vector{Float64}, val::Vector{Float64}; handel::Union{Nothing,Vector{Cint}} = nothing)
    k = length(n)
    (handel === nothing || length(handel) == length(val)) || error("interner Fehler: da_cor handel")
    cd = fill(NaN, k * k); cm = fill(NaN, k * k); sd0 = zeros(Cint, 2); nc = Ref{Int64}(0); nm = Ref{Int64}(0)
    code = Ref{Cint}(1)
    hp = handel === nothing ? Ptr{Cint}(C_NULL) : pointer(handel)
    cx = _ctx()
    # seit 1.7.0 mit handel Regel 1 (Tagesrenditen von echtem zu echtem gemeinsamen Tag)
    s = GC.@preserve handel ccall((:sl_da_cor, LIBSLC), Cint, (Ptr{Cvoid}, Cint, Ptr{Int64}, Int64, Ptr{Float64}, Int64,
              Ptr{Float64}, Int64, Ptr{Cint}, Cint, Ref{Int64}, Ref{Int64}, Int64, Ptr{Float64}, Int64, Ptr{Float64},
              Int64, Ptr{Cint}, Ref{Cint}),
              cx, k, n, length(day), day, length(val), val, handel === nothing ? 0 : length(handel), hp,
              handel === nothing ? 0 : 1, nc, nm, length(cd), cd, length(cm), cm, length(sd0), sd0, code)
    _finish(cx, s)
    return Int(code[]), reshape(cd, k, k), reshape(cm, k, k), sd0
end

"Zeilenauswahl einer Eingabereihe (`sl_da_reihe`) -> (rows 1-basiert, n_ohne, n_doppelt, code)."
function da_reihe(day::Vector{Float64}, value::Vector{Float64})
    n = length(day)
    rows = Vector{Int64}(undef, n); m = Ref{Int64}(0); no = Ref{Int64}(0); nd = Ref{Int64}(0); code = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_da_reihe, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Int64},
              Ptr{Int64}, Ref{Int64}, Ref{Int64}, Ref{Cint}), cx, n, day, length(value), value, m, rows, no, nd, code)
    _finish(cx, s)
    return Int[Int(rows[i]) for i in 1:m[]], Int(no[]), Int(nd[]), Int(code[])
end

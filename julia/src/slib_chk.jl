# julia/src/slib_chk.jl – Auslöser und Prüfung von Kursreihen (seit 1.6.7; core/slc_chk.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Auslöser für das Ereignis-Rebalancing (trig_run) und die Funde von
# series_check (series_dates, series_scan); Aufrufer trigger.jl und data_prep.jl. Gegenstücke: r/src/chk_r.cpp,
# python/src/_ext_slc_chk.cpp. Die Aufrufer prüfen die Eingaben und setzen die Texte; Funde unbekannter Zahl: erst
# zählen, dann füllen.

"Auslöser: V n x nleaf (Teile spaltenweise), abs, thr (Prozent), grp (0 eigener Auslöser, g >= 1 UND-Gruppe) -> Vector{Bool} (`sl_trig_run`)."
function trig_run(V::Matrix{Float64}, abs::Vector{UInt8}, thr::Vector{Float64}, grp::Vector{Int32}; regel::Integer = 0)
    n, L = size(V)
    trig = zeros(UInt8, n)
    cx = _ctx()
    s = ccall((:sl_trig_run, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Ptr{Float64}, Ptr{UInt8}, Ptr{Float64}, Ptr{Int32}, Cint, Cint, Ptr{Cint}, Ptr{UInt8}),
              cx, n, L, V, abs, thr, grp, 0, Cint(regel), C_NULL, trig)
    _finish(cx, s)
    return trig .!= 0
end

"Datumsfunde: (row, type, value, info, gap) (`sl_series_dates`)."
function series_dates(day::Vector{Float64}, regel::Integer = 0)
    n = length(day)
    nf = Ref{Int64}(0); gap = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_series_dates, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ref{Int64}, Ptr{Int32}, Ptr{Cint},
              Ptr{Float64}, Ptr{Float64}, Ref{Float64}), cx, n, day, Cint(regel), nf, C_NULL, C_NULL, C_NULL, C_NULL, gap)
    _finish(cx, s)
    m = Int(nf[])
    row = Vector{Int32}(undef, m); typ = Vector{Cint}(undef, m); val = Vector{Float64}(undef, m); inf = similar(val)
    cx = _ctx()
    s = ccall((:sl_series_dates, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ref{Int64}, Ptr{Int32}, Ptr{Cint},
              Ptr{Float64}, Ptr{Float64}, Ref{Float64}), cx, n, day, Cint(regel), nf, row, typ, val, inf, gap)
    _finish(cx, s)
    return row, typ, val, inf, gap[]
end

"""Funde einer Spalte: (row, type, value, info, info2, summ, first, last, code, wo) (`sl_series_scan`); handel Maske
(Int32, 1 = Zeile zählt für stehende Kurse) oder nothing."""
function series_scan(v::Vector{Float64}, handel::Union{Nothing,Vector{Int32}}, jump::Float64, revert::Float64, stale::Int,
                     regel::Integer = 0)
    n = length(v)
    nf = Ref{Int64}(0); summ = zeros(Int64, 7); first = Ref{Int32}(0); last = Ref{Int32}(0); code = Ref{Cint}(0)
    wo = Ref{Int32}(0)
    h = handel === nothing ? C_NULL : handel
    cx = _ctx()
    s = ccall((:sl_series_scan, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Int32}, Float64, Float64, Int64, Cint, Ref{Int64}, Ptr{Int32}, Ptr{Cint},
               Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}, Ref{Int32}, Ref{Int32}, Ref{Cint}, Ref{Int32}),
              cx, n, v, h, jump, revert, stale, Cint(regel), nf, C_NULL, C_NULL, C_NULL, C_NULL, C_NULL, summ, first, last, code, wo)
    _finish(cx, s)
    m = Int(nf[])
    row = Vector{Int32}(undef, m); typ = Vector{Cint}(undef, m); val = Vector{Float64}(undef, m); inf = similar(val)
    inf2 = similar(val)
    if code[] == 0
        cx = _ctx()
        s = ccall((:sl_series_scan, LIBSLC), Cint,
                  (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Int32}, Float64, Float64, Int64, Cint, Ref{Int64}, Ptr{Int32},
                   Ptr{Cint}, Ptr{Float64}, Ptr{Float64}, Ptr{Float64}, Ptr{Int64}, Ref{Int32}, Ref{Int32}, Ref{Cint}, Ref{Int32}),
                  cx, n, v, h, jump, revert, stale, Cint(regel), nf, row, typ, val, inf, inf2, summ, first, last, code, wo)
        _finish(cx, s)
    end
    return row, typ, val, inf, inf2, summ, Int(first[]), Int(last[]), Int(code[]), Int(wo[])
end

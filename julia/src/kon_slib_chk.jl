# julia/src/kon_slib_chk.jl – Prüfung von Kursreihen (seit 1.7.0; core/slc_kon_chk.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Funde von series_check (series_dates, series_scan); Aufrufer
# kon_data_prep.jl. Gegenstücke: r/src/b_kon.cpp, python/src/_ext_kon.cpp. Die Aufrufer prüfen die Eingaben und setzen
# die Texte; Funde unbekannter Zahl: erst zählen, dann füllen.

"Datumsfunde: (row, type, value, info, gap) (`sl_series_dates`)."
function series_dates(day::Vector{Float64}, regel::Integer = 0)
    n = length(day)
    nf = Ref{Int64}(0); gap = Ref{Float64}(0.0)
    cx = _ctx()
    s = ccall((:sl_series_dates, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ref{Int64}, Int64, Ptr{Int32},
              Int64, Ptr{Cint}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Float64}),
              cx, n, day, Cint(regel), nf, Int64(0), C_NULL, Int64(0), C_NULL, Int64(0), C_NULL, Int64(0), C_NULL, gap)
    _finish(cx, s)
    m = Int(nf[])
    row = Vector{Int32}(undef, m); typ = Vector{Cint}(undef, m); val = Vector{Float64}(undef, m); inf = similar(val)
    cx = _ctx()
    s = ccall((:sl_series_dates, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Cint, Ref{Int64}, Int64, Ptr{Int32},
              Int64, Ptr{Cint}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Ref{Float64}),
              cx, n, day, Cint(regel), nf, Int64(length(row)), row, Int64(length(typ)), typ, Int64(length(val)), val,
              Int64(length(inf)), inf, gap)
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
    nh = handel === nothing ? Int64(0) : Int64(length(handel))
    cx = _ctx()
    s = ccall((:sl_series_scan, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Float64, Float64, Int64, Cint, Ref{Int64}, Int64,
               Ptr{Int32}, Int64, Ptr{Cint}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
               Ptr{Int64}, Ref{Int32}, Ref{Int32}, Ref{Cint}, Ref{Int32}),
              cx, n, v, nh, h, jump, revert, stale, Cint(regel), nf, Int64(0), C_NULL, Int64(0), C_NULL, Int64(0),
              C_NULL, Int64(0), C_NULL, Int64(0), C_NULL, Int64(length(summ)), summ, first, last, code, wo)
    _finish(cx, s)
    m = Int(nf[])
    row = Vector{Int32}(undef, m); typ = Vector{Cint}(undef, m); val = Vector{Float64}(undef, m); inf = similar(val)
    inf2 = similar(val)
    if code[] == 0
        cx = _ctx()
        s = ccall((:sl_series_scan, LIBSLC), Cint,
                  (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Ptr{Int32}, Float64, Float64, Int64, Cint, Ref{Int64}, Int64,
                   Ptr{Int32}, Int64, Ptr{Cint}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Int64,
                   Ptr{Int64}, Ref{Int32}, Ref{Int32}, Ref{Cint}, Ref{Int32}),
                  cx, n, v, nh, h, jump, revert, stale, Cint(regel), nf, Int64(length(row)), row, Int64(length(typ)),
                  typ, Int64(length(val)), val, Int64(length(inf)), inf, Int64(length(inf2)), inf2, Int64(length(summ)),
                  summ, first, last, code, wo)
        _finish(cx, s)
    end
    return row, typ, val, inf, inf2, summ, Int(first[]), Int(last[]), Int(code[]), Int(wo[])
end

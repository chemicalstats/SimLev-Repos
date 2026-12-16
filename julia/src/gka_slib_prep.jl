# julia/src/gka_slib_prep.jl – Kalenderauffüllung (cal_index, cal_fill_real; seit 1.7.0)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Zeilenindex und Auffüllung realer Werte auf den Kalender (cal_index,
# cal_fill_real); Aufrufer sim_phases.jl. Gegenstücke: r/src/b_gka.cpp, python/src/_ext_gka.cpp. Die Aufrufer prüfen die
# Eingaben und bauen die Ergebnisobjekte.

"Zeile (0-basiert, -1 = keine) je Kalendertag d0, d0 + 1, …, d0 + nd - 1 (`sl_cal_index`)."
function cal_index(day::Vector{Float64}, d0::Float64, nd::Int)
    src = Vector{Int64}(undef, nd)
    cx = _ctx()
    s = ccall((:sl_cal_index, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Float64, Int64, Ptr{Int64}),
              cx, length(day), day, d0, nd, src)
    _finish(cx, s)
    return src
end

"Spalte auf das Raster (`sl_cal_fill_real`; fehlend NA, mit `locf` danach LOCF wie R's `.locf_fill`)."
function cal_fill_real(src::Vector{Int64}, x::Vector{Float64}, locf::Bool)
    all(<(length(x)), src) || error("interner Fehler: cal_fill Index")
    out = Vector{Float64}(undef, length(src))
    cx = _ctx()
    s = ccall((:sl_cal_fill_real, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Int64}, Int64, Ptr{Float64}, Cint, Ptr{Float64}),
              cx, length(src), src, Int64(length(x)), x, Cint(locf), out)
    _finish(cx, s)
    return out
end

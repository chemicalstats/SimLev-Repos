# julia/src/ind_slib_ana.jl – Signal-Analyse (seit 1.7.0; core/slc_ind_ana.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Stichtage und Vorwärtsrenditen (ana_forward), Bereichstabelle mit
# Welch- und Newey-West-Test (ana_bins), Mittel je Zelle (ana_group_mean) und Polynom (ana_polyfit); Aufrufer
# ind_analysis_tests.jl. Gegenstücke: r/src/b_ind.cpp, python/src/_ext_ind.cpp. Die Aufrufer prüfen die Eingaben und
# setzen Namen und Texte.

"Stichtage (1-basiert) und Vorwärtsrenditen `px[t0 + h] / px[t0] - 1` -> (t0, fwd, n_inf) (`sl_ana_forward`)."
function ana_forward(px::Vector{Float64}, horizon::Integer, step::Integer)
    m = Ref{Int64}(0); ni = Ref{Int64}(0)
    cx = _ctx()
    s = ccall((:sl_ana_forward, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Int64, Ref{Int64}, Ptr{Int32},
              Ptr{Float64}, Ref{Int64}), cx, length(px), px, horizon, step, m, C_NULL, C_NULL, ni)
    _finish(cx, s)
    t0 = Vector{Int32}(undef, m[]); fwd = Vector{Float64}(undef, m[])
    cx = _ctx()
    s = ccall((:sl_ana_forward, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Int64, Int64, Ref{Int64}, Ptr{Int32},
              Ptr{Float64}, Ref{Int64}), cx, length(px), px, horizon, step, m, t0, fwd, ni)
    _finish(cx, s)
    return t0, fwd, Int(ni[])
end

"""Bereichstabelle (`sl_ana_bins`): code 1..nlev, day Handelstage für ppy (NaN = aus den Tagen), seit 1.7.1 px (Kurse
der Handelstage, Länge von day) und t0 (1-basierte Stichtage der Zeilen) für die Regel SL_ANA_TAGE -> (tab nlev x 10,
used, overall 6, spread 3, verfahren, n_nan 4)."""
function ana_bins(sig::Vector{Float64}, fwd::Vector{Float64}, code::Vector{Int32}, nlev::Integer, horizon::Integer,
                  step::Integer, day::Vector{Float64}, px::Vector{Float64}, t0::Vector{Int32}; ppy::Float64 = NaN,
                  regel::Integer = 0)
    (length(px) == length(day) && length(t0) == length(sig)) || throw(ArgumentError("ana_bins: px, t0"))
    tab = Matrix{Float64}(undef, nlev, 10); used = zeros(UInt8, nlev); ov = Vector{Float64}(undef, 6)
    sp = Vector{Float64}(undef, 3); verf = Ref{Cint}(0); nn = zeros(Int64, 4)
    cx = _ctx()
    s = ccall((:sl_ana_bins, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Ptr{Int32}, Cint, Int64, Int64, Int64, Ptr{Float64},
               Ptr{Float64}, Ptr{Int32}, Float64, Cint, Ptr{Float64}, Ptr{UInt8}, Ptr{Float64}, Ptr{Float64}, Ref{Cint},
               Ptr{Int64}),
              cx, length(sig), sig, fwd, code, nlev, horizon, step, length(day), day, px, t0, ppy, regel, tab, used, ov,
              sp, verf, nn)
    _finish(cx, s)
    return tab, used .!= 0, ov, sp, Int(verf[]), nn
end

"Mittel und Anzahl je Zelle (Gruppen 1-basiert) -> (mean n1 x n2, cnt n1 x n2) (`sl_ana_group_mean`)."
function ana_group_mean(x::Vector{Float64}, g1::Vector{Int32}, n1::Integer, g2::Vector{Int32}, n2::Integer)
    mean = Matrix{Float64}(undef, n1, n2); cnt = Matrix{Int64}(undef, n1, n2)
    cx = _ctx()
    s = ccall((:sl_ana_group_mean, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Int32}, Cint, Ptr{Int32}, Cint,
              Ptr{Float64}, Ptr{Int64}), cx, length(x), x, g1, n1, g2, n2, mean, cnt)
    _finish(cx, s)
    return mean, cnt
end

"Polynom vom Grad degree -> (coef, fitted, basis, r2, rank, grad) (`sl_ana_polyfit`; grad seit 1.7.0)."
function ana_polyfit(x::Vector{Float64}, y::Vector{Float64}, degree::Integer)
    coef = Vector{Float64}(undef, degree + 1); fitted = Vector{Float64}(undef, length(x)); basis = Vector{Float64}(undef, 2)
    r2 = Ref{Float64}(0.0); rk = Ref{Cint}(0); gr = Ref{Cint}(0)
    cx = _ctx()
    s = ccall((:sl_ana_polyfit, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Ptr{Float64}, Ptr{Float64}, Cint, Ptr{Float64},
              Ptr{Float64}, Ptr{Float64}, Ref{Float64}, Ref{Cint}, Ref{Cint}), cx, length(x), x, y, degree, coef, fitted,
              basis, r2, rk, gr)
    _finish(cx, s)
    return coef, fitted, basis, r2[], Int(rk[]), Int(gr[])
end

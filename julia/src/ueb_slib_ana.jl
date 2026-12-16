# julia/src/ueb_slib_ana.jl – Periodenrenditen (ana_period_returns; seit 1.7.0; core/slc_ueb_ana.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Periodenrenditen (ana_period_returns); Aufrufer ueb_analysis_tests.jl
# und ueb_overfitting.jl. Gegenstücke: r/src/b_ueb.cpp, python/src/_ext_ueb.cpp. Die Aufrufer prüfen die Eingaben und
# setzen Namen und Texte.

"Periodenrenditen: Zeilenläufe bis last (1-basiert), expm1(Summe log1p) je Spalte -> Matrix G x N (`sl_ana_period_returns`)."
function ana_period_returns(R::Matrix{Float64}, last::Vector{Int64})
    n, N = size(R); G = length(last)
    out = Matrix{Float64}(undef, G, N)
    cx = _ctx()
    s = ccall((:sl_ana_period_returns, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{Int64},
              Int64, Ptr{Float64}), cx, n, N, Int64(length(R)), R, G, last, Int64(length(out)), out)
    _finish(cx, s)
    return out
end

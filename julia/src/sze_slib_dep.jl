# julia/src/sze_slib_dep.jl – Krisenfenster (scen_crisis; seit 1.7.0; core/slc_sze_scen.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Krisenszenarien aus historischen Fenstern (scen_crisis). Gegenstücke:
# r/src/b_sze.cpp, python/src/_ext_sze.cpp. Die Aufrufer prüfen die Eingaben und setzen Namen und Texte.

"Krisenfenster (`sl_scen_crisis`) -> (ok nc, se nc x 2, res nc x (4 + k))."
function scen_crisis(P::Matrix{Float64}, day::Vector{Float64}, w::Vector{Float64}, cs::Vector{Float64},
                     ce::Vector{Float64}, rebalance::Bool)
    nc = length(cs); k = size(P, 2)
    ok = zeros(UInt8, nc); se = zeros(Int32, nc, 2); res = Matrix{Float64}(undef, nc, 4 + k)
    cx = _ctx()
    s = ccall((:sl_scen_crisis, LIBSLC), Cint, (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Ptr{Float64},
              Ptr{Float64}, Int64, Ptr{Float64}, Int64, Ptr{Float64}, Cint, Int64, Ptr{UInt8}, Ptr{UInt8}, Int64,
              Ptr{Int32}, Int64, Ptr{Float64}), cx, size(P, 1), k, Int64(length(P)), P, day, w, nc, cs,
              Int64(length(ce)), ce, rebalance ? 1 : 0, Int64(0), C_NULL, ok, Int64(length(se)), se,
              Int64(length(res)), res)
    _finish(cx, s)
    return ok .!= 0, se, res
end

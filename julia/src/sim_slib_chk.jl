# julia/src/sim_slib_chk.jl – Auslöser des Ereignis-Rebalancings (trig_run; seit 1.7.0; core/slc_sim_chk.h)
#
# Teil des Moduls SLib (eingebunden in slib.jl): Auslöser für das Ereignis-Rebalancing (trig_run); Aufrufer
# sim_trigger.jl. Gegenstücke: r/src/b_sim.cpp, python/src/_ext_sim.cpp. Die Aufrufer prüfen die Eingaben und setzen
# die Texte.

"Auslöser: V n x nleaf (Teile spaltenweise), abs, thr (Prozent), grp (0 eigener Auslöser, g >= 1 UND-Gruppe) -> Vector{Bool} (`sl_trig_run`)."
function trig_run(V::Matrix{Float64}, abs::Vector{UInt8}, thr::Vector{Float64}, grp::Vector{Int32}; regel::Integer = 0)
    n, L = size(V)
    trig = zeros(UInt8, n)
    cx = _ctx()
    s = ccall((:sl_trig_run, LIBSLC), Cint,
              (Ptr{Cvoid}, Int64, Int64, Int64, Ptr{Float64}, Int64, Ptr{UInt8}, Int64, Ptr{Float64}, Int64, Ptr{Int32},
               Cint, Cint, Int64, Ptr{Cint}, Int64, Ptr{UInt8}),
              cx, n, L, length(V), V, length(abs), abs, length(thr), thr, length(grp), grp, 0, Cint(regel), 0, C_NULL,
              length(trig), trig)
    _finish(cx, s)
    return trig .!= 0
end

# b_sze.jl – Bindung SZE der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_sze.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_sze.cpp (R), python/src/_ext_sze.cpp (Python).

function simlev_c_sze_scenario_risk(x1, x2, x3, x4, x5, x6)
    ccall((:simlev_c_sze_scenario_risk, LIBSLC), Cint, (Ptr{Float64}, Int64, Float64, Float64, Ptr{Float64}, Int64), x1,
          x2, x3, x4, x5, x6)
end

# b_gla.jl – Bindung GLA der Julia-Hülle: je gerufene C-Funktion ein ccall auf libslc (core/cabi_gla.cpp).
# Teil des Moduls SLib, eingebunden am Ende von slib.jl. Die Hülle ruft SLib.<symbol>(…) bzw.
# SimLev.SLib.<symbol>(…) mit den Argumenten wie zuvor ccall; Prüfung und Fehlerbehandlung (CAbi.check,
# Kontext) bleiben beim Aufrufer.
# Gegenstücke: r/src/b_gla.cpp (R), python/src/_ext_gla.cpp (Python).

function simlev_c_gla_lsfit_resid(x1, x2, x3, x4)
    ccall((:simlev_c_gla_lsfit_resid, LIBSLC), Cint, (Ptr{Float64}, Int64, Ptr{Float64}, Int64), x1, x2, x3, x4)
end
